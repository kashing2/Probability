import Foundation
import Observation
import StrikeCore

/// Runs the solo drill: world-space targets, real weapon handling, local statistics.
@MainActor
@Observable
final class TrainingController {
    enum Phase: Equatable { case loading, ready, running, paused, finished }

    private(set) var phase = Phase.loading
    private(set) var stats = TrainingStats()
    private(set) var secondsLeft: Int
    private(set) var feedback: ShotFeedback?
    private(set) var feedbackCount = 0
    private(set) var isFiring = false
    let scene = GameScene(simulatedPlayers: false)
    let weapon: WeaponController
    let radar = RadarUnit(style: .sweep)

    @ObservationIgnored private var session: TrainingSession
    @ObservationIgnored private var feedbackUntil: TimeInterval = 0
    @ObservationIgnored private var firingUntil: TimeInterval = 0
    @ObservationIgnored private let app: AppModel
    private static let duration: TimeInterval = 60

    init(app: AppModel) {
        self.app = app
        scene.finish = { [weak app] in app?.progress.finish(of: $0) ?? .standard }
        weapon = WeaponController(loadout: app.profile.loadout, scene: scene, audio: app.audio, haptics: app.haptics, settings: app.settings)
        session = Self.makeSession()
        secondsLeft = Int(Self.duration)
        scene.setDetectsPeople(app.settings.showsSkeleton)
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
        scene.onFrame = { [weak self] in self?.update($0) }
        weapon.onShot = { [weak self] in self?.resolveShot($0) }
        weapon.onEvent = { [weak self] in self?.noteReload($0, $1) }
    }

    private static func makeSession() -> TrainingSession {
        TrainingSession(duration: duration, seed: UInt64.random(in: 0...UInt64.max))
    }

    func load() async {
        scene.start()
        await scene.preload(app.profile.loadout.weapons)
        weapon.respawn()
        if phase == .loading { phase = .ready }
    }

    func begin() {
        scene.removeAllTargets()
        session = Self.makeSession()
        session.start(now: GameClock.now)
        stats = session.stats
        weapon.respawn()
        phase = .running
        app.audio.play(.matchStart)
    }

    func pause() {
        guard phase == .running else { return }
        session.pause(now: GameClock.now)
        weapon.setEnabled(false)
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        session.resume(now: GameClock.now)
        weapon.setEnabled(true)
        phase = .running
    }

    func stop() { scene.stop() }

    /// Settings can change while playing, and heat can lower the quality.
    func applySettings() {
        weapon.settings = app.settings
        // The drill has no players; people are only looked for to draw their skeletons.
        scene.setDetectsPeople(app.settings.showsSkeleton)
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
    }

    private func update(_ frame: GameScene.Frame) {
        weapon.update(frame)
        if feedback != nil, frame.now > feedbackUntil { feedback = nil }
        if isFiring, frame.now > firingUntil { isFiring = false }
        guard phase == .running else { return }

        for target in session.update(playerPosition: frame.cameraPosition, playerYaw: frame.cameraYaw, now: frame.now) {
            scene.addTarget(target)
        }
        scene.updateTargets(session.targets, now: frame.now, dt: frame.dt)
        radar.update(session.targets.map { Radar.Contact(RadarBlip(id: "t\($0.id)", kind: .target, position: $0.position(at: frame.now))) }, view: frame.viewpoint, map: scene.scan?.layout.map, now: frame.now)
        let left = Int(session.remaining(now: frame.now).rounded(.up))
        if left != secondsLeft { secondsLeft = left }
        if session.isFinished(now: frame.now) {
            phase = .finished
            radar.isExpanded = false
            stats = session.stats
            scene.removeAllTargets()
            app.audio.play(.victory)
        }
    }

    private func resolveShot(_ shot: FiredShot) {
        let definition = shot.weapon, now = shot.at
        firingUntil = now + 0.1
        if !isFiring { isFiring = true }
        guard phase == .running, let ray = scene.aimRay else {
            scene.launchTracer(to: nil, shot: shot)
            return
        }
        switch session.fire(ray: ray, weapon: definition, now: now) {
        case .miss:
            scene.launchTracer(to: nil, shot: shot)
        case .hit(_, let point, _):
            scene.launchTracer(to: point, shot: shot)
            show(.confirmed(damage: definition.damage), now)
            app.audio.play(.hitConfirm)
            app.haptics.play(.hitConfirmed)
        case .destroyed(let id, let point):
            scene.launchTracer(to: point, shot: shot)
            scene.removeTarget(id, burstAt: point)
            show(.confirmed(damage: definition.damage), now)
            app.audio.play(.targetPop)
            app.haptics.play(.hitConfirmed)
        }
        stats = session.stats
    }

    private func noteReload(_ event: WeaponEvent, _ now: TimeInterval) {
        switch event {
        case .dryFire, .reloadStarted: session.noteEmptyOrReloading(now: now)
        case .reloadCompleted:
            session.noteReady(now: now)
            stats = session.stats
        case .reloadCancelled: session.noteReloadCancelled()
        default: break
        }
    }

    private func show(_ new: ShotFeedback, _ now: TimeInterval) {
        feedback = new
        feedbackCount += 1
        feedbackUntil = now + new.duration
    }
}
