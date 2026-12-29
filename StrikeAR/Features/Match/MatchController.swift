import CoreGraphics
import Foundation
import Observation
import StrikeCore

struct FeedEntry: Identifiable, Equatable {
    let id: Int
    var shooter: String
    var target: String
    var weapon: String
    var expiresAt: TimeInterval
}

struct EliminationInfo: Equatable {
    var shooter: String
    /// Nil when a frag did it.
    var weapon: WeaponDefinition?
    var isOwnFault = false
}

/// Connects camera tracking, the local weapon and the room during a match.
@MainActor
@Observable
final class MatchController {
    private(set) var feedback: ShotFeedback?
    private(set) var feedbackCount = 0
    private(set) var isFiring = false
    private(set) var feed: [FeedEntry] = []
    /// 0...1, fades after each hit taken.
    private(set) var damageFlash = 0.0
    /// Where recent attackers are, in view or not.
    private(set) var damageHints: [DamageDirections.Hint] = []
    private(set) var secondsLeft = 0
    private(set) var countdown: Int?
    private(set) var respawnIn: Int?
    private(set) var isLoaded = false
    /// Name of the confirmed player under the reticle.
    private(set) var targetLabel: (name: String, isFriendly: Bool)?
    /// Players whose phones cannot be located, so they cannot be hit right now.
    private(set) var unlinked: [String] = []
    /// Short message about streaks, the lead or the time.
    private(set) var announcement: String?
    /// Who took the player out, until they are back.
    private(set) var eliminatedBy: EliminationInfo?
    /// Everyone in the room while the radar runs.
    private(set) var radar: [DamageDirections.Hint] = []
    /// The finger is on the throw button.
    private(set) var isAimingThrow = false
    /// 0...1 while blinded by a flash.
    private(set) var blindness = 0.0
    /// Frags close enough to hurt, clockwise from straight ahead.
    private(set) var fragWarnings: [Bearing] = []
    /// Cash at the start of the last round, to show what it brought.
    private(set) var cashBefore = 0
    let scene: GameScene
    let weapon: WeaponController
    let room: RoomSession

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private let gadgets: GadgetStage
    @ObservationIgnored private var throwID: UInt32
    @ObservationIgnored private var blindedAt: (time: TimeInterval, strength: Double) = (-.infinity, 0)
    @ObservationIgnored private var shots = ShotQueue()
    @ObservationIgnored private var announcer: Announcer
    @ObservationIgnored private var announcements: [String] = []
    @ObservationIgnored private var announcementUntil: TimeInterval = 0
    @ObservationIgnored private var damageDirections = DamageDirections()
    @ObservationIgnored private var viewpoint = Viewpoint()
    @ObservationIgnored private var shotID: UInt32
    @ObservationIgnored private var feedbackUntil: TimeInterval = 0
    @ObservationIgnored private var firingUntil: TimeInterval = 0
    @ObservationIgnored private var nextFeedID = 0
    @ObservationIgnored private var wasAlive = true
    @ObservationIgnored private var lastLabelAt: TimeInterval = 0
    @ObservationIgnored private var lastLowHealthAt: TimeInterval = 0
    @ObservationIgnored private let linker: PhoneLinker
    /// Opponents who have just given themselves away, and until when the map shows them.
    @ObservationIgnored private var exposed: [PlayerID: TimeInterval] = [:]
    /// Teammates, and opponents who shoot without a suppressor.
    let map = RadarUnit(style: .versus)

    init(app: AppModel, room: RoomSession) {
        self.app = app
        self.room = room
        // IDs must stay unique if this controller is rebuilt mid-match after a reconnect.
        shotID = UInt32.random(in: 0..<1_000_000) * 1000
        throwID = shotID
        scene = app.scene(for: room)
        gadgets = GadgetStage(scene: scene)
        linker = PhoneLinker(scene: scene, room: room)
        scene.finish = { [weak app] in app?.progress.finish(of: $0) ?? .standard }
        announcer = Announcer(me: room.playerID, mode: room.snapshot?.config.mode ?? .freeForAll, players: room.snapshot?.players ?? [])
        app.shotLog = ShotLog()
        weapon = WeaponController(loadout: room.localState?.loadout ?? app.profile.loadout, scene: scene,
                                  audio: app.audio, haptics: app.haptics, settings: app.settings)
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
        scene.beginMatch { [weak self] in self?.update($0) }
        weapon.onShot = { [weak self] in self?.fire($0) }
        weapon.onEvent = { [weak self] in self?.forward($0, $1) }
        weapon.setEnabled(false)
        gadgets.onBounce = { [weak self] in self?.play(.bounce, at: $0, gain: 0.7) }
        app.currentMatch = self
    }

