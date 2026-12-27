import Foundation

/// Authoritative match rules. Runs only on the host; pure value type with injected time.
public struct MatchEngine: Sendable {
    public struct Limits: Sendable {
        public var minimumIdentityConfidence = 0.55
        public var maximumSnapshotAge: TimeInterval = 0.35
        public var maximumShotDelay: TimeInterval = 2
        public var maximumClockLead: TimeInterval = 0.25
        public var assistWindow: TimeInterval = 10
        public var assistMinimumDamage = 20
        public var disconnectGrace: TimeInterval = 30
        public init() {}
    }

    private struct Contribution {
        var amount: Int
        var at: TimeInterval
    }

    public let config: MatchConfig
    public let limits: Limits
    public private(set) var phase: MatchPhase
    public private(set) var result: MatchResult?
    public private(set) var alphaScore = 0
    public private(set) var bravoScore = 0

    private let catalog: WeaponCatalog
    private var states: [PlayerID: PlayerState] = [:]
    private var ledgers: [PlayerID: AmmoLedger] = [:]
    private var seenShots: [PlayerID: Set<UInt32>] = [:]
    private var contributions: [PlayerID: [PlayerID: Contribution]] = [:]
    private var disconnectedAt: [PlayerID: TimeInterval] = [:]
    private var revision: UInt32 = 0
    private var activeTime: TimeInterval = 0
    private var lastTick: TimeInterval
    private var links: [PlayerID: Set<PlayerID>] = [:]
    /// Chosen during the match, used from the next respawn on.
    private var nextLoadouts: [PlayerID: Loadout] = [:]
    /// Health restored so far by a heal in progress, in fractions of a point.
    private var healed: [PlayerID: Double] = [:]

    public init(config: MatchConfig, roster: [RosterEntry], catalog: WeaponCatalog = .standard,
                limits: Limits = Limits(), requiresLink: Bool = false, now: TimeInterval) {
        self.config = config
        self.catalog = catalog
        self.limits = limits
        phase = requiresLink ? .linking([]) : .countdown(startsAt: now + config.countdown)
        lastTick = now
        for entry in roster {
            var state = PlayerState(entry: entry, health: config.maxHealth)
            if config.mode == .gunGame { state.loadout = Self.ladderLoadout(step: 0, skill: entry.loadout.skill) }
            states[entry.id] = state
            ledgers[entry.id] = AmmoLedger(loadout: state.loadout, catalog: catalog)
        }
    }

    // MARK: Queries

    public var players: [PlayerState] { states.values.sorted { $0.id < $1.id } }
    public func player(_ id: PlayerID) -> PlayerState? { states[id] }
    public func ammo(of id: PlayerID, weapon: WeaponID) -> AmmoCount? { ledgers[id]?.ammo(for: weapon) }

    public mutating func snapshot() -> MatchSnapshot {
        revision += 1
        return MatchSnapshot(revision: revision, config: config, phase: phase, players: players,
                             alphaScore: alphaScore, bravoScore: bravoScore, result: result)
    }

    // MARK: Time

    public mutating func tick(now: TimeInterval) -> [MatchEvent] {
        var events: [MatchEvent] = []
        let elapsed = max(0, now - lastTick)
        lastTick = now

        switch phase {
        case .linking:
            events += forfeitExpiredDisconnects(now: now)
            events += updateLinking(now: now)
        case .countdown(let startsAt) where now >= startsAt:
            phase = .active(endsAt: now + config.duration)
            for id in states.keys { states[id]?.protectedUntil = now + config.spawnProtection }
            events.append(.phaseChanged(phase))
        case .active(let endsAt):
            activeTime += elapsed
            events += forfeitExpiredDisconnects(now: now)
            if phase.isActive { events += respawnDuePlayers(now: now) }
            advanceSkills(elapsed: elapsed, now: now)
            if phase.isActive, now >= endsAt { events += finish() }
        default:
            break
        }
        return events
    }

