import CoreGraphics
import Foundation
import Observation
import StrikeCore

/// What the raid screen shows. Published only when something in it changes.
struct RaidDisplay: Equatable {
    struct Boss: Equatable {
        var name: String
        var fraction: Double
        var isShielded: Bool
    }

    struct Threat: Equatable, Identifiable {
        let id: Int
        var bearing: Bearing
        var isWindingUp: Bool

        /// One arrow for several enemies in the same direction: whoever is about to attack, then the nearest.
        static func merged(_ all: [Threat]) -> [Threat] {
            var kept: [Threat] = []
            for threat in all.sorted(by: { ($0.isWindingUp ? 0 : 1, $0.bearing.distance) < ($1.isWindingUp ? 0 : 1, $1.bearing.distance) })
            where !kept.contains(where: { abs(remainder($0.bearing.screenAngle - threat.bearing.screenAngle, 2 * .pi)) < 0.3 }) { kept.append(threat) }
            return kept
        }
    }

    var health = 100
    var maximumHealth = 100
    var shield = 0
    var charge = 0.0
    /// Share of the running time that is left.
    var skillLeft: Double?
    var wave = 0
    var remaining = 0
    var score = 0
    var coins = 0
    var combo = 0
    var boss: Boss?
    /// Enemies out of view.
    var threats: [Threat] = []
    /// Screen points of enemies marked by the radar.
    var marks: [CGPoint] = []
}

struct RaidOutcome: Equatable {
    var result: RaidResult
    var isBest: Bool
    var before: CareerLevel
    var after: CareerLevel
}

/// Runs a solo raid: turns the rules' events into picture, sound and touch.
@MainActor
@Observable
final class RaidController {
    enum Phase: Equatable {
        case loading, ready, running, paused
        case choosing([Boon])
        case finished(RaidOutcome)
    }

    private(set) var phase = Phase.loading
    private(set) var display = RaidDisplay()
    private(set) var feedback: ShotFeedback?
    /// Counts up with every mark, so equal ones in a row are told apart.
    private(set) var feedbackCount = 0
    private(set) var isFiring = false
    private(set) var damageFlash = 0.0
    private(set) var hurtFrom: [DamageDirections.Hint] = []
    private(set) var announcement: String?
    /// Explains an enemy the first time it turns up.
    private(set) var hint: (name: String, text: String)?
    private(set) var boons: [(boon: Boon, level: Int)] = []
    let map: RaidMap
    let difficulty: RaidDifficulty
    let skill: SkillID
    let scene = GameScene(simulatedPlayers: false)
    let weapon: WeaponController
    let radar = RadarUnit(style: .sweep)

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private let stage: RaidStage
    @ObservationIgnored private var session: RaidSession
    @ObservationIgnored private var firingUntil: TimeInterval = 0
    @ObservationIgnored private var feedbackUntil: TimeInterval = 0
    @ObservationIgnored private var announcementUntil: TimeInterval = 0
    @ObservationIgnored private var hintUntil: TimeInterval = 0
    @ObservationIgnored private var known: Set<MonsterKind> = []
    @ObservationIgnored private var hits: [(from: Vec3, at: TimeInterval)] = []
    @ObservationIgnored private var finishAt: TimeInterval?
    @ObservationIgnored private var lastLowHealthAt: TimeInterval = 0
    @ObservationIgnored private var wasCharged = false
    @ObservationIgnored private var viewpoint = Viewpoint()
    private static let hurtDuration: TimeInterval = 1.2

    init(app: AppModel, map: RaidMap, difficulty: RaidDifficulty) {
        self.app = app
        self.map = map
        self.difficulty = difficulty
        skill = app.profile.loadout.skill
        scene.finish = { [weak app] in app?.progress.finish(of: $0) ?? .standard }
        weapon = WeaponController(loadout: app.profile.loadout, scene: scene, audio: app.audio, haptics: app.haptics, settings: app.settings)
        stage = RaidStage(scene: scene)
        session = RaidSession(map: map, difficulty: difficulty, skill: skill, seed: UInt64.random(in: 0...UInt64.max))
        scene.setDetectsPeople(false)
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
        scene.onFrame = { [weak self] in self?.update($0) }
        weapon.onShot = { [weak self] in self?.resolve($0) }
        weapon.setEnabled(false)
    }

    // MARK: Flow