    func load() async {
        room.onMatchEvent = { [weak self] in self?.handle($0) }
        await scene.preload(upcomingWeapons)
        guard app.currentMatch === self else { return }
        scene.showWeapon(weapon.display.weapon.id)
        isLoaded = true
    }

    /// Everything the player may hold next.
    private var upcomingWeapons: [WeaponID] {
        guard let me = room.localState else { return app.profile.loadout.weapons }
        if room.snapshot?.config.mode == .duel { return me.loadout.weapons }
        guard room.snapshot?.config.mode == .gunGame else {
            return me.loadout.weapons + (room.localEntry?.loadout.weapons ?? []).filter { !me.loadout.weapons.contains($0) }
        }
        let step = me.stats.eliminations
        return Array(GameMode.ladder[min(step, GameMode.ladder.count - 1)..<min(step + 2, GameMode.ladder.count)])
    }

    /// Used from the next life on.
    func chooseNextLoadout(_ loadout: Loadout) {
        app.choose(loadout)
        room.setLoadout(loadout)
        Task { await scene.preload(upcomingWeapons) }
    }

    func stop() {
        gadgets.remove()
        // After a rescan the next match may already be running when this one leaves the screen.
        guard app.currentMatch === self else { return }
        app.currentMatch = nil
        scene.endMatch()
        room.onMatchEvent = nil
    }

    // MARK: Linking phones

    private func updateLinks(now: TimeInterval) {
        let missing = linker.update(now: now)
        if missing != unlinked { unlinked = missing }
    }

    /// Settings can change while playing, and heat can lower the quality.
    func applySettings() {
        weapon.settings = app.settings
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
    }

    var names: [PlayerID: String] {
        Dictionary(uniqueKeysWithValues: (room.snapshot?.players ?? []).map { ($0.id, $0.nickname) })
    }

    // MARK: Shooting

    private func fire(_ fired: FiredShot) {
        let now = fired.at
        firingUntil = now + 0.1
        if !isFiring { isFiring = true }
        shotID += 1
        let shot = aim(fired.weapon, id: shotID, now: now, spread: fired.spread, isSteady: fired.isSteady)
        // The tracer cannot wait for the decision.
        var end: Vec3?
        if case .hit(let hit) = shots.preview(shot, now: now) {
            end = scene.aimRay.map { $0.origin + $0.direction * (hit.distance ?? 4) }
        }
        scene.launchTracer(to: end, shot: fired)
        shots.add(.shot(shot))
        sendDecided(now: now)
    }

    private func aim(_ definition: WeaponDefinition, id: UInt32, now: TimeInterval, spread: Double = 0, isSteady: Bool = false) -> AimedShot {
        let reticle = scene.mapper.tracking(fromScreen: scene.reticlePoint)
        return AimedShot(id: id, weapon: definition.id, firedAt: now, pictureTime: scene.tracking.pictureTime, reticle: reticle,
                         reticleDepth: scene.tracking.depth(at: reticle),
                         // Long bursts have to be aimed more carefully.
                         tolerance: definition.aimTolerance * (1 - 0.35 * spread), isSteady: isSteady)
    }

    /// Shots wait up to a quarter of a second for the result of their own picture; reloads keep their place behind them.
    private func sendDecided(now: TimeInterval) {
        for output in shots.drain(now: now) {
            switch output {
            case .shot(let shot, let resolution): finish(shot, resolution, now)
            case .reloadStarted(let id, let at): room.reportReload(id, at: at)
            case .reloadCancelled(let id, let at): room.reportReloadCancelled(id, at: at)
            case .reloadPerfected(let id, let at): room.reportPerfectReload(id, at: at)
            }
        }
    }