    private mutating func respawnDuePlayers(now: TimeInterval) -> [MatchEvent] {
        var events: [MatchEvent] = []
        for id in states.keys.sorted() {
            guard var state = states[id], !state.isAlive, let due = state.respawnAt, now >= due else { continue }
            state.isAlive = true
            state.respawnAt = nil
            state.health = config.maxHealth
            state.protectedUntil = now + config.spawnProtection
            if let next = nextLoadouts.removeValue(forKey: id) { state.loadout = next }
            states[id] = state
            ledgers[id] = AmmoLedger(loadout: state.loadout, catalog: catalog)
            contributions[id] = nil
            events.append(.respawn(id))
        }
        return events
    }

    private mutating func forfeitExpiredDisconnects(now: TimeInterval) -> [MatchEvent] {
        var events: [MatchEvent] = []
        for (id, since) in disconnectedAt.sorted(by: { $0.key < $1.key })
        where now - since >= limits.disconnectGrace {
            events += forfeit(id)
        }
        return events
    }

    // MARK: Weapons

    /// Takes effect at the next respawn, so nobody can swap weapons in the middle of a fight.
    public mutating func setNextLoadout(_ loadout: Loadout, for id: PlayerID) {
        guard states[id] != nil, config.mode.usesLoadouts else { return }
        nextLoadouts[id] = loadout
    }

    private static func ladderLoadout(step: Int, skill: SkillID) -> Loadout {
        let weapon = GameMode.ladder[min(step, GameMode.ladder.count - 1)]
        return Loadout(primary: weapon, secondary: weapon, skill: skill)
    }

    /// Hands out the weapon for the number of eliminations so far.
    private mutating func advanceLadder(_ id: PlayerID) {
        guard config.mode == .gunGame, let state = states[id] else { return }
        let loadout = Self.ladderLoadout(step: state.stats.eliminations, skill: state.loadout.skill)
        guard loadout != state.loadout else { return }
        states[id]?.loadout = loadout
        ledgers[id] = AmmoLedger(loadout: loadout, catalog: catalog)
    }

    // MARK: Skills

    public mutating func useSkill(_ id: PlayerID, now: TimeInterval) -> [MatchEvent] {
        guard phase.isActive, var user = states[id], user.isAlive, user.skillCharge >= 1, now >= user.skillUntil else { return [] }
        let skill = user.loadout.skill
        user.skillCharge = 0
        user.skillUntil = now + skill.duration
        switch skill {
        case .shield: user.shield = SkillID.shieldStrength
        case .heal: healed[id] = 0
        case .overcharge: ledgers[id]?.overcharge(until: user.skillUntil)
        case .jammer:
            for other in states.values where isOpponent(other, of: user) { states[other.id]?.jammedUntil = user.skillUntil }
        case .radar, .cloak: break
        }
        states[id] = user
        return [.skillUsed(id, skill)]
    }

    private func isOpponent(_ other: PlayerState, of player: PlayerState) -> Bool {
        other.id != player.id && !(config.mode.isTeamBased && other.team == player.team)
    }

    private mutating func advanceSkills(elapsed: TimeInterval, now: TimeInterval) {
        for (id, state) in states where state.isAlive && !state.hasForfeited {
            if now >= state.skillUntil {
                states[id]?.skillCharge = min(1, state.skillCharge + elapsed / state.loadout.skill.chargeTime)
                states[id]?.shield = 0
            } else if state.loadout.skill == .heal {
                let before = healed[id] ?? 0
                let after = before + elapsed * Double(SkillID.healAmount) / SkillID.heal.duration
                healed[id] = after
                states[id]?.health = min(config.maxHealth, state.health + Int(after) - Int(before))
            }
        }
    }

    // MARK: Linking

    /// Records whose phones a player can locate. The countdown starts once everyone sees everyone.
    public mutating func setLinks(_ others: Set<PlayerID>, for id: PlayerID, now: TimeInterval) -> [MatchEvent] {
        guard case .linking = phase, states[id] != nil else { return [] }
        links[id] = others
        return updateLinking(now: now)
    }

    /// Lets the host start although some phones cannot locate each other.
    public mutating func skipLinking(now: TimeInterval) -> [MatchEvent] {
        guard case .linking = phase else { return [] }
        phase = .countdown(startsAt: now + config.countdown)
        return [.phaseChanged(phase)]
    }