    func load() async {
        scene.start()
        await scene.preload(app.profile.loadout.weapons)
        await MonsterEntity.load(Set(MonsterKind.allCases))
        weapon.respawn()
        weapon.setEnabled(false)
        if phase == .loading { phase = .ready }
    }

    func begin() {
        session = RaidSession(map: map, difficulty: difficulty, skill: skill, seed: UInt64.random(in: 0...UInt64.max), firstWave: Self.firstWave)
        session.cannotFall = RuntimeEnvironment.isUITest
        stage.clear()
        finishAt = nil
        hits = []
        boons = []
        damageFlash = 0
        wasCharged = false
        weapon.respawn()
        weapon.setEnabled(true)
        phase = .running
        app.audio.play(.matchStart)
        handle(session.start())
    }

    func pause() {
        guard phase == .running, finishAt == nil else { return }
        weapon.setEnabled(false)
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        weapon.setEnabled(true)
        phase = .running
    }

    /// Gives up and keeps what was earned so far.
    func surrender() { finish() }

    func choose(_ boon: Boon) {
        guard case .choosing = phase else { return }
        app.audio.play(.boon)
        app.haptics.play(.skill)
        let events = session.choose(boon)
        boons = Boon.allCases.compactMap { b in session.level(b) > 0 ? (b, session.level(b)) : nil }
        weapon.refill()
        weapon.setEnabled(true)
        phase = .running
        handle(events)
    }

    func useSkill() {
        guard phase == .running else { return }
        handle(session.useSkill())
    }

    func stop() {
        scene.stop()
        stage.clear()
        MonsterEntity.unload()
    }

    func applySettings() {
        weapon.settings = app.settings
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
    }

    /// UI tests cannot aim, so they step from wave to wave.
    func skipWave() { if RuntimeEnvironment.isUITest { session.clearWave() } }

    private static var firstWave: Int {
        RuntimeEnvironment.isUITest && ProcessInfo.processInfo.arguments.contains("-bossWave") ? 7 : 1
    }

    private func finish() {
        guard finishedOutcome == nil else { return }
        weapon.setEnabled(false)
        radar.isExpanded = false
        stage.clear()
        let result = session.result, before = app.level
        let isBest = app.recordRaid(result)
        phase = .finished(RaidOutcome(result: result, isBest: isBest, before: before, after: app.level))
        app.audio.play(result.isCleared ? .victory : .defeat)
        if result.isCleared { app.haptics.play(.victory) }
    }

    private var finishedOutcome: RaidOutcome? { if case .finished(let outcome) = phase { outcome } else { nil } }

    // MARK: Frame

    private func update(_ frame: GameScene.Frame) {
        viewpoint = frame.viewpoint
        weapon.update(frame)
        if feedback != nil, frame.now > feedbackUntil { feedback = nil }
        if isFiring, frame.now > firingUntil { isFiring = false }
        if announcement != nil, frame.now > announcementUntil { announcement = nil }
        if hint != nil, frame.now > hintUntil { hint = nil }
        if damageFlash > 0 { damageFlash = max(0, damageFlash - frame.dt * 1.6) }
        if case .choosing = phase { stage.updateRemains(Float(frame.dt)) }
        guard phase == .running else { return }

        handle(session.update(player: frame.cameraPosition, yaw: frame.cameraYaw, floor: scene.floorHeight ?? frame.cameraPosition.y - 1.4, dt: frame.dt))
        stage.update(session, dt: frame.dt)
        #if targetEnvironment(simulator)
        if RuntimeEnvironment.isShowingMotion { showMotion() }
        #endif
        updateDisplay(now: frame.now)
        radar.update(session.monsters.map { monster in
            Radar.Contact(RadarBlip(id: "m\(monster.id)", kind: monster.kind.isBoss ? .boss : monster.kind == .pylon || monster.isElite ? .special : .foe, position: monster.position, name: monster.kind.traits.name),
                          isKnown: session.isUsing(.radar))
        }, view: viewpoint, map: scene.scan?.layout.map, now: frame.now)
        if session.isOver {
            // The last blast deserves to be seen.
            if finishAt == nil { finishAt = frame.now + (session.phase == .won ? 2.6 : 1) }
            if let finishAt, frame.now >= finishAt { finish() }
        }
    }