    private func finish(_ shot: AimedShot, _ decided: ShotResolution, _ now: TimeInterval) {
        let resolution = scene.status.warning?.blocksShooting == true ? .trackingUnavailable : decided
        var claim: HitClaim?
        switch resolution {
        case .hit(let hit):
            claim = hit
            // Only the host can confirm; until then this is a pending mark.
            show(.pending, now)
        case .miss: show(.blocked("MISS"), now)
        case .headArea: show(.blocked("AIM AT THE BODY"), now)
        case .unidentifiedTarget: show(.blocked("NOT IDENTIFIED"), now)
        case .ambiguousTarget: show(.blocked("TARGETS OVERLAP"), now)
        case .obstructed: show(.blocked("OBSTRUCTED"), now)
        case .trackingUnavailable: show(.trackingUnavailable, now)
        }
        app.shotLog.add(resolution)
        room.reportShot(ShotReport(shotID: shot.id, weapon: shot.weapon, firedAt: room.hostTime(shot.firedAt), claim: claim, isSteady: shot.isSteady))
    }

    private func forward(_ event: WeaponEvent, _ now: TimeInterval) {
        switch event {
        case .reloadStarted(let id, _): shots.add(.reloadStarted(id, at: now))
        case .reloadCancelled(let id): shots.add(.reloadCancelled(id, at: now))
        case .reloadPerfected(let id): shots.add(.reloadPerfected(id, at: now))
        default: return
        }
        sendDecided(now: now)
    }

    // MARK: Authoritative events

    private func handle(_ event: MatchEvent) {
        let now = GameClock.now
        let me = room.playerID
        expose(event, now: now)
        switch event {
        case .damage(let shooter, let target, let weaponID, let amount, _, let remaining):
            if shooter == me {
                show(.confirmed(damage: amount), now)
                app.audio.play(.hitConfirm)
                app.haptics.play(.hitConfirmed)
            }
            if target == me {
                damageFlash = 1
                weapon.knock(0.9)
                // A suppressor hides where it came from.
                let isSilent = room.snapshot?.player(shooter)?.loadout[fitting: weaponID][.muzzle] == .suppressor
                if !isSilent { damageDirections.add(shooter, at: now) }
                updateDamageHints(now: now)
                // Heard from where the shot came, quieter than the player's own weapon.
                let pan = damageHints.first { $0.id == shooter }.map { sin($0.bearing.turn) } ?? 0
                app.audio.play(.shot(weaponID), gain: isSilent ? 0.2 : 0.55, pan: pan)
                app.audio.play(.damageTaken, pan: pan)
                app.haptics.play(remaining > 0 && isLow(remaining) ? .lowHealth : .damage)
            }
        case .elimination(let shooter, let target, let weaponID, _):
            addFeed(shooter, target, weaponID, now)
            announce(announcer.elimination(shooter: shooter, target: target, isTeamKill: shooter == target || isTeamKill(shooter, target), now: now))
            if shooter == me, target != me {
                show(.eliminated, now)
                app.audio.play(.elimination)
            }
            if target == me {
                eliminatedBy = EliminationInfo(shooter: names[shooter] ?? "?", weapon: weaponID.map { WeaponCatalog.standard[$0] }, isOwnFault: shooter == me)
                weapon.eliminate()
            }
        case .shieldHit(let shooter, let target, let absorbed, _):
            if shooter == me {
                show(.confirmed(damage: absorbed), now)
                app.audio.play(.shieldHit, gain: 0.7)
                app.haptics.play(.hitConfirmed)
            }
            if target == me {
                app.audio.play(.shieldHit)
                app.haptics.play(.roundLoaded)
            }
        case .skillUsed(let id, let skill): showSkill(skill, of: id)
        case .respawn(let id) where id == me:
            eliminatedBy = nil
            damageFlash = 0
            damageDirections.removeAll()
        case .shotRejected(_, _, let reason):
            if let text = Self.explain(reason) { show(.blocked(text), now) }
        case .ammoSync(_, let id, let ammo):
            weapon.applySync(weapon: id, ammo: ammo)
        case .gadgetThrown(let id, let thrown) where id != me: showThrow(thrown, by: id, now: now)
        case .blast(let thrower, let target, let amount, _):
            if thrower == me, target != me {
                show(.confirmed(damage: amount), now)
                app.audio.play(.hitConfirm)
                app.haptics.play(.hitConfirmed)
            }
            if target == me {
                damageFlash = 1
                weapon.knock(1.4)
                app.audio.play(.damageTaken)
                app.haptics.play(.explosion)
            }
        case .phaseChanged(.active):
            app.audio.play(.matchStart)
            cashBefore = room.localState?.cash ?? 0
        case .phaseChanged(.shopping):
            gadgets.clear()
            eliminatedBy = nil
            damageFlash = 0
            app.audio.play(.boon, gain: 0.5)
        case .phaseChanged(.countdown) where room.snapshot?.config.mode == .duel:
            // Everyone starts the round with full magazines, whatever is left of the last one.
            weapon.respawn(with: room.localState?.loadout)
        case .phaseChanged(.roundOver(_, let winner)):
            if winner != nil { app.audio.play(winner == me ? .victory : .defeat, gain: 0.6) }
        default:
            break
        }
    }