    private mutating func updateLinking(now: TimeInterval) -> [MatchEvent] {
        guard case .linking(let before) = phase else { return [] }
        let present = states.values.filter { $0.isConnected && !$0.hasForfeited }.map(\.id).sorted()
        let linked = present.filter { id in links[id, default: []].isSuperset(of: present.filter { $0 != id }) }
        if present.count > 1, linked.count == present.count { return skipLinking(now: now) }
        guard linked != before else { return [] }
        phase = .linking(linked)
        return [.phaseChanged(phase)]
    }

    // MARK: Host controls

    public mutating func pause(now: TimeInterval) -> [MatchEvent] {
        switch phase {
        case .active(let endsAt): phase = .paused(remaining: max(0, endsAt - now))
        case .countdown: phase = .paused(remaining: config.duration)
        default: return []
        }
        pausedAt = now
        return [.phaseChanged(phase)]
    }

    public mutating func resume(now: TimeInterval) -> [MatchEvent] {
        guard case .paused(let remaining) = phase else { return [] }
        // Paused before the start: count down again.
        guard activeTime > 0 || remaining < config.duration else {
            phase = .countdown(startsAt: now + config.countdown)
            return [.phaseChanged(phase)]
        }
        let gap = max(0, now - pausedAt)
        for id in states.keys {
            if let due = states[id]?.respawnAt { states[id]?.respawnAt = due + gap }
            states[id]?.protectedUntil += gap
            states[id]?.skillUntil += gap
            states[id]?.jammedUntil += gap
            ledgers[id]?.shift(by: gap)
        }
        phase = .active(endsAt: now + remaining)
        lastTick = now
        return [.phaseChanged(phase)]
    }
    private var pausedAt: TimeInterval = 0

    public mutating func endMatch() -> [MatchEvent] {
        if case .ended = phase { return [] }
        return finish()
    }

    // MARK: Connection changes

    public mutating func setConnected(_ connected: Bool, player id: PlayerID, now: TimeInterval) {
        guard let state = states[id], !state.hasForfeited else { return }
        states[id]?.isConnected = connected
        disconnectedAt[id] = connected ? nil : now
    }

    /// Permanently removes a competitor and ends the match when nobody is left to play against.
    public mutating func forfeit(_ id: PlayerID) -> [MatchEvent] {
        guard var state = states[id], !state.hasForfeited, phase != .ended else { return [] }
        state.hasForfeited = true
        state.isConnected = false
        state.isAlive = false
        state.respawnAt = nil
        states[id] = state
        disconnectedAt[id] = nil
        var events: [MatchEvent] = [.forfeit(id)]
        let remaining = states.values.filter { !$0.hasForfeited }
        let sidesLeft = config.mode.isTeamBased ? Set(remaining.map(\.team)).count : remaining.count
        if sidesLeft <= 1 {
            events += finish()
        } else {
            events += checkVictory()
        }
        return events
    }

    // MARK: Shots

    public mutating func startReload(_ id: PlayerID, weapon: WeaponID, at time: TimeInterval, now: TimeInterval) {
        guard isPlausible(time, now: now), states[id]?.isAlive == true else { return }
        ledgers[id]?.startReload(weapon, at: time)
    }

    public mutating func cancelReload(_ id: PlayerID, weapon: WeaponID, at time: TimeInterval, now: TimeInterval) {
        guard isPlausible(time, now: now) else { return }
        ledgers[id]?.cancelReload(weapon, at: time)
    }