    #if targetEnvironment(simulator)
    /// Looks at the nearest enemy and shoots once it is out of its rift.
    private func showMotion() {
        let nearest = session.monsters.min { a, b in
            (a.kind == .pylon ? 0 : 1, (a.position - viewpoint.position).length) < (b.kind == .pylon ? 0 : 1, (b.position - viewpoint.position).length)
        }
        guard let nearest else { return weapon.releaseTrigger() }
        scene.turn(to: nearest.weakPoint?.center ?? nearest.position)
        if nearest.activity == .arriving { weapon.releaseTrigger() } else if !isFiring { weapon.pressTrigger() }
    }
    #endif

    private func updateDisplay(now: TimeInterval) {
        var new = RaidDisplay()
        new.health = max(0, Int(session.health.rounded(.up)))
        new.maximumHealth = Int(session.maximumHealth)
        new.shield = Int(session.shield.rounded(.up))
        new.charge = (session.skillCharge * 50).rounded(.down) / 50
        if session.isUsing(skill) { new.skillLeft = ((session.skillUntil - session.time) / skill.raidDuration * 50).rounded() / 50 }
        new.wave = session.wave
        new.remaining = session.remaining
        new.score = session.score
        new.coins = session.coins
        new.combo = session.isComboRunning ? session.combo : 0
        if let boss = session.boss {
            new.boss = .init(name: boss.kind.traits.name, fraction: (boss.fraction * 200).rounded(.up) / 200, isShielded: session.isBossShielded)
        }
        new.threats = session.bearings(from: viewpoint).filter { !$0.bearing.isInView }
            .map { .init(id: $0.id, bearing: $0.bearing.rounded, isWindingUp: $0.isWindingUp) }
        if session.isUsing(.radar) { new.marks = session.monsters.compactMap { scene.screenPoint(of: $0.position) } }
        if new != display { display = new }

        hits.removeAll { now - $0.at > Self.hurtDuration }
        let directions = hits.enumerated().map { index, hit in
            DamageDirections.Hint(id: PlayerID(UInt8(index % 250)), bearing: viewpoint.bearing(to: hit.from).rounded,
                                  strength: 1 - (now - hit.at) / Self.hurtDuration)
        }
        if directions != hurtFrom { hurtFrom = directions }

        let isCharged = session.skillCharge >= 1
        if isCharged, !wasCharged { app.audio.play(.skillReady) }
        wasCharged = isCharged
        if session.health < session.maximumHealth * 0.3, session.health > 0, now - lastLowHealthAt > 1.6 {
            lastLowHealthAt = now
            app.audio.play(.lowHealth, gain: 0.6)
        }
    }

    // MARK: Shooting

    private func resolve(_ shot: FiredShot) {
        firingUntil = shot.at + 0.1
        if !isFiring { isFiring = true }
        guard phase == .running, let ray = scene.aimRay else {
            scene.launchTracer(to: nil, shot: shot)
            return
        }
        let (end, events) = session.fire(ray: ray, weapon: shot.weapon, spread: shot.spread, isSteady: shot.isSteady)
        scene.launchTracer(to: end, shot: shot)
        handle(events)
        showHits(events)
    }

    /// One mark for everything a shot did.
    private func showHits(_ events: [RaidEvent]) {
        var damage = 0, isWeak = false, isKill = false, isBlocked = false
        for event in events {
            switch event {
            case .hit(_, _, let amount, let weak):
                damage += amount
                isWeak = isWeak || weak
            case .died: isKill = true
            case .blocked: isBlocked = true
            default: break
            }
        }
        if isKill {
            show(.eliminated)
        } else if damage > 0 {
            show(isWeak ? .weakPoint(damage: damage) : .confirmed(damage: damage))
        } else if isBlocked {
            show(.blocked("SHIELDED: BREAK THE PYLONS"))
        }
        if damage > 0 {
            app.audio.play(isWeak ? .weakHit : .hitConfirm)
            app.haptics.play(isWeak ? .weakPoint : .hitConfirmed)
        }
    }

    private func show(_ new: ShotFeedback) {
        feedback = new
        feedbackCount += 1
        feedbackUntil = GameClock.now + new.duration
    }

    // MARK: Events

    private func handle(_ events: [RaidEvent]) {
        for event in events {
            stage.show(event)
            play(event)
        }
    }

    private func pan(to point: Vec3) -> Double {
        sin(DamageDirections.clockwiseAngle(from: viewpoint.position, yaw: viewpoint.yaw, to: point))
    }