    // MARK: Gadgets

    var canThrow: Bool {
        guard let me = room.localState, me.isAlive, me.gadgets > 0 else { return false }
        return room.snapshot?.phase.isActive == true && room.status == .connected
    }

    /// Shows where it would land while the finger stays down.
    func beginThrow() {
        guard canThrow else {
            app.audio.play(.dryFire)
            return
        }
        weapon.releaseTrigger()
        isAimingThrow = true
    }

    func endThrow() {
        guard isAimingThrow else { return }
        isAimingThrow = false
        gadgets.showArc(nil)
        guard canThrow, let gadget = room.localState?.loadout.gadget, let start = throwStart else { return }
        let now = GameClock.now
        throwID += 1
        let others = scene.tracking.snapshot.phones.compactMap { phone in phone.world.map { GadgetThrow.Mark(player: phone.player, position: $0) } }
            .filter { $0.player != room.playerID }
        let thrown = GadgetThrow(id: throwID, gadget: gadget, at: room.hostTime(now), origin: start.origin, velocity: start.velocity, floor: start.floor,
                                 thrower: viewpoint.position, others: others)
        room.throwGadget(thrown)
        // Shown at once; the host only decides what it does.
        if let me = room.playerID { gadgets.add(thrown, by: me, startedAt: now) }
        app.audio.play(.whoosh)
        app.haptics.play(.bolt)
        weapon.knock(0.7)
    }

    private var throwStart: (origin: Vec3, velocity: Vec3, floor: Double)? {
        guard let ray = scene.aimRay else { return nil }
        return (ray.origin + ray.direction * 0.35 - Vec3(0, 0.08, 0), GadgetFlight.velocity(along: ray.direction), scene.floorHeight ?? viewpoint.position.y - 1.4)
    }

    private func showThrow(_ thrown: GadgetThrow, by owner: PlayerID, now: TimeInterval) {
        // Needs both phones to know where the other one is. Without that it cannot hurt this player either.
        guard let me = room.playerID, let at = scene.tracking.snapshot.phones.first(where: { $0.player == owner })?.world,
              let mine = thrown.seen(by: me, at: viewpoint.position, thrower: at) else { return }
        // It is already a little way along when the message arrives.
        gadgets.add(mine, by: owner, startedAt: now - min(0.5, max(0, room.hostNow - thrown.at)))
        play(.whoosh, at: at, gain: 0.8)
    }