    public mutating func handleShot(_ shot: ShotReport, from shooterID: PlayerID, now: TimeInterval) -> [MatchEvent] {
        func reject(_ reason: ShotRejection) -> MatchEvent {
            .shotRejected(shooter: shooterID, shotID: shot.shotID, reason: reason)
        }
        guard let shooter = states[shooterID], !shooter.hasForfeited else { return [reject(.unknownShooter)] }
        guard seenShots[shooterID, default: []].insert(shot.shotID).inserted else { return [reject(.duplicate)] }
        guard phase.isActive else { return [reject(.matchNotActive)] }
        guard shooter.isAlive else { return [reject(.shooterEliminated)] }
        guard isPlausible(shot.firedAt, now: now) else { return [reject(.badTimestamp)] }

        if let reason = ledgers[shooterID]?.consume(shot.weapon, at: shot.firedAt) {
            var events = [reject(reason)]
            if let ammo = ledgers[shooterID]?.ammo(for: shot.weapon) {
                events.append(.ammoSync(player: shooterID, weapon: shot.weapon, ammo: ammo))
            }
            return events
        }
        states[shooterID]?.stats.shotsFired += 1

        guard let claim = shot.claim else { return [] }
        if let reason = validate(claim, shooter: shooter, firedAt: shot.firedAt, now: now) { return [reject(reason)] }
        return applyDamage(claim, shot: shot, shooterID: shooterID, now: now)
    }

    private func isPlausible(_ time: TimeInterval, now: TimeInterval) -> Bool {
        time.isFinite && time <= now + limits.maximumClockLead && time >= now - limits.maximumShotDelay
    }

    private func validate(_ claim: HitClaim, shooter: PlayerState, firedAt: TimeInterval,
                          now: TimeInterval) -> ShotRejection? {
        guard claim.target != shooter.id else { return .selfTarget }
        guard let target = states[claim.target], !target.hasForfeited else { return .unknownTarget }
        // Written so NaN fails both checks.
        guard claim.snapshotAge >= 0, claim.snapshotAge <= limits.maximumSnapshotAge else { return .staleTracking }
        guard claim.identityConfidence >= limits.minimumIdentityConfidence else { return .lowConfidence }
        guard target.isAlive else { return .targetEliminated }
        guard now >= target.protectedUntil else { return .targetProtected }
        if config.mode.isTeamBased, target.team == shooter.team, !config.friendlyFire { return .friendlyFire }
        return nil
    }

    private mutating func applyDamage(_ claim: HitClaim, shot: ShotReport, shooterID: PlayerID,
                                      now: TimeInterval) -> [MatchEvent] {
        guard var target = states[claim.target] else { return [] }
        let distance = claim.distance.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let weapon = ledgers[shooterID]?.definition(of: shot.weapon) ?? catalog[shot.weapon]
        let full = weapon.damage(zone: claim.zone, distance: distance, isSteady: shot.isSteady)
        let absorbed = min(target.shield, full), amount = min(target.health, full - absorbed)
        target.shield -= absorbed
        target.health -= amount
        target.stats.damageReceived += amount
        states[target.id] = target
        states[shooterID]?.stats.hits += 1
        states[shooterID]?.stats.damageDealt += amount
        if let shooter = states[shooterID], now >= shooter.skillUntil {
            states[shooterID]?.skillCharge = min(1, shooter.skillCharge + Double(amount + absorbed) / SkillID.damageForFullCharge)
        }
        var events: [MatchEvent] = []
        if absorbed > 0 {
            events.append(.shieldHit(shooter: shooterID, target: target.id, absorbed: absorbed, remaining: target.shield))
            if amount == 0 { return events }
        }

        var history = contributions[target.id, default: [:]]
        history[shooterID] = Contribution(amount: (history[shooterID]?.amount ?? 0) + amount, at: now)
        contributions[target.id] = history

        events.append(.damage(shooter: shooterID, target: target.id, weapon: shot.weapon, amount: amount,
                              zone: claim.zone, remaining: target.health))
        if target.health == 0 { events += eliminate(target.id, by: shooterID, weapon: shot.weapon, now: now) }
        return events
    }

