import CoreGraphics
import Foundation
import Observation
import StrikeCore

/// What the screen of an operation shows. Published only when something in it changes.
struct OperationDisplay: Equatable {
    struct Boss: Equatable {
        var name: String
        var fraction: Double
    }

    struct Mate: Equatable, Identifiable {
        var id: PlayerID
        var name: String
        var condition: Operative.Condition
        var fraction: Double
        var revival: Double
        var isLost: Bool
        var distance: Int
    }

    struct Mission: Equatable {
        var title: String
        var detail: String
        var stage: Int
        var stageCount: Int
        var done: Int
        var total: Int
        var secondsLeft: Int?
        var isAlarmed: Bool
        var isSilent: Bool
        /// Someone has heard or seen something, but not enough for the alarm.
        var isNoticed: Bool
        /// An uplink that is running, or a team waiting for the way out.
        var progress: Double?
    }

    var condition = Operative.Condition.up
    var health = 100
    var maximumHealth = 100
    /// Plates and energy shield together.
    var shield = 0
    var hasShield = false
    var charge = 0.0
    var skillLeft: Double?
    var stimulant: Double?
    var secondsDown = 0
    var revival = 0.0
    var secondWinds = 0
    var wave = 0
    var remaining = 0
    var breather: Int?
    var score = 0
    var coins = 0
    var boss: Boss?
    var mission: Mission?
    var mates: [Mate] = []
    var threats: [RaidDisplay.Threat] = []
    var marks: [CGPoint] = []
    var interaction: Interaction?
    var offer: [Boon] = []
    var isDark = false
    var isPoisoned = false
}

/// What the scan has found so far.
struct ScanDisplay: Equatable {
    var area = 0.0
    var rooms = 0
    var doors = 0
    var windows = 0
    var cover = 0
    var usesMesh = false
    var isOpenField = false
    /// Large enough to begin.
    var isEnough = false
    /// 0...1
    var progress: Double { min(1, area / 14) }
}

struct OperationOutcome: Equatable {
    var result: OperationResult
    var defeat: OperationState.Defeat?
    var isBest: Bool
    var before: CareerLevel
    var after: CareerLevel
}

/// Runs an operation in the scanned room, alone or as a team.
///
/// The rules run on one phone: this one alone, or the host's. The others send what their player does and draw
/// what the host sends back. All rules use the host's coordinates; `frame` leads from there to this phone's own.
@MainActor
@Observable
final class OperationController {
    enum Phase: Equatable { case loading, scanning, running, paused, finished(OperationOutcome) }

    private(set) var phase = Phase.loading
    private(set) var display = OperationDisplay()
    private(set) var scanned = ScanDisplay()
    private(set) var savedSpaces: [SpaceStore.Entry] = []
    /// Short word about saving or finding a room.
    private(set) var scanNote: String?
    private(set) var isSaving = false
    private(set) var feedback: ShotFeedback?
    private(set) var feedbackCount = 0
    private(set) var isFiring = false
    private(set) var damageFlash = 0.0
    private(set) var hurtFrom: [DamageDirections.Hint] = []
    private(set) var announcement: (title: String, detail: String?)?
    private(set) var hint: (name: String, text: String)?
    private(set) var boons: [(boon: Boon, level: Int)] = []
    private(set) var gadgets = 2
    private(set) var fragWarnings: [Bearing] = []
    /// The phone has lost its place; everything waits, or passes this player by.
    private(set) var isLost = false
    /// Other phones that cannot be located.
    private(set) var unlinked: [String] = []
    /// A guest who does not know yet where the host's coordinates lie.
    private(set) var isAligned = true
    let config: OperationConfig
    let skill: SkillID
    let gadget: GadgetID
    let scene: GameScene
    let weapon: WeaponController
    let radar: RadarUnit
    let room: RoomSession?
    var isHost: Bool { room?.isHost ?? true }

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private let stage: OperationStage
    @ObservationIgnored private let throwables: GadgetStage
    @ObservationIgnored private let linker: PhoneLinker?
    @ObservationIgnored private let me: PlayerID
    /// On the deciding phone.
    @ObservationIgnored private var session: OperationSession?
    /// On all others.
    @ObservationIgnored private var mirror: OperationMirror
    @ObservationIgnored private var layout = SpaceLayout.empty
    @ObservationIgnored private var marks: [SpaceFeature] = []
    @ObservationIgnored private var layoutRevision = 0
    @ObservationIgnored private var sentLayout: (revision: Int, at: TimeInterval) = (-1, 0)
    @ObservationIgnored private var isOpenField = false
    @ObservationIgnored private var frame: SpaceFrame?
    @ObservationIgnored private var lastFrameAt: TimeInterval = 0
    /// This player in the coordinates of the rules.
    @ObservationIgnored private var view = Viewpoint()
    @ObservationIgnored private var pendingEvents: [OperationEvent] = []
    @ObservationIgnored private var lastSentAt: TimeInterval = 0
    @ObservationIgnored private var lastLinkAt: TimeInterval = 0
    @ObservationIgnored private var isHolding = false
    @ObservationIgnored private var isAimingThrow = false
    @ObservationIgnored private var throwID: UInt32 = 0
    @ObservationIgnored private var firingUntil: TimeInterval = 0
    @ObservationIgnored private var feedbackUntil: TimeInterval = 0
    @ObservationIgnored private var announcementUntil: TimeInterval = 0
    @ObservationIgnored private var hintUntil: TimeInterval = 0
    @ObservationIgnored private var known: Set<FoeKind> = []
    @ObservationIgnored private var hits: [(from: Vec3, at: TimeInterval)] = []
    @ObservationIgnored private var poisonedUntil: TimeInterval = 0
    @ObservationIgnored private var finishAt: TimeInterval?
    @ObservationIgnored private var results: [OperationUpdate.Score]?
    @ObservationIgnored private var lastLowHealthAt: TimeInterval = 0
    @ObservationIgnored private var lostSince: TimeInterval?
    @ObservationIgnored private var nextAmbience: TimeInterval = 0
    @ObservationIgnored private var wasCharged = false
    @ObservationIgnored private var lastCondition = Operative.Condition.up
    @ObservationIgnored private var restoreDeadline: TimeInterval?
    private static let hurtDuration: TimeInterval = 1.2