    private func updateGadgets(_ frame: GameScene.Frame) {
        let now = frame.now, isActive = room.snapshot?.phase.isActive == true
        #if targetEnvironment(simulator)
        // A UI test cannot take pictures while it holds a button.
        if RuntimeEnvironment.isShowingMotion, canThrow, !isAimingThrow { beginThrow() }
        #endif
        if isAimingThrow {
            if canThrow, let start = throwStart, let gadget = room.localState?.loadout.gadget {
                let flight = GadgetFlight(origin: start.origin, velocity: start.velocity, floor: start.floor, duration: gadget.fuse)
                gadgets.showArc(flight, reach: gadget == .frag ? GadgetID.blastRadius : gadget == .smoke ? GadgetID.smokeRadius : 0.5)
            } else {
                isAimingThrow = false
                gadgets.showArc(nil)
            }
        }
        for landing in gadgets.update(now: now, dt: frame.dt) { land(landing, isActive: isActive, now: now) }

        let hidden = Set(scene.tracking.snapshot.phones.filter { phone in phone.world.map { gadgets.isHidden($0, now: now) } ?? false }.map(\.player))
        if hidden != scene.hiddenPlayers { scene.hiddenPlayers = hidden }
        // A step beyond the blast, so there is still time to stay out of it.
        let warnings = room.localState?.isAlive != true ? [] : gadgets.fragTargets
            .filter { GadgetID.distance(from: $0, toBodyBelow: viewpoint.position) < GadgetID.blastRadius + 0.8 }
            .map { viewpoint.bearing(to: $0).rounded }
        if warnings != fragWarnings { fragWarnings = warnings }
        let age = now - blindedAt.time
        let blind = blindedAt.strength * (1 - Ease.smooth(age, 0.5, 2.2))
        if abs(blind - blindness) > 0.004 || (blind == 0 && blindness != 0) { blindness = blind }
    }

    private func land(_ landing: GadgetStage.Landing, isActive: Bool, now: TimeInterval) {
        let distance = GadgetID.distance(from: landing.point, toBodyBelow: viewpoint.position)
        switch landing.thrown.gadget {
        case .frag:
            play(.explosion, at: landing.point)
            if distance < 4 {
                app.haptics.play(.explosion)
                weapon.knock(1.2 - distance * 0.2)
            }
            guard landing.owner == room.playerID, isActive else { return }
            // This phone knows where it landed, so it measures for everyone.
            var reaches = scene.tracking.snapshot.phones.compactMap { phone in
                phone.world.map { BlastReach(player: phone.player, distance: GadgetID.distance(from: landing.point, toBodyBelow: $0)) }
            }.filter { $0.player != room.playerID }
            if let me = room.playerID { reaches.append(BlastReach(player: me, distance: distance)) }
            room.reportBlast(landing.thrown.id, reaches.filter { $0.distance < GadgetID.blastRadius })
        case .smoke: play(.smoke, at: landing.point)
        case .flash:
            play(.flash, at: landing.point)
            guard let ray = scene.aimRay, room.localState?.isAlive == true else { return }
            let way = landing.point - viewpoint.position
            let angle = acos(min(1, max(-1, way.normalized.dot(ray.direction))))
            let strength = GadgetID.flashStrength(distance: way.length, angle: angle)
            if strength > 0.05 { blindedAt = (now, strength) }
        }
    }

    /// Heard from where it is.
    private func play(_ cue: SoundCue, at point: Vec3, gain: Double = 1) {
        let distance = (point - viewpoint.position).length
        let angle = DamageDirections.clockwiseAngle(from: viewpoint.position, yaw: viewpoint.yaw, to: point)
        app.audio.play(cue, gain: gain / (1 + distance * 0.18), pan: sin(angle) * 0.8)
    }

    // MARK: Duel

    func buy(_ item: ShopItem) {
        app.audio.play(.coin)
        room.buy(item)
    }

    // MARK: Skills

    func useSkill() {
        guard let me = room.localState, me.isAlive, me.skillCharge >= 1 else { return }
        room.useSkill()
    }

    /// Share of the running time that is left.
    var skillLeft: Double? {
        guard let me = room.localState, me.skillUntil > room.hostNow else { return nil }
        return min(1, (me.skillUntil - room.hostNow) / me.loadout.skill.duration)
    }

    private var isJammed: Bool { (room.localState?.jammedUntil ?? 0) > room.hostNow }

    private func isCloaked(_ id: PlayerID) -> Bool { room.snapshot?.player(id)?.isUsing(.cloak, at: room.hostNow) == true }

    private func showSkill(_ skill: SkillID, of id: PlayerID) {
        if id == room.playerID {
            app.audio.play(skill.cue)
            app.haptics.play(.skill)
            if skill == .overcharge { weapon.overcharge(for: skill.duration) }
        } else if skill == .jammer, !isTeamKill(id, room.playerID ?? id) {
            app.audio.play(.jam)
            announcements.append("JAMMED")
        }
    }