    private mutating func eliminate(_ targetID: PlayerID, by shooterID: PlayerID, weapon: WeaponID,
                                    now: TimeInterval) -> [MatchEvent] {
        states[targetID]?.isAlive = false
        states[targetID]?.stats.deaths += 1
        states[targetID]?.stats.streak = 0
        states[targetID]?.skillUntil = 0
        states[targetID]?.shield = 0
        states[targetID]?.jammedUntil = 0
        states[targetID]?.respawnAt = config.mode.allowsRespawn ? now + config.respawnDelay : nil

        let isTeamKill = config.mode.isTeamBased && states[targetID]?.team == states[shooterID]?.team
        if !isTeamKill {
            states[shooterID]?.stats.eliminations += 1
            let streak = (states[shooterID]?.stats.streak ?? 0) + 1
            states[shooterID]?.stats.streak = streak
            let best = states[shooterID]?.stats.bestStreak ?? 0
            states[shooterID]?.stats.bestStreak = max(best, streak)
            advanceLadder(shooterID)
            if config.mode.isTeamBased {
                if states[shooterID]?.team == .alpha { alphaScore += 1 } else { bravoScore += 1 }
            }
        }
        let assists = (contributions[targetID] ?? [:])
            .filter { id, c in
                id != shooterID && c.amount >= limits.assistMinimumDamage && now - c.at <= limits.assistWindow
            }
            .keys.sorted()
        for id in assists { states[id]?.stats.assists += 1 }
        contributions[targetID] = nil

        return [.elimination(shooter: shooterID, target: targetID, weapon: weapon, assists: assists)] + checkVictory()
    }

    // MARK: Victory

    private mutating func checkVictory() -> [MatchEvent] {
        switch config.mode {
        case .freeForAll:
            let best = states.values.map(\.stats.eliminations).max() ?? 0
            return best >= config.scoreLimit ? finish() : []
        case .gunGame:
            let best = states.values.map(\.stats.eliminations).max() ?? 0
            return best >= GameMode.ladder.count ? finish() : []
        case .teamDeathmatch:
            return max(alphaScore, bravoScore) >= config.scoreLimit ? finish() : []
        case .lastPlayerStanding:
            return states.values.filter(\.isAlive).count <= 1 ? finish() : []
        }
    }

    private mutating func finish() -> [MatchEvent] {
        let ranking = states.values.sorted(by: ranksHigher)
        result = MatchResult(mode: config.mode, outcome: outcome(ranking: ranking), ranking: ranking,
                             alphaScore: alphaScore, bravoScore: bravoScore,
                             mvp: mostValuable(in: ranking), playedDuration: activeTime)
        phase = .ended
        return [.phaseChanged(.ended)]
    }

    private func ranksHigher(_ a: PlayerState, _ b: PlayerState) -> Bool {
        if a.hasForfeited != b.hasForfeited { return b.hasForfeited }
        if config.mode == .lastPlayerStanding, a.isAlive != b.isAlive { return a.isAlive }
        if a.stats.eliminations != b.stats.eliminations { return a.stats.eliminations > b.stats.eliminations }
        if a.stats.deaths != b.stats.deaths { return a.stats.deaths < b.stats.deaths }
        if a.stats.damageDealt != b.stats.damageDealt { return a.stats.damageDealt > b.stats.damageDealt }
        return a.id < b.id
    }

    private func outcome(ranking: [PlayerState]) -> MatchOutcome {
        let remaining = ranking.filter { !$0.hasForfeited }
        guard let first = remaining.first else { return .draw }
        switch config.mode {
        case .teamDeathmatch:
            let sides = Set(remaining.map(\.team))
            if sides.count == 1, let side = sides.first { return .team(side) }
            if alphaScore == bravoScore { return .draw }
            return .team(alphaScore > bravoScore ? .alpha : .bravo)
        case .lastPlayerStanding:
            let alive = remaining.filter(\.isAlive)
            return alive.count == 1 ? .player(alive[0].id) : .draw
        case .freeForAll, .gunGame:
            guard remaining.count > 1 else { return .player(first.id) }
            let second = remaining[1]
            let tied = first.stats.eliminations == second.stats.eliminations
                && first.stats.deaths == second.stats.deaths
                && first.stats.damageDealt == second.stats.damageDealt
            return tied ? .draw : .player(first.id)
        }
    }

    private func mostValuable(in ranking: [PlayerState]) -> PlayerID? {
        let candidates = ranking.filter { $0.stats.damageDealt > 0 }
        guard var best = candidates.first else { return nil }
        for c in candidates.dropFirst() where c.stats.performanceScore > best.stats.performanceScore { best = c }
        return best.id
    }
}