    init(app: AppModel, config: OperationConfig, room: RoomSession? = nil) {
        self.app = app
        self.config = config
        self.room = room
        let loadout = room?.localEntry?.loadout ?? app.profile.loadout
        skill = loadout.skill
        gadget = loadout.gadget
        me = room?.playerID ?? PlayerID(1)
        if let room {
            scene = app.scene(for: room)
            linker = PhoneLinker(scene: scene, room: room)
        } else {
            scene = GameScene(simulatedPlayers: false, detail: .mesh)
            linker = nil
        }
        scene.finish = { [weak app] in app?.progress.finish(of: $0) ?? .standard }
        weapon = WeaponController(loadout: loadout, scene: scene, audio: app.audio, haptics: app.haptics, settings: app.settings)
        stage = OperationStage(scene: scene)
        throwables = GadgetStage(scene: scene)
        radar = RadarUnit(style: config.mode.isSurvival ? .motion : .tactical)
        mirror = OperationMirror(config: config)
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
        weapon.onShot = { [weak self] in self?.resolve($0) }
        weapon.setEnabled(false)
        throwables.onBounce = { [weak self] in self?.app.audio.play(.bounce, at: $0) }
        radar.onMark = { [weak self] in self?.mark(at: $0) }
        radar.onPulse = { [weak self] in self?.pulse() }
        radar.onAlarm = { [weak self] closeness in self?.app.audio.play(.trackerBeep, gain: 0.25 + 0.6 * closeness) }
        if room == nil {
            scene.setDetectsPeople(false)
            scene.onFrame = { [weak self] in self?.update($0) }
        } else {
            // Teammates are real people: they hide what stands behind them.
            scene.setDetail(.mesh, showsPeopleInFront: true)
            scene.beginMatch { [weak self] in self?.update($0) }
            scene.setDetectsPeople(false)
        }
    }

    // MARK: Loading and leaving

    func load() async {
        if room == nil { scene.start() }
        scene.onScan = { [weak self] in self?.receive($0) }
        if let scan = scene.scan { receive(scan) }
        if let room {
            if room.isHost {
                scene.shareOrigin()
                room.onOperatorInput = { [weak self] in self?.receive($1, from: $0) }
            } else {
                isAligned = false
                room.onOperation = { [weak self] in self?.receive($0) }
                room.onLayout = { [weak self] in self?.receive($0, marks: $1) }
            }
        } else {
            savedSpaces = SpaceStore.entries()
        }
        await scene.preload(weapon.loadout.weapons)
        await OperationStage.load(config.mode, showsTeam: room?.isSimulation == true)
        // Hands stay free while scanning.
        weapon.eliminate()
        if phase == .loading { phase = .scanning }
    }

    func stop() {
        stage.remove()
        throwables.remove()
        weapon.setEnabled(false)
        scene.onScan = nil
        if let room {
            room.onOperatorInput = nil
            room.onOperation = nil
            room.onLayout = nil
            scene.endMatch()
            scene.setDetail(.surfaces)
        } else {
            scene.stop()
        }
        OperationStage.unload()
    }

    func applySettings() {
        weapon.settings = app.settings
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
    }

    // MARK: Scanning

    private func receive(_ scan: SpaceScan) {
        scene.occlude(scan.layout.map)
        // Guests follow the host's plan, so walls are in the same place for everyone.
        guard isHost, !isOpenField else { return }
        use(scan.layout, marks: scan.marks)
    }

    private func use(_ new: SpaceLayout, marks new2: [SpaceFeature]) {
        layout = new
        marks = new2
        layoutRevision += 1
        session?.setLayout(new)
        var d = ScanDisplay()
        d.area = (new.map.freeArea * 2).rounded() / 2
        d.rooms = new.rooms.count
        d.doors = new.entries.filter { $0.kind == .door }.count
        d.windows = new.entries.filter { $0.kind == .window }.count
        d.cover = new.cover.count
        d.usesMesh = scene.usesMesh
        d.isOpenField = isOpenField
        d.isEnough = new.map.freeArea >= MissionPlan.minimumArea
        if d != scanned { scanned = d }
        if phase == .scanning || phase == .loading { stage.showPlan(new) }
    }

    func markEntry(_ kind: SpaceFeature.Kind) {
        guard scene.markEntry(kind) != nil else { return note("POINT AT IT FIRST") }
        app.audio.play(.menuConfirm)
        app.haptics.play(.roundLoaded)
        note(kind == .window ? "WINDOW MARKED" : "DOOR MARKED")
    }