    private func updateRadar(now: TimeInterval) {
        var new: [DamageDirections.Hint] = []
        if let me = room.localState, me.isUsing(.radar, at: room.hostNow), !isJammed {
            let isTeam = room.snapshot?.config.mode.isTeamBased == true
            for phone in scene.tracking.snapshot.phones {
                guard phone.player != me.id, let other = room.snapshot?.player(phone.player), other.isAlive, !isTeam || other.team != me.team,
                      !isCloaked(other.id), !scene.hiddenPlayers.contains(other.id), let at = phone.world else { continue }
                new.append(.init(id: other.id, bearing: viewpoint.bearing(to: at).rounded, strength: 1))
            }
        }
        if new != radar { radar = new }
    }

    /// Hitting someone is loud: everybody's map shows from where, unless the weapon has a suppressor.
    private func expose(_ event: MatchEvent, now: TimeInterval) {
        switch event {
        case .damage(let shooter, _, let weaponID, _, _, _):
            guard room.snapshot?.player(shooter)?.loadout[fitting: weaponID][.muzzle] != .suppressor else { return }
            exposed[shooter] = now + 2.6
        case .shieldHit(let shooter, _, _, _): exposed[shooter] = now + 2.6
        case .gadgetThrown(let id, _): exposed[id] = now + 1.5
        default: break
        }
    }

    private func updateMap(now: TimeInterval) {
        guard let me = room.localState else { return }
        let isTeam = room.snapshot?.config.mode.isTeamBased == true
        let contacts = scene.tracking.snapshot.phones.compactMap { phone -> Radar.Contact? in
            guard phone.player != me.id, let other = room.snapshot?.player(phone.player), other.isAlive, let at = phone.world else { return nil }
            let isMate = isTeam && other.team == me.team
            let isShown = isMate || !isJammed && !isCloaked(other.id) && !scene.hiddenPlayers.contains(other.id) && (now < exposed[other.id] ?? 0 || me.isUsing(.radar, at: room.hostNow))
            guard isShown else { return nil }
            return Radar.Contact(RadarBlip(id: "p\(other.id.rawValue)", kind: isMate ? .teammate : .opponent, position: at, name: other.nickname), isKnown: true)
        }
        map.update(contacts, view: viewpoint, map: scene.scan?.layout.map, now: now)
    }

    private static func explain(_ reason: ShotRejection) -> String? {
        switch reason {
        case .targetProtected: "PROTECTED"
        case .friendlyFire: "TEAMMATE"
        case .targetEliminated: "ALREADY DOWN"
        case .lowConfidence, .staleTracking: "NOT CONFIRMED"
        default: nil
        }
    }

    private func isTeamKill(_ a: PlayerID, _ b: PlayerID) -> Bool {
        guard let snapshot = room.snapshot, snapshot.config.mode.isTeamBased else { return false }
        return snapshot.player(a)?.team == snapshot.player(b)?.team
    }

    private func isLow(_ health: Int) -> Bool { Double(health) <= Double(room.snapshot?.config.maxHealth ?? 100) * 0.3 }

    private func announce(_ new: [Announcement]) {
        let names = names
        announcements += new.map { $0.text(names: names) }
        // Old news is not worth waiting for.
        if announcements.count > 3 { announcements.removeFirst(announcements.count - 3) }
    }

    private func updateAnnouncement(now: TimeInterval) {
        guard now >= announcementUntil else { return }
        let next = announcements.isEmpty ? nil : announcements.removeFirst()
        if next != nil { announcementUntil = now + 1.7 }
        if next != announcement { announcement = next }
    }

    private func addFeed(_ shooter: PlayerID, _ target: PlayerID, _ weaponID: WeaponID?, _ now: TimeInterval) {
        nextFeedID += 1
        let names = names
        feed.append(FeedEntry(id: nextFeedID, shooter: names[shooter] ?? "?", target: names[target] ?? "?",
                              weapon: weaponID.map { WeaponCatalog.standard[$0].name } ?? "FRAG", expiresAt: now + 5))
        if feed.count > 4 { feed.removeFirst() }
    }

    /// Follows the attackers while the player turns towards them.
    private func updateDamageHints(now: TimeInterval) {
        let hints = isJammed ? [] : damageDirections.hints(phones: scene.tracking.snapshot.phones, from: viewpoint, now: now)
        if hints != damageHints { damageHints = hints }
    }