    /// Quieter with distance.
    private func gain(at point: Vec3) -> Double { min(1, 1.6 / max(1, (point - viewpoint.position).length)) }

    private func announce(_ text: String, for duration: TimeInterval = 1.8) {
        announcement = text
        announcementUntil = GameClock.now + duration
    }

    private func play(_ event: RaidEvent) {
        let audio = app.audio, haptics = app.haptics
        switch event {
        case .waveStarted(let wave, let isBoss):
            announce(isBoss ? "BOSS INCOMING" : map.waveCount.map { "WAVE \(wave) OF \($0)" } ?? "WAVE \(wave)", for: 2.2)
            audio.play(isBoss ? .roar : .countdownTick)
        case .waveCleared:
            announce("WAVE CLEARED")
            audio.play(.coin)
        case .boonsOffered(let offered):
            weapon.setEnabled(false)
            phase = .choosing(offered)
        case .arrived(_, let kind, let at):
            audio.play(.riftOpen, gain: 0.7 * gain(at: at), pan: pan(to: at))
            if known.insert(kind).inserted {
                hint = (kind.traits.name, kind.traits.hint)
                hintUntil = GameClock.now + 5
            }
            if kind.isBoss {
                announce(kind.traits.name, for: 2.6)
                audio.play(.roar)
                haptics.play(.explosion)
            }
        case .windUp(let id, let kind):
            let at = session.monsters.first { $0.id == id }?.position ?? viewpoint.position
            audio.play(kind.isBoss ? .roar : .windUp, gain: kind.isBoss ? 0.5 : 0.7 * gain(at: at), pan: pan(to: at))
        case .fired(let kind, let from):
            let cue: SoundCue = switch kind { case .bolt: .enemyShot; case .glob: .enemySpit; case .heavy: .enemyHeavy }
            audio.play(cue, gain: gain(at: from), pan: pan(to: from))
        case .died(let kind, let at, _, let coins):
            audio.play(kind.isBoss ? .bossDown : .enemyDown, gain: kind.isBoss ? 1 : 0.4 + 0.6 * gain(at: at), pan: pan(to: at))
            if kind.isBoss { haptics.play(.explosion) }
            if coins > 0 { audio.play(.coin, gain: 0.5) }
        case .explosion(let at, _):
            audio.play(.explosion, gain: gain(at: at), pan: pan(to: at))
            haptics.play(.explosion)
            weapon.knock(0.8 * gain(at: at))
        case .arc: audio.play(.jam, gain: 0.35)
        case .blocked: audio.play(.shieldHit, gain: 0.6)
        case .projectileDestroyed(let at): audio.play(.targetPop, gain: 0.5 * gain(at: at), pan: pan(to: at))
        case .nearMiss(let from): audio.play(.whoosh, pan: pan(to: from))
        case .bossPhase:
            announce("SHIELD UP: BREAK THE PYLONS", for: 3)
            audio.play(.shieldUp)
        case .playerHurt(let amount, let from):
            damageFlash = min(1, 0.45 + Double(amount) / 30)
            weapon.knock(pan(to: from) < 0 ? 0.6 + Double(amount) / 40 : -0.6 - Double(amount) / 40)
            hits.append((from, GameClock.now))
            audio.play(.damageTaken, pan: pan(to: from))
            haptics.play(.damage)
        case .shieldHeld(let from):
            hits.append((from, GameClock.now))
            audio.play(.shieldHit, pan: pan(to: from))
        case .healed: audio.play(.healing, gain: 0.6)
        case .secondWind:
            announce("SECOND WIND", for: 2.4)
            audio.play(.healing)
            haptics.play(.lowHealth)
        case .skillUsed(let skill):
            if skill == .overcharge { weapon.overcharge(for: skill.raidDuration) }
            announce(skill.name)
            audio.play(skill.cue)
            haptics.play(.skill)
        case .won: announce("RAID CLEARED", for: 3)
        case .lost:
            announce("YOU ARE DOWN", for: 3)
            weapon.eliminate()
        case .hit: break
        }
    }
}

extension SkillID {
    var cue: SoundCue {
        switch self {
        case .shield: .shieldUp
        case .heal: .healing
        case .overcharge: .overcharge
        case .radar: .radarPing
        case .jammer: .jam
        case .cloak: .cloak
        }
    }
}