    func adjustFloor(by metres: Double) {
        scene.adjustFloor(by: metres)
        app.audio.play(.menuTap)
        note("FLOOR \(metres > 0 ? "RAISED" : "LOWERED") BY 5 CM")
    }

    func scanAgain() {
        isOpenField = false
        layout = .empty
        scanned = ScanDisplay()
        stage.showPlan(nil)
        scene.scanAgain()
    }

    /// For places where nothing can be recognised: an empty field around the player.
    func useOpenField() {
        isOpenField = true
        let floor = scene.floorHeight ?? view.position.y - 1.4
        use(SpaceLayout(map: .openField(around: view.position, floor: floor, radius: 4)), marks: [])
    }

    func saveSpace() {
        guard !isSaving, !isOpenField else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            guard let world = await scene.worldMap() else { return note("NOT ENOUGH SEEN YET. SCAN A LITTLE MORE.") }
            let saved = await SpaceStore.save(SavedSpace(map: layout.map, marks: marks, worldMap: world))
            savedSpaces = SpaceStore.entries()
            note(saved ? "ROOM SAVED ON THIS PHONE" : "COULD NOT SAVE")
        }
    }

    func restore(_ entry: SpaceStore.Entry) {
        Task {
            guard let space = await SpaceStore.load(entry.id), scene.restore(space) else { return note("THIS ROOM CANNOT BE OPENED") }
            isOpenField = false
            restoreDeadline = GameClock.now + 25
            note("STAND WHERE YOU SCANNED AND LOOK AROUND", for: 6)
        }
    }

    func deleteSpace(_ entry: SpaceStore.Entry) {
        SpaceStore.delete(entry.id)
        savedSpaces = SpaceStore.entries()
    }

    private func note(_ text: String, for duration: Double = 2.5) {
        scanNote = text
        Task {
            try? await Task.sleep(for: .seconds(duration))
            if scanNote == text { scanNote = nil }
        }
    }

    private func updateRestore(now: TimeInterval) {
        guard let deadline = restoreDeadline else { return }
        if scene.status.warning?.isLost != true, scene.scan != nil {
            restoreDeadline = nil
            note("ROOM RECOGNISED")
            app.audio.play(.objective)
            app.haptics.play(.skill)
        } else if now > deadline {
            restoreDeadline = nil
            note("ROOM NOT RECOGNISED. SCANNING IT AGAIN.", for: 4)
            scanAgain()
        }
    }

    // MARK: Flow

    func begin() {
        guard isHost, scanned.isEnough || phase != .scanning else { return }
        let team = (room?.snapshot?.players ?? []).filter { !$0.hasForfeited }.map { player in
            OperationSession.Member(id: player.id, name: player.nickname, skill: room?.lobby?.roster.first { $0.id == player.id }?.loadout.skill ?? player.loadout.skill)
        }
        var new = OperationSession(config: config, team: room == nil ? [.init(id: me, name: app.profile.nickname, skill: skill)] : team, layout: layout,
                                   seed: UInt64.random(in: 0...UInt64.max), firstWave: Self.firstWave)
        new.crowdLimit = app.performance.profile(for: app.settings.quality).particleBudget >= 14 ? 11 : 7
        new.cannotFall = RuntimeEnvironment.isUITest
        for o in session?.state.operatives ?? [] { new.move(o.id, to: o.position, yaw: o.yaw, pitch: o.pitch) }
        new.move(me, to: view.position, yaw: view.yaw, pitch: view.pitch)
        let events = new.start()
        session = new
        enterField()
        handle(events)
        pendingEvents += events
    }

    private func enterField() {
        stage.clear()
        throwables.clear()
        radar.reset()
        finishAt = nil
        results = nil
        hits = []
        boons = []
        known = []
        gadgets = 2
        damageFlash = 0
        poisonedUntil = 0
        wasCharged = false
        lastCondition = .up
        nextAmbience = GameClock.now + 3
        weapon.respawn()
        weapon.setEnabled(true)
        phase = .running
        app.audio.play(.matchStart)
    }

    func pause() {
        // Together, the match itself is paused by the host.
        guard room == nil, phase == .running, finishAt == nil else { return }
        weapon.setEnabled(false)
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        weapon.setEnabled(display.condition == .up)
        phase = .running
    }

    /// Gives up and keeps what was earned so far.
    func surrender() {
        guard let session else { return }
        finish(session.result(for: me), defeat: .ended)
    }

    /// UI tests cannot aim, so they step from wave to wave.
    func skip() { if RuntimeEnvironment.isUITest { session?.skip() } }

    private static var firstWave: Int {
        RuntimeEnvironment.isUITest && ProcessInfo.processInfo.arguments.contains("-bossWave") ? 5 : 1
    }

    private func finish(_ result: OperationResult, defeat: OperationState.Defeat?) {
        if case .finished = phase { return }
        weapon.setEnabled(false)
        radar.isExpanded = false
        stage.clear()
        throwables.clear()
        let before = app.level
        // Playing with bots is for trying things out.
        let isBest = room?.isSimulation == true ? false : app.recordOperation(result)
        phase = .finished(OperationOutcome(result: result, defeat: result.isCleared ? nil : defeat, isBest: isBest, before: before, after: app.level))
        app.audio.play(result.isCleared ? .victory : .defeat)
        if result.isCleared { app.haptics.play(.victory) }
    }

    // MARK: Actions

    private func act(_ input: OperatorInput) -> ShotEnd {
        guard isHost else {
            room?.operate(input)
            return .nothing
        }
        guard let done = session?.receive(input, from: me, loadout: weapon.loadout) else { return .nothing }
        pendingEvents += done.events
        handle(done.events)
        return done.end
    }

    func useSkill() { if phase == .running { _ = act(.useSkill) } }
    func hold(_ isDown: Bool) { isHolding = isDown }
    func mark(at point: Vec3) { if phase == .running { _ = act(.mark(Vec3(point.x, layout.map.floor, point.z))) } }

    /// Marks what the reticle points at.
    func markTarget() {
        guard phase == .running, let ray = aimRay else { return }
        let map = layout.map
        let foe = state.trace(ray, weapon: weapon.display.weapon, map: map)
        _ = act(.mark(foe ?? ray.origin + ray.direction * 4))
        app.audio.play(.menuConfirm)
    }

    func choose(_ boon: Boon) {
        guard display.offer.contains(boon) else { return }
        app.audio.play(.boon)
        app.haptics.play(.skill)
        display.offer = []
        _ = act(.choose(boon))
    }

    // MARK: Coordinates

    private var state: OperationState { session?.state ?? mirror.state }
    /// From the rules into this phone's coordinates.
    private func here(_ p: Vec3) -> Vec3 { frame?.map(p) ?? p }

    /// The reticle in the coordinates of the rules.
    private var aimRay: Ray? {
        guard let ray = scene.aimRay else { return nil }
        guard let back = frame?.inverse else { return ray }
        return Ray(origin: back.map(ray.origin), direction: back.turn(ray.direction))
    }

    private func updateFrame(_ mine: Viewpoint, now: TimeInterval) {
        guard let room, !room.isHost else {
            if frame == nil { frame = .identity }
            view = mine
            return
        }
        if now - lastFrameAt > 0.2 {
            lastFrameAt = now
            let host = room.lobby?.roster.first(where: \.isHost)
            let hostView = host.flatMap { mirror.state.operative($0.id) }.map { Viewpoint(position: $0.position, yaw: $0.yaw, pitch: $0.pitch) }
            if let new = scene.frame(ofHost: host?.space, hostView: hostView) {
                // Small corrections glide, large ones mean that something was wrong before.
                frame = frame.map { old in (old.offset - new.offset).length < 0.5 ? old.blended(towards: new, amount: 0.35) : new } ?? new
                if !isAligned { isAligned = true }
            }
        }
        view = mine.mapped(by: (frame ?? .identity).inverse)
    }

    // MARK: Between phones

    /// On the host: what someone else does.
    private func receive(_ input: OperatorInput, from player: PlayerID) {
        guard player != me, let loadout = room?.lobby?.roster.first(where: { $0.id == player })?.loadout else { return }
        guard let done = session?.receive(input, from: player, loadout: loadout) else { return }
        pendingEvents += done.events
        handle(done.events)
        // The others see and hear shots of their teammates.
        if case .fire(let origin, let direction, let weapon, _, _) = input {
            let end = done.end.point ?? origin + direction * 8
            scene.effects.launch(from: SIMD3(here(origin) + Vec3(0, -0.12, 0)), to: SIMD3(here(end)), strikes: true)
            app.audio.play(.shot(weapon), at: here(origin), gain: 0.7)
        }
    }

    /// On all others: what the rules say.
    private func receive(_ update: OperationUpdate) {
        let old = mirror.state
        // Before the first message, and again when the host starts another run.
        let isNew = phase != .running && !update.state.isOver && update.state.phase != .ready || update.state.time < old.time - 1
        mirror.receive(update.state)
        guard phase != .loading else { return }
        if isNew { enterField() }
        handle(update.events)
        if let results = update.results { self.results = results }
    }

    private func receive(_ map: SpaceMap, marks: [SpaceFeature]) { use(SpaceLayout(map: map, marks: marks), marks: marks) }

    private func exchange(now: TimeInterval) {
        guard let room else { return }
        if now - lastLinkAt > 0.1 {
            lastLinkAt = now
            let missing = linker?.update(now: now) ?? []
            if missing != unlinked { unlinked = missing }
        }
        if room.isHost {
            if layoutRevision != sentLayout.revision, now - sentLayout.at > 5, !layout.map.isEmpty {
                sentLayout = (layoutRevision, now)
                room.broadcast(layout.map, marks: marks, revision: layoutRevision)
            }
            guard let session, now - lastSentAt > (session.state.isOver ? 0.5 : 1.0 / 13) else { return }
            lastSentAt = now
            var update = session.update
            update.events = pendingEvents
            pendingEvents = []
            room.broadcast(update)
        } else if now - lastSentAt > 1.0 / 13 {
            lastSentAt = now
            room.operate(.pose(view.position, yaw: view.yaw, pitch: view.pitch, isLost: isLost || !isAligned, isHolding: isHolding))
        }
    }

    /// Together, the clock stands still while the match is paused.
    private var isMatchRunning: Bool { room?.snapshot?.phase.isActive ?? true }

    // MARK: Frame

    private func update(_ frame: GameScene.Frame) {
        let now = frame.now
        updateFrame(frame.viewpoint, now: now)
        app.audio.listen(from: frame.viewpoint)
        weapon.update(frame)
        fade(frame)
        watchTracking(now: now)
        updateRestore(now: now)
        exchange(now: now)
        switch phase {
        case .loading, .paused, .finished: break
        case .scanning: radar.update([], view: view, map: layout.map, now: now)
        case .running: play(frame)
        }
    }

    private func fade(_ frame: GameScene.Frame) {
        if feedback != nil, frame.now > feedbackUntil { feedback = nil }
        if isFiring, frame.now > firingUntil { isFiring = false }
        if announcement != nil, frame.now > announcementUntil { announcement = nil }
        if hint != nil, frame.now > hintUntil { hint = nil }
        if damageFlash > 0 { damageFlash = max(0, damageFlash - frame.dt * 1.6) }
    }

    private func watchTracking(now: TimeInterval) {
        let isGone = scene.status.warning?.isLost == true
        if !isGone { lostSince = nil } else if lostSince == nil { lostSince = now }
        // A blink of bad tracking is not worth stopping for.
        let new = lostSince.map { now - $0 > 0.5 } ?? false
        if new != isLost { isLost = new }
    }

    private func play(_ f: GameScene.Frame) {
        let isHeld = room == nil && isLost
        if isHost {
            session?.move(me, to: view.position, yaw: view.yaw, pitch: view.pitch, isLost: isLost)
            session?.hold(me, isHolding)
            for o in session?.state.operatives ?? [] where room?.snapshot?.player(o.id)?.hasForfeited == true { session?.leave(o.id) }
            if !isHeld, isMatchRunning, let events = session?.update(dt: f.dt) {
                pendingEvents += events
                handle(events)
            }
            if room == nil { pendingEvents = [] }
        } else {
            mirror.advance(f.dt, isRunning: isMatchRunning)
        }
        let state = state
        if let frame { stage.place(frame) }
        stage.update(state, me: me, layout: layout, realPlayers: room?.isSimulation != true, dt: isHeld || !isMatchRunning ? 0 : f.dt)
        updateThrowables(f)
        #if targetEnvironment(simulator)
        if RuntimeEnvironment.isShowingMotion { showMotion() }
        #endif
        updateSelf(state, now: f.now)
        updateDisplay(state, now: f.now)
        let mates = state.operatives.filter { $0.id != me && $0.condition != .out }.map { Viewpoint(position: $0.position, yaw: $0.yaw, pitch: $0.pitch) }
        radar.update(Radar.contacts(state, for: me, layout: layout), view: view, eyes: mates, map: layout.map, now: f.now)
        ambience(state, now: f.now)
        guard state.isOver else { return }
        // The last moment deserves to be seen.
        if finishAt == nil { finishAt = f.now + (state.phase == .won ? 2.8 : 1.6) }
        guard let finishAt, f.now >= finishAt, let result = session?.result(for: me) ?? results?.first(where: { $0.player == me })?.result else { return }
        var defeat: OperationState.Defeat?
        if case .lost(let reason) = state.phase { defeat = reason }
        finish(result, defeat: defeat)
    }

    #if targetEnvironment(simulator)
    /// Looks at the nearest foe and shoots, so screenshots can show how things move.
    private func showMotion() {
        guard let foe = state.foes.filter(\.isPresent).min(by: { ($0.position - view.position).length < ($1.position - view.position).length }) else { return weapon.releaseTrigger() }
        scene.turn(to: foe.chest)
        if (foe.position - view.position).length > 3 { weapon.releaseTrigger() } else if !isFiring { weapon.pressTrigger() }
    }
    #endif

    /// The weapon follows what the rules say about this player.
    private func updateSelf(_ state: OperationState, now: TimeInterval) {
        guard let o = state.operative(me), o.condition != lastCondition else { return }
        let old = lastCondition
        lastCondition = o.condition
        switch o.condition {
        case .up:
            weapon.respawn()
            weapon.setEnabled(phase == .running)
            if old == .out { announce("BACK IN THE FIGHT") }
        case .down, .out:
            weapon.releaseTrigger()
            weapon.setEnabled(false)
            isAimingThrow = false
            throwables.showArc(nil)
            if o.condition == .out { weapon.eliminate() }
        }
    }

    private func updateDisplay(_ s: OperationState, now: TimeInterval) {
        guard let o = s.operative(me) else { return }
        var d = OperationDisplay()
        d.condition = o.condition
        d.health = max(0, Int(o.health.rounded(.up)))
        d.maximumHealth = Int(o.maximumHealth)
        d.shield = Int((o.shield + o.armor).rounded(.up))
        d.hasShield = o.shield > 0
        d.charge = (o.skillCharge * 50).rounded(.down) / 50
        if s.time < o.skillUntil { d.skillLeft = ((o.skillUntil - s.time) / o.skill.raidDuration * 50).rounded() / 50 }
        if s.time < o.stimulatedUntil { d.stimulant = ((o.stimulatedUntil - s.time) / 10 * 50).rounded() / 50 }
        d.secondsDown = max(0, Int((o.downUntil - s.time).rounded(.up)))
        d.revival = (o.revival * 50).rounded() / 50
        d.secondWinds = o.secondWinds
        d.wave = s.wave
        d.remaining = s.remaining
        if case .breather(let until) = s.phase { d.breather = max(0, Int((until - s.time).rounded(.up))) }
        d.score = s.operatives.reduce(0) { $0 + $1.score }
        d.coins = o.coins
        d.boss = s.boss.map { .init(name: $0.kind.traits.name, fraction: ($0.fraction * 200).rounded(.up) / 200) }
        if let m = s.mission {
            let goals = m.objectives.filter { $0.kind != .extraction }
            let busy = m.objectives.first { !$0.isDone && $0.progress > 0 && ($0.kind == .uplink || $0.kind == .extraction) }
            d.mission = .init(title: m.title, detail: m.detail, stage: m.stage + 1, stageCount: m.stageCount, done: goals.filter(\.isDone).count, total: goals.count,
                              secondsLeft: m.deadline.map { max(0, Int(($0 - s.time).rounded(.up))) }, isAlarmed: m.isAlarmed, isSilent: m.isSilent, isNoticed: s.foes.contains { $0.isPresent && $0.kind.isSoldier && $0.awareness != .calm },
                              progress: busy.map { ($0.progress * 100).rounded() / 100 })
        }
        d.mates = s.operatives.filter { $0.id != me }.map {
            .init(id: $0.id, name: $0.name, condition: $0.condition, fraction: ($0.health / $0.maximumHealth * 20).rounded(.up) / 20, revival: ($0.revival * 20).rounded() / 20,
                  isLost: $0.isLost, distance: Int(($0.position - o.position).flat.length.rounded()))
        }
        // Only what could hurt soon, or the edge of the screen fills up.
        d.threats = s.foes.filter { foe in
            guard foe.isPresent, foe.kind.isInfected || s.time < foe.spottedUntil || foe.awareness == .fighting else { return false }
            return foe.activity == .windingUp || (foe.position - view.position).flat.length < (foe.kind.isInfected ? 4 : 12)
        }
        .map { RaidDisplay.Threat(id: $0.id, bearing: view.bearing(to: $0.chest).rounded, isWindingUp: $0.activity == .windingUp || $0.activity == .charging) }
        .filter { !$0.bearing.isInView }.sorted { $0.bearing.distance < $1.bearing.distance }.prefix(6).sorted { $0.id < $1.id }
        if o.skill == .radar, s.time < o.skillUntil { d.marks = s.foes.filter(\.isPresent).compactMap { scene.screenPoint(of: here($0.chest)) } }
        d.interaction = o.interaction.map {
            var shown = $0
            shown.progress = ($0.progress * 40).rounded() / 40
            return shown
        }
        d.offer = o.offer
        d.isDark = s.isIncident(.blackout)
        d.isPoisoned = now < poisonedUntil
        if d != display { display = d }
        let level = Boon.allCases.compactMap { b in o.level(b) > 0 ? (boon: b, level: o.level(b)) : nil }
        if level.map(\.level) != boons.map(\.level) || level.map(\.boon) != boons.map(\.boon) { boons = level }

        hits.removeAll { now - $0.at > Self.hurtDuration }
        let directions = hits.enumerated().map { index, hit in
            DamageDirections.Hint(id: PlayerID(UInt8(index % 250)), bearing: view.bearing(to: hit.from).rounded, strength: 1 - (now - hit.at) / Self.hurtDuration)
        }
        if directions != hurtFrom { hurtFrom = directions }

        let isCharged = o.skillCharge >= 1
        if isCharged, !wasCharged { app.audio.play(.skillReady) }
        wasCharged = isCharged
        if o.condition != .out, o.health < o.maximumHealth * 0.3, now - lastLowHealthAt > 1.4 {
            lastLowHealthAt = now
            app.audio.play(.lowHealth, gain: o.condition == .down ? 0.9 : 0.6)
            app.haptics.play(.lowHealth)
        }
    }

    // MARK: Shooting

    private func resolve(_ shot: FiredShot) {
        firingUntil = shot.at + 0.1
        if !isFiring { isFiring = true }
        guard phase == .running, isMatchRunning, !isLost, isAligned, let ray = aimRay else {
            scene.launchTracer(to: nil, shot: shot)
            return
        }
        let end: Vec3?
        if isHost {
            guard let done = session?.receive(.fire(origin: ray.origin, direction: ray.direction, shot.weapon.id, spread: shot.spread, isSteady: shot.isSteady), from: me, loadout: weapon.loadout) else { return }
            end = done.end.point
            pendingEvents += done.events
            handle(done.events)
        } else {
            // Drawn at once; whether it hit is for the host to say.
            end = mirror.state.trace(ray, weapon: shot.weapon, map: layout.map)
            room?.operate(.fire(origin: ray.origin, direction: ray.direction, shot.weapon.id, spread: shot.spread, isSteady: shot.isSteady))
        }
        scene.launchTracer(to: end.map(here), shot: shot)
    }

    private func show(_ new: ShotFeedback) {
        feedback = new
        feedbackCount += 1
        feedbackUntil = GameClock.now + new.duration
    }

    /// One mark for everything a shot did.
    private func showHits(_ events: [OperationEvent]) {
        var damage = 0, isWeak = false, isKill = false, isArmored = false, isHostage = false
        for event in events {
            switch event {
            case .hit(_, _, let amount, let zone, let by, let armored) where by == me:
                damage += amount
                isWeak = isWeak || zone == .head || zone == .weakPoint
                isArmored = isArmored || armored
            case .died(_, _, _, let by, _) where by == me: isKill = true
            case .hostageHurt: isHostage = true
            default: break
            }
        }
        if isHostage { announce("CHECK YOUR FIRE", detail: "The hostage was hit.") }
        if isKill { show(.eliminated) } else if damage > 0 { show(isWeak ? .weakPoint(damage: damage) : .confirmed(damage: damage)) } else { return }
        app.audio.play(isArmored && !isKill ? .shieldHit : isWeak ? .weakHit : .hitConfirm)
        app.haptics.play(isWeak ? .weakPoint : .hitConfirmed)
    }

    // MARK: Throwing

    var canThrow: Bool { phase == .running && gadgets > 0 && display.condition == .up && !isLost && isAligned }

    func beginThrow() {
        guard canThrow else { return app.audio.play(.dryFire) }
        weapon.releaseTrigger()
        isAimingThrow = true
    }

    func endThrow() {
        guard isAimingThrow else { return }
        isAimingThrow = false
        throwables.showArc(nil)
        guard canThrow, let start = throwStart else { return }
        gadgets -= 1
        app.haptics.play(.bolt)
        weapon.knock(0.7)
        _ = act(.throwGadget(origin: start.origin, velocity: start.velocity))
    }

    private var throwStart: (origin: Vec3, velocity: Vec3)? {
        guard let ray = aimRay else { return nil }
        return (ray.origin + ray.direction * 0.35 - Vec3(0, 0.08, 0), GadgetFlight.velocity(along: ray.direction))
    }

    private func flight(_ gadget: GadgetID, from origin: Vec3, _ velocity: Vec3) -> GadgetFlight {
        GadgetFlight(origin: origin, velocity: velocity, floor: layout.map.floor, duration: gadget.fuse, map: layout.map).mapped(by: frame ?? .identity)
    }

    private func updateThrowables(_ f: GameScene.Frame) {
        if isAimingThrow {
            if canThrow, let start = throwStart {
                throwables.showArc(flight(gadget, from: start.origin, start.velocity), reach: gadget == .frag ? GadgetID.blastRadius : gadget == .smoke ? GadgetID.smokeRadius : 0.5)
            } else {
                isAimingThrow = false
                throwables.showArc(nil)
            }
        }
        // The rules decide what it does; this only shows it.
        _ = throwables.update(now: f.now, dt: f.dt)
        let warnings = throwables.fragTargets.filter { GadgetID.distance(from: $0, toBodyBelow: f.cameraPosition) < GadgetID.blastRadius + 0.8 }.map { f.viewpoint.bearing(to: $0).rounded }
        if warnings != fragWarnings { fragWarnings = warnings }
    }

    // MARK: Sound of the place

    private func pulse() {
        guard phase == .running, config.mode.isSurvival else { return }
        app.audio.play(.trackerPulse, gain: 0.16)
    }

    /// Things that are heard but never seen.
    private func ambience(_ s: OperationState, now: TimeInterval) {
        guard now > nextAmbience, !s.isOver else { return }
        nextAmbience = now + .random(in: config.mode.isSurvival ? 4...10 : 12...26)
        let turn = Double.random(in: 0...(2 * .pi)), at = here(view.position + Vec3(heading: turn) * .random(in: 4...8) + Vec3(0, .random(in: -1...0.6), 0))
        let cue: SoundCue = config.mode.isSurvival ? [.distantMoan, .distantMoan, .creak, .gust, .groan].randomElement() ?? .creak : [.creak, .gust, .radioCall].randomElement() ?? .creak
        app.audio.play(cue, at: at, gain: s.isIncident(.blackout) ? 0.75 : 0.45, isBehindWall: true)
    }

    private func sound(_ cue: SoundCue, _ at: Vec3, gain: Double = 1) {
        app.audio.play(cue, at: here(at), gain: gain, isBehindWall: !layout.map.isClear(from: view.position, to: at + Vec3(0, 0.6, 0)))
    }

    private func announce(_ title: String, detail: String? = nil, for duration: TimeInterval = 2.4) {
        announcement = (title, detail)
        announcementUntil = GameClock.now + duration
    }

    // MARK: Events

    private func handle(_ events: [OperationEvent]) {
        guard !events.isEmpty else { return }
        for event in events {
            stage.show(event)
            play(event)
        }
        showHits(events)
    }

    private func name(_ id: PlayerID?) -> String { id.flatMap { state.operative($0)?.name } ?? "?" }
    private func shake(from at: Vec3, reach: Double) {
        let distance = (at - view.position).flat.length
        guard distance < reach else { return }
        weapon.knock(1.4 * (1 - distance / reach))
        app.haptics.play(.explosion)
    }

    private func play(_ event: OperationEvent) {
        let audio = app.audio, haptics = app.haptics
        switch event {
        case .waveStarted(let wave, let boss):
            announce(boss.map { "\($0.traits.name) IS COMING" } ?? "WAVE \(wave)", detail: boss == nil ? "They are getting in." : boss?.traits.hint, for: 2.8)
            audio.play(boss == nil ? .siren : .roar, gain: 0.7)
        case .waveCleared(let wave):
            announce("WAVE \(wave) SURVIVED", detail: "Pick up supplies and choose an upgrade.", for: 3)
            audio.play(.coin)
        case .incident(let kind):
            announce(kind.name, detail: kind.advice, for: 3.4)
            audio.play(kind == .airdrop ? .objective : kind == .blackout ? .overheat : .siren, gain: 0.7)
        case .arrived(_, let kind, let at):
            if known.insert(kind).inserted {
                hint = (kind.traits.name, kind.traits.hint)
                hintUntil = GameClock.now + 5
            }
            if kind.isInfected { sound(kind.isBoss ? .roar : .groan, at) }
        case .breach(let at, _, let isWindow): sound(isWindow ? .glass : .breach, at + Vec3(0, 1, 0))
        case .growl(let kind, let at): sound(kind.isBoss ? .roar : kind == .bloater ? .gurgle : [.sprinter, .riot].contains(kind) ? .snarl : .groan, at + Vec3(0, 1.4, 0), gain: 0.8)
        case .windUp(_, let kind, let at): sound(kind.isBoss ? .roar : kind.isSoldier ? .windUp : .snarl, at + Vec3(0, 1.4, 0))
        case .scream(let at):
            sound(.shriek, at)
            haptics.play(.lowHealth)
        case .swing(let at): sound(.whoosh, at)
        case .slam(let at, let radius):
            sound(.stomp, at)
            shake(from: at, reach: radius + 3)
        case .gunshot(let from, let isHeavy): sound(isHeavy ? .enemyHeavy : .enemyShot, from)
        case .spat(let from): sound(.enemySpit, from)
        case .crippled: break
        case .died(_, let kind, let at, _, _): sound(kind.isBoss ? .bossDown : kind.isInfected ? .gurgle : .enemyDown, at + Vec3(0, 0.6, 0), gain: kind.isBoss ? 1.4 : 0.9)
        case .explosion(let at, let radius):
            sound(.explosion, at)
            shake(from: at, reach: radius + 2)
        case .arc(let from, _): sound(.jam, from, gain: 0.5)
        case .shotDestroyed(let at): sound(.targetPop, at)
        case .nearMiss(let id, let from) where id == me: audio.play(.whoosh, at: here(view.position + (from - view.position).normalized * 0.6))
        case .hurt(let id, let amount, let from) where id == me:
            damageFlash = min(1, 0.45 + Double(amount) / 30)
            weapon.knock(Bool.random() ? 0.6 + Double(amount) / 40 : -0.6 - Double(amount) / 40)
            hits.append((from, GameClock.now))
            audio.play(.damageTaken, at: here(from))
            haptics.play(.damage)
        case .shieldHeld(let id, let from) where id == me:
            hits.append((from, GameClock.now))
            audio.play(.shieldHit)
        case .poisoned(let id) where id == me:
            poisonedUntil = GameClock.now + 0.8
            audio.play(.gurgle, gain: 0.4)
            haptics.play(.roundLoaded)
        case .healed(let id, _) where id == me: audio.play(.healing, gain: 0.5)
        case .down(let id):
            if id == me {
                audio.play(.downed)
                haptics.play(.explosion)
            } else {
                announce("\(name(id)) IS DOWN", detail: "Hold REVIVE next to them.", for: 3)
                audio.play(.radioCall)
            }
        case .revived(let id, let by):
            if id == me { announce(by == nil ? "BACK ON YOUR FEET" : "\(name(by)) GOT YOU UP") } else { announce("\(name(id)) IS BACK") }
            audio.play(.healing)
        case .out(let id): announce(id == me ? "YOU ARE OUT" : "\(name(id)) IS OUT", detail: config.mode.isSurvival ? "Back with the next wave." : "Back with the next stage.", for: 3)
        case .taken(let id, let kind) where id == me:
            announce(kind.name, detail: kind.effect, for: 1.6)
            audio.play(kind == .coins ? .coin : .pickup)
            haptics.play(.reloadComplete)
            if kind == .grenade { gadgets = min(5, gadgets + 1) }
            if kind == .ammo { weapon.refill() }
        case .skillUsed(let id, let skill):
            if id == me {
                if skill == .overcharge { weapon.overcharge(for: skill.raidDuration) }
                announce(skill.name, for: 1.4)
                haptics.play(.skill)
            }
            audio.play(skill.cue, gain: id == me ? 1 : 0.4)
        case .boonsOffered: weapon.refill()
        case .thrown(let kind, let by, let origin, let velocity):
            throwID += 1
            let now = GameClock.now, start = here(origin)
            throwables.add(GadgetThrow(id: throwID, gadget: kind, at: now, origin: start, velocity: velocity, floor: layout.map.floor, thrower: start, others: []), by: by, startedAt: now,
                           flight: flight(kind, from: origin, velocity))
            audio.play(.whoosh, at: start)
        case .gadget(let kind, let at):
            sound(kind == .frag ? .explosion : kind == .smoke ? .smoke : .flash, at, gain: 1.3)
            if kind == .frag { shake(from: at, reach: 4) }
        case .spotted: break
        case .alarm:
            announce("ALARM RAISED", detail: "They know you are here. Reinforcements are coming.", for: 3)
            audio.play(.siren)
        case .stageStarted(let title, let detail):
            announce(title, detail: detail, for: 4.5)
            audio.play(.radioCall)
        case .objectiveDone(let kind, let at):
            announce(kind == .extraction ? "EXTRACTED" : "OBJECTIVE COMPLETE")
            sound(.objective, at)
            haptics.play(.skill)
        case .hostageFreed: announce("HOSTAGE FREED", detail: "They follow you. Lead them to the extraction point.", for: 3.4)
        case .marked(let by, let at, let isDanger): if by != me { sound(isDanger ? .trackerBeep : .menuConfirm, at) }
        case .won: announce("MISSION COMPLETE", for: 3)
        case .lost(let reason):
            announce(reason.text, for: 3)
            weapon.setEnabled(false)
        default: break
        }
    }
}