    // MARK: Frame

    private func update(_ frame: GameScene.Frame) {
        syncWithMatch(now: frame.now)
        shots.record(scene.tracking.snapshot)
        weapon.update(frame)
        sendDecided(now: frame.now)
        if feedback != nil, frame.now > feedbackUntil { feedback = nil }
        if isFiring, frame.now > firingUntil { isFiring = false }
        updateAnnouncement(now: frame.now)
        if damageFlash > 0 {
            damageFlash = max(0, damageFlash - frame.dt * 1.4)
        }
        viewpoint = frame.viewpoint
        updateDamageHints(now: frame.now)
        updateRadar(now: frame.now)
        updateMap(now: frame.now)
        updateGadgets(frame)
        if let oldest = feed.first, frame.now > oldest.expiresAt { feed.removeFirst() }
        if frame.now - lastLabelAt > 0.1 {
            lastLabelAt = frame.now
            updateTargetLabel(now: frame.now)
            updateLinks(now: frame.now)
        }
    }

    private func syncWithMatch(now: TimeInterval) {
        guard let snapshot = room.snapshot else { return }
        let hostNow = room.hostNow
        switch snapshot.phase {
        case .countdown(let startsAt):
            let left = max(1, Int((startsAt - hostNow).rounded(.up)))
            if countdown != left {
                countdown = left
                app.audio.play(.countdownTick)
            }
            setSeconds(Int(snapshot.config.mode == .duel ? snapshot.config.roundDuration : snapshot.config.duration))
        case .active(let endsAt):
            if countdown != nil { countdown = nil }
            setSeconds(Int(max(0, endsAt - hostNow).rounded(.up)))
            if let news = announcer.tick(remaining: endsAt - hostNow) { announce([news]) }
        case .paused(let remaining):
            setSeconds(Int(remaining.rounded(.up)))
        case .shopping(let until), .roundOver(let until, _):
            if countdown != nil { countdown = nil }
            setSeconds(Int(max(0, until - hostNow).rounded(.up)))
        case .lobby, .linking, .ended:
            break
        }

        // The snapshot is the source of truth; events only make changes feel immediate.
        let isAlive = room.localState?.isAlive ?? true
        if wasAlive, !isAlive { weapon.eliminate() }
        if !wasAlive, isAlive {
            eliminatedBy = nil
            weapon.respawn(with: room.localState?.loadout)
        } else if isAlive, let loadout = room.localState?.loadout, loadout != weapon.loadout {
            // The next weapon of a gun game.
            weapon.respawn(with: loadout)
            app.audio.play(.weaponSwitch)
            Task { await scene.preload(upcomingWeapons) }
        }
        wasAlive = isAlive
        if isAlive { weapon.setEnabled(snapshot.phase.isActive && isLoaded && room.status == .connected) }

        let wait = room.localState?.respawnAt.map { max(1, Int(($0 - hostNow).rounded(.up))) }
        if wait != respawnIn { respawnIn = wait }

        if let me = room.localState, isAlive, isLow(me.health), snapshot.phase.isActive, now - lastLowHealthAt > 1.6 {
            lastLowHealthAt = now
            app.audio.play(.lowHealth, gain: 0.6)
        }
    }

    private func setSeconds(_ value: Int) { if value != secondsLeft { secondsLeft = value } }

    private func updateTargetLabel(now: TimeInterval) {
        var label: (name: String, isFriendly: Bool)?
        if scene.status.warning?.blocksShooting != true, !isJammed,
           case .hit(let claim) = shots.preview(aim(weapon.display.weapon, id: 0, now: now), now: now), let state = room.snapshot?.player(claim.target), !isCloaked(claim.target), !scene.hiddenPlayers.contains(claim.target) {
            let isTeam = room.snapshot?.config.mode.isTeamBased == true
            label = (state.nickname, isTeam && state.team == room.localState?.team)
        }
        if label?.name != targetLabel?.name || label?.isFriendly != targetLabel?.isFriendly { targetLabel = label }
    }

    private func show(_ new: ShotFeedback, _ now: TimeInterval) {
        feedback = new
        feedbackCount += 1
        feedbackUntil = now + new.duration
    }
}
