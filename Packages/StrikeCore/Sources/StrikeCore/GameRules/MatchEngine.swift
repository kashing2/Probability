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
    /// Frags in the air or on the floor, by owner and number.
    private var frags: [PlayerID: [UInt32: TimeInterval]] = [:]
    private var seenThrows: [PlayerID: Set<UInt32>] = [:]
    public private(set) var round = 0
    /// What each player had when the shop opened.
    private var kits: [PlayerID: DuelKit] = [:]
    private var lossesInARow: [PlayerID: Int] = [:]

    public init(config: MatchConfig, roster: [RosterEntry], catalog: WeaponCatalog = .standard,
                limits: Limits = Limits(), requiresLink: Bool = false, now: TimeInterval) {
        self.config = config
        self.catalog = catalog
        self.limits = limits
        phase = requiresLink ? .linking([]) : .countdown(startsAt: now + config.countdown)
        lastTick = now
        for entry in roster {
            var state = PlayerState(entry: entry, health: config.maxHealth)
            if config.mode == .gunGame { state.loadout = Self.ladderLoadout(step: 0, keeping: entry.loadout) }
            if config.allowsGadgets { state.gadgets = state.loadout.gadget.count }
            if config.mode == .duel {
                let kit = DuelKit(cash: DuelRule.start, gadget: entry.loadout.gadget, skill: entry.loadout.skill)
                kits[entry.id] = kit
                Self.equip(&state, with: kit)
            }
            states[entry.id] = state
            ledgers[entry.id] = AmmoLedger(loadout: state.loadout, catalog: catalog)
        }
        if config.mode == .duel, !requiresLink { openShop(now: now) }
    }

    // MARK: Queries

    public var players: [PlayerState] { states.values.sorted { $0.id < $1.id } }
    public func player(_ id: PlayerID) -> PlayerState? { states[id] }
    public func ammo(of id: PlayerID, weapon: WeaponID) -> AmmoCount? { ledgers[id]?.ammo(for: weapon) }

    public mutating func snapshot() -> MatchSnapshot {
        revision += 1
        return MatchSnapshot(revision: revision, config: config, phase: phase, players: players,
                             alphaScore: alphaScore, bravoScore: bravoScore, round: round, result: result)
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
            phase = .active(endsAt: now + (config.runningTime))
            // Everyone starts a round at the same moment, so there is nobody to protect.
            if config.mode != .duel { for id in states.keys { states[id]?.protectedUntil = now + config.spawnProtection } }
            events.append(.phaseChanged(phase))
        case .active(let endsAt):
            activeTime += elapsed
            events += forfeitExpiredDisconnects(now: now)
            if phase.isActive { events += respawnDuePlayers(now: now) }
            advanceSkills(elapsed: elapsed, now: now)
            if phase.isActive, now >= endsAt { events += config.mode == .duel ? endRound(winner: healthiest) : finish() }
        case .shopping(let until):
            events += forfeitExpiredDisconnects(now: now)
            guard case .shopping = phase else { break }
            let shoppers = states.values.filter { $0.isConnected && !$0.hasForfeited }
            if now >= until || (!shoppers.isEmpty && shoppers.allSatisfy(\.isDoneShopping)) { events += closeShop(now: now) }
        case .roundOver(let until, _):
            events += forfeitExpiredDisconnects(now: now)
            guard case .roundOver = phase, now >= until else { break }
            openShop(now: now)
            events.append(.phaseChanged(phase))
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
            if config.allowsGadgets { state.gadgets = state.loadout.gadget.count }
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

    private static func ladderLoadout(step: Int, keeping own: Loadout) -> Loadout {
        let weapon = GameMode.ladder[min(step, GameMode.ladder.count - 1)]
        return Loadout(primary: weapon, secondary: weapon, skill: own.skill, gadget: own.gadget)
    }

    /// Hands out the weapon for the number of eliminations so far.
    private mutating func advanceLadder(_ id: PlayerID) {
        guard config.mode == .gunGame, let state = states[id] else { return }
        let loadout = Self.ladderLoadout(step: state.stats.eliminations, keeping: state.loadout)
        guard loadout != state.loadout else { return }
        states[id]?.loadout = loadout
        ledgers[id] = AmmoLedger(loadout: loadout, catalog: catalog)
    }

    // MARK: Skills

    public mutating func useSkill(_ id: PlayerID, now: TimeInterval) -> [MatchEvent] {
        guard phase.isActive, config.mode != .coop, var user = states[id], user.isAlive, user.skillCharge >= 1, now >= user.skillUntil else { return [] }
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
        if config.mode == .duel { openShop(now: now) } else { phase = .countdown(startsAt: now + config.countdown) }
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
        let interrupted = phase
        switch phase {
        case .active(let endsAt), .shopping(let endsAt), .roundOver(let endsAt, _): phase = .paused(remaining: max(0, endsAt - now))
        case .countdown: phase = .paused(remaining: config.runningTime)
        default: return []
        }
        pausedPhase = interrupted
        pausedAt = now
        return [.phaseChanged(phase)]
    }

    public mutating func resume(now: TimeInterval) -> [MatchEvent] {
        guard case .paused(let remaining) = phase else { return [] }
        let gap = max(0, now - pausedAt)
        switch pausedPhase {
        case .countdown:
            // Paused before the start: count down again.
            phase = .countdown(startsAt: now + config.countdown)
            return [.phaseChanged(phase)]
        case .shopping, .roundOver:
            if case .roundOver(_, let winner) = pausedPhase { phase = .roundOver(until: now + remaining, winner: winner) } else { phase = .shopping(until: now + remaining) }
            lastTick = now
            return [.phaseChanged(phase)]
        default: break
        }
        for id in states.keys {
            if let due = states[id]?.respawnAt { states[id]?.respawnAt = due + gap }
            states[id]?.protectedUntil += gap
            states[id]?.skillUntil += gap
            states[id]?.jammedUntil += gap
            ledgers[id]?.shift(by: gap)
            frags[id] = frags[id]?.mapValues { $0 + gap }
        }
        phase = .active(endsAt: now + remaining)
        lastTick = now
        return [.phaseChanged(phase)]
    }
    private var pausedAt: TimeInterval = 0
    private var pausedPhase = MatchPhase.lobby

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
        if sidesLeft <= 1, config.mode != .coop || remaining.isEmpty {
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

    public mutating func finishReload(_ id: PlayerID, weapon: WeaponID, at time: TimeInterval, now: TimeInterval) {
        guard isPlausible(time, now: now), states[id]?.isAlive == true else { return }
        ledgers[id]?.finishReload(weapon, at: time)
    }

    public mutating func handleShot(_ shot: ShotReport, from shooterID: PlayerID, now: TimeInterval) -> [MatchEvent] {
        func reject(_ reason: ShotRejection) -> MatchEvent {
            .shotRejected(shooter: shooterID, shotID: shot.shotID, reason: reason)
        }
        guard let shooter = states[shooterID], !shooter.hasForfeited else { return [reject(.unknownShooter)] }
        guard seenShots[shooterID, default: []].insert(shot.shotID).inserted else { return [reject(.duplicate)] }
        guard phase.isActive, config.mode != .coop else { return [reject(.matchNotActive)] }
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
        let distance = claim.distance.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        let weapon = ledgers[shooterID]?.definition(of: shot.weapon) ?? catalog[shot.weapon]
        let full = weapon.damage(zone: claim.zone, distance: distance, isSteady: shot.isSteady)
        states[shooterID]?.stats.hits += 1
        var events = hurt(claim.target, by: shooterID, full, now: now) { amount, remaining in
            .damage(shooter: shooterID, target: claim.target, weapon: shot.weapon, amount: amount, zone: claim.zone, remaining: remaining)
        }
        if states[claim.target]?.health == 0 { events += eliminate(claim.target, by: shooterID, weapon: shot.weapon, now: now) + checkVictory() }
        return events
    }

    /// Takes shield, armour and health away, in this order, and books it for whoever did it.
    private mutating func hurt(_ targetID: PlayerID, by attackerID: PlayerID, _ full: Int, now: TimeInterval,
                               event: (_ amount: Int, _ remaining: Int) -> MatchEvent) -> [MatchEvent] {
        guard var target = states[targetID] else { return [] }
        let byShield = min(target.shield, full), byArmor = min(target.armor, full - byShield)
        let absorbed = byShield + byArmor, amount = min(target.health, full - absorbed)
        target.shield -= byShield
        target.armor -= byArmor
        target.health -= amount
        target.stats.damageReceived += amount
        states[targetID] = target
        if let attacker = states[attackerID], isOpponent(target, of: attacker) {
            states[attackerID]?.stats.damageDealt += amount
            if now >= attacker.skillUntil {
                states[attackerID]?.skillCharge = min(1, attacker.skillCharge + Double(amount + absorbed) / SkillID.damageForFullCharge)
            }
            pay(attackerID, (amount + absorbed) * DuelRule.perDamage)
        } else if attackerID != targetID {
            // Friendly fire counts as damage, but earns nothing.
            states[attackerID]?.stats.damageDealt += amount
        }
        var events: [MatchEvent] = []
        if absorbed > 0 {
            events.append(.shieldHit(shooter: attackerID, target: targetID, absorbed: absorbed, remaining: target.shield + target.armor))
            if amount == 0 { return events }
        }
        var history = contributions[targetID, default: [:]]
        history[attackerID] = Contribution(amount: (history[attackerID]?.amount ?? 0) + amount, at: now)
        contributions[targetID] = history
        return events + [event(amount, target.health)]
    }

    /// The caller checks for victory, because one frag can take out several at once.
    private mutating func eliminate(_ targetID: PlayerID, by shooterID: PlayerID, weapon: WeaponID?,
                                    now: TimeInterval) -> [MatchEvent] {
        states[targetID]?.isAlive = false
        states[targetID]?.stats.deaths += 1
        states[targetID]?.stats.streak = 0
        states[targetID]?.skillUntil = 0
        states[targetID]?.shield = 0
        states[targetID]?.jammedUntil = 0
        states[targetID]?.respawnAt = config.mode.allowsRespawn ? now + config.respawnDelay : nil

        // Neither teammates nor the player's own frag count.
        let isTeamKill = targetID == shooterID || config.mode.isTeamBased && states[targetID]?.team == states[shooterID]?.team
        if !isTeamKill {
            pay(shooterID, DuelRule.elimination)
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
                id != shooterID && id != targetID && c.amount >= limits.assistMinimumDamage && now - c.at <= limits.assistWindow
            }
            .keys.sorted()
        for id in assists { states[id]?.stats.assists += 1 }
        contributions[targetID] = nil

        return [.elimination(shooter: shooterID, target: targetID, weapon: weapon, assists: assists)]
    }

    // MARK: Gadgets

    public mutating func throwGadget(_ thrown: GadgetThrow, from id: PlayerID, now: TimeInterval) -> [MatchEvent] {
        guard phase.isActive, config.mode != .coop, let state = states[id], state.isAlive, state.gadgets > 0, thrown.gadget == state.loadout.gadget,
              thrown.isPlausible, isPlausible(thrown.at, now: now), seenThrows[id, default: []].insert(thrown.id).inserted else { return [] }
        states[id]?.gadgets -= 1
        if thrown.gadget == .frag { frags[id, default: [:]][thrown.id] = thrown.at }
        return [.gadgetThrown(id, thrown)]
    }

    /// Distances come from the owner's phone, like hits do. A frag still counts when its owner is out by then.
    public mutating func blast(_ throwID: UInt32, reaches: [BlastReach], from id: PlayerID, now: TimeInterval) -> [MatchEvent] {
        guard phase.isActive, let thrown = frags[id]?[throwID], let owner = states[id],
              now >= thrown + GadgetID.frag.fuse - limits.maximumClockLead else { return [] }
        frags[id]?[throwID] = nil
        var events: [MatchEvent] = [], seen: Set<PlayerID> = []
        for reach in reaches where seen.insert(reach.player).inserted {
            guard let damage = GadgetID.blastDamage(at: reach.distance), let target = states[reach.player], target.isAlive,
                  !target.hasForfeited, now >= target.protectedUntil,
                  target.id == id || isOpponent(target, of: owner) || config.friendlyFire else { continue }
            events += hurt(target.id, by: id, damage, now: now) { .blast(thrower: id, target: target.id, amount: $0, remaining: $1) }
            if states[target.id]?.health == 0 { events += eliminate(target.id, by: id, weapon: nil, now: now) }
        }
        return events + checkVictory()
    }

    // MARK: Duels

    private mutating func pay(_ id: PlayerID, _ amount: Int) {
        guard config.mode == .duel, let state = states[id] else { return }
        states[id]?.cash = min(DuelRule.maximumCash, state.cash + amount)
    }

    private static func equip(_ state: inout PlayerState, with kit: DuelKit) {
        // The parts on each weapon stay the player's own.
        state.loadout.primary = kit.primary ?? kit.sidearm
        state.loadout.secondary = kit.sidearm
        state.loadout.skill = kit.skill
        state.loadout.gadget = kit.gadget
        state.gadgets = kit.gadgets
        state.armor = kit.armor
        state.cash = kit.cash
    }

    private mutating func openShop(now: TimeInterval) {
        round += 1
        phase = .shopping(until: now + config.shopTime)
        frags = [:]
        contributions = [:]
        for (id, var state) in states where !state.hasForfeited {
            if round > 1 {
                var kit = DuelKit(cash: state.cash, gadget: state.loadout.gadget, skill: state.loadout.skill)
                // Whoever is still standing keeps everything.
                if state.isAlive {
                    kit.primary = state.loadout.primary == state.loadout.secondary ? nil : state.loadout.primary
                    kit.sidearm = state.loadout.secondary
                    kit.armor = state.armor
                    kit.gadgets = state.gadgets
                }
                kits[id] = kit
                Self.equip(&state, with: kit)
            }
            state.isAlive = true
            state.health = config.maxHealth
            state.shield = 0
            state.skillUntil = 0
            state.jammedUntil = 0
            state.purchases = []
            state.isDoneShopping = false
            states[id] = state
        }
    }

    /// Buys one thing per slot. Buying it again gives it back, and another one for the same slot replaces it.
    public mutating func buy(_ item: ShopItem, for id: PlayerID) -> Bool {
        guard case .shopping = phase, var state = states[id], !state.hasForfeited, let kit = kits[id] else { return false }
        if case .gadget = item, !config.allowsGadgets { return false }
        var items = state.purchases.filter { $0.slot != item.slot }
        // Taking something the player already owned puts the slot back as it was.
        if !state.purchases.contains(item), !kit.has(item) { items.append(item) }
        guard items != state.purchases, let new = kit.with(items) else { return false }
        state.purchases = items
        Self.equip(&state, with: new)
        states[id] = state
        return true
    }

    public mutating func setDoneShopping(_ isDone: Bool, for id: PlayerID) -> Bool {
        guard case .shopping = phase, let state = states[id], state.isDoneShopping != isDone else { return false }
        states[id]?.isDoneShopping = isDone
        return true
    }

    private mutating func closeShop(now: TimeInterval) -> [MatchEvent] {
        for (id, state) in states {
            states[id]?.purchases = []
            ledgers[id] = AmmoLedger(loadout: state.loadout, catalog: catalog)
        }
        phase = .countdown(startsAt: now + DuelRule.countdown)
        return [.phaseChanged(phase)]
    }

    /// Decides a round when the time is up. Nil when several are level.
    private var healthiest: PlayerID? {
        let left = states.values.filter { $0.isAlive && !$0.hasForfeited }.sorted { $0.health + $0.armor > $1.health + $1.armor }
        guard let first = left.first, left.count < 2 || left[1].health + left[1].armor < first.health + first.armor else { return nil }
        return first.id
    }

    private mutating func endRound(winner: PlayerID?) -> [MatchEvent] {
        for (id, state) in states where !state.hasForfeited {
            if id == winner {
                states[id]?.roundWins += 1
                lossesInARow[id] = 0
                pay(id, DuelRule.win)
            } else {
                let losses = winner == nil ? 0 : lossesInARow[id, default: 0]
                pay(id, DuelRule.losses[min(losses, DuelRule.losses.count - 1)])
                if winner != nil { lossesInARow[id] = losses + 1 }
            }
        }
        let isDecided = states.values.contains { $0.roundWins >= config.roundsToWin }
        // Drawn rounds must not keep a duel going forever.
        let limit = states.count * (config.roundsToWin - 1) + 3
        if isDecided || round >= limit { return finish() }
        phase = .roundOver(until: lastTick + DuelRule.pause, winner: winner)
        return [.phaseChanged(phase)]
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
        case .duel:
            let left = states.values.filter(\.isAlive)
            return phase.isActive && left.count <= 1 ? endRound(winner: left.first?.id) : []
        case .coop:
            return []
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
        if a.roundWins != b.roundWins { return a.roundWins > b.roundWins }
        if a.stats.eliminations != b.stats.eliminations { return a.stats.eliminations > b.stats.eliminations }
        if a.stats.deaths != b.stats.deaths { return a.stats.deaths < b.stats.deaths }
        if a.stats.damageDealt != b.stats.damageDealt { return a.stats.damageDealt > b.stats.damageDealt }
        return a.id < b.id
    }

    private func outcome(ranking: [PlayerState]) -> MatchOutcome {
        let remaining = ranking.filter { !$0.hasForfeited }
        guard let first = remaining.first else { return .draw }
        switch config.mode {
        case .coop:
            return .draw
        case .teamDeathmatch:
            let sides = Set(remaining.map(\.team))
            if sides.count == 1, let side = sides.first { return .team(side) }
            if alphaScore == bravoScore { return .draw }
            return .team(alphaScore > bravoScore ? .alpha : .bravo)
        case .lastPlayerStanding:
            let alive = remaining.filter(\.isAlive)
            return alive.count == 1 ? .player(alive[0].id) : .draw
        case .duel:
            return remaining.count > 1 && remaining[1].roundWins == first.roundWins ? .draw : .player(first.id)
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
