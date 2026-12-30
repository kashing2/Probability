import ARKit
import AVFoundation
import Combine
import RealityKit
import StrikeCore

/// Owns the 3D view: camera or simulated room, first-person weapon, targets and effects.
@MainActor
final class GameScene {
    struct Frame {
        var now: TimeInterval
        var dt: Double
        var cameraPosition: Vec3
        /// Radians, 0 = -Z.
        var cameraYaw: Double
        /// Radians, positive up.
        var cameraPitch: Double
        var yawRate: Double
        var pitchRate: Double

        var viewpoint: Viewpoint { Viewpoint(position: cameraPosition, yaw: cameraYaw, pitch: cameraPitch) }
    }

    let view: ARView
    let status = CameraStatus()
    let tracking: any TrackingProvider
    /// True when the picture itself is synthetic.
    let isSimulatedWorld: Bool
    var onFrame: ((Frame) -> Void)?

    private let weaponAnchor: AnchorEntity
    let effects = EffectsPool()
    /// Where the player looks from, updated every frame.
    private(set) var cameraTransform = Transform()
    /// Height of the floor. A guess until the camera has seen it.
    private(set) var floorHeight: Double?
    /// Players behind smoke. Read by the overlays, which poll the scene anyway.
    var hiddenPlayers: Set<PlayerID> = []
    /// Paint of the player's own weapons.
    var finish: (WeaponID) -> WeaponFinish = { _ in .standard }
    private var loadout = Loadout()
    /// How closely the phone looks at the room.
    enum SpaceDetail { case none, surfaces, mesh }

    private var detail: SpaceDetail
    private let scanner: SpaceScanner
    /// The room as a floor plan. Nil until something has been found.
    private(set) var scan: SpaceScan?
    var onScan: ((SpaceScan) -> Void)?
    /// Hides virtual things behind furniture on phones that cannot do it by themselves.
    private let occluders = AnchorEntity(world: SIMD3<Float>.zero)
    private var occludedMap: SpaceMap?
    private var occludedAt: TimeInterval = 0
    /// Real people stand in front of virtual ones.
    var showsPeopleInFront = false
    private var lastNoteAt: TimeInterval = 0
    private var lastFloorAt: TimeInterval = 0
    private var hasSeenFloor = false
    private var lastSmokeAt: TimeInterval = 0
    private let simulatedTracking: SimulatedTracking?
    private let cameraTracking: CameraTracking?
    private var simulatedCamera = SimulatedCamera()
    private var simulatedCameraEntity: PerspectiveCamera?
    private var weapon: WeaponModel?
    private lazy var lens = ScopeLens(view: view)
    private var models: [WeaponID: WeaponModel] = [:]
    /// The weapon that should be in hand, even if its model is still loading.
    private var shownWeapon: WeaponID?
    private var targets: [Int: TargetEntity] = [:]
    private let targetsRoot = AnchorEntity(world: SIMD3<Float>.zero)
    private var subscription: (any Cancellable)?
    private var lastFrameAt: TimeInterval?
    private var lastAngles: (yaw: Double, pitch: Double)?
    private var profile = PerformanceProfile.preset(.high)
    private var isRunning = false
    private var lastRestartAt: TimeInterval = 0

    private let isShared: Bool

    /// - Parameters:
    ///   - simulatedPlayers: replaces camera detections with synthetic people. Always on in the Simulator.
    ///   - detail: how closely to look at the room. `mesh` is for games that take place in it.
    ///   - onSpaceData: receives map updates to send to the other phones, on the camera queue.
    init(simulatedPlayers: Bool, detail: SpaceDetail = .surfaces, onSpaceData: (@Sendable (Data, Bool) -> Void)? = nil) {
        self.detail = detail
        Hangar.unload()
        let relay = ScanRelay()
        scanner = SpaceScanner { scan in Task { @MainActor in relay.scene?.receive(scan) } }
        #if targetEnvironment(simulator)
        view = ARView(frame: .zero)
        isSimulatedWorld = true
        weaponAnchor = AnchorEntity(world: SIMD3<Float>.zero)
        isShared = false
        let simulated = SimulatedTracking()
        simulatedTracking = simulated
        cameraTracking = nil
        tracking = simulated
        #else
        view = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        view.renderOptions.formUnion([.disableMotionBlur, .disableDepthOfField, .disableGroundingShadows, .disablePersonOcclusion])
        isSimulatedWorld = false
        weaponAnchor = AnchorEntity(.camera)
        isShared = onSpaceData != nil && !simulatedPlayers
        if simulatedPlayers {
            let simulated = SimulatedTracking()
            simulatedTracking = simulated
            cameraTracking = nil
            tracking = simulated
        } else {
            let camera = CameraTracking(session: view.session, status: status, scanner: scanner, onSpaceData: onSpaceData)
            simulatedTracking = nil
            cameraTracking = camera
            tracking = camera
        }
        #endif
        view.scene.addAnchor(weaponAnchor)
        view.scene.addAnchor(targetsRoot)
        view.scene.addAnchor(effects.root)
        weaponAnchor.addChild(effects.muzzleLight)
        weaponAnchor.addChild(effects.muzzleFlash)
        weaponAnchor.addChild(Self.makeKeyLight())
        view.scene.addAnchor(occluders)
        relay.scene = self
        if isSimulatedWorld { buildSimulatedWorld() }
    }

    private final class ScanRelay: @unchecked Sendable {
        /// Written once during setup and only read on the main actor.
        weak var scene: GameScene?
    }

    /// Lights virtual things from the player's side, so dark enemies stand out in a dim room.
    func addHeadlight() {
        let light = DirectionalLight()
        light.light.intensity = 1100
        light.look(at: [0, -0.35, -1], from: .zero, relativeTo: nil)
        weaponAnchor.addChild(light)
    }

    // MARK: Lifecycle

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lastFrameAt = nil
        subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            self?.update(dt: event.deltaTime)
        }
        startCamera()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        subscription?.cancel()
        subscription = nil
        #if !targetEnvironment(simulator)
        view.session.pause()
        #endif
    }

    /// The camera keeps running between matches of a room, so nobody has to scan again.
    func beginMatch(_ onFrame: @escaping (Frame) -> Void) {
        // Without this, the time between matches would count as one long frame.
        lastFrameAt = nil
        lastAngles = nil
        self.onFrame = onFrame
        setDetectsPeople(true)
    }

    func endMatch() {
        onFrame = nil
        hideWeapon()
        setDetectsPeople(false)
    }

    /// Re-runs the session after an error, a permission change or a new performance profile.
    func startCamera() {
        #if !targetEnvironment(simulator)
        guard ARWorldTrackingConfiguration.isSupported else {
            status.warning = .unsupported
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .denied, .restricted:
            status.warning = .permissionDenied
            return
        default:
            break
        }
        let configuration = ARWorldTrackingConfiguration()
        configuration.environmentTexturing = .automatic
        configuration.isCollaborationEnabled = isShared
        if detail != .none { configuration.planeDetection = [.horizontal, .vertical] }
        if usesMesh { configuration.sceneReconstruction = .meshWithClassification }
        if showsPeopleInFront, profile.particleBudget >= 14, ARWorldTrackingConfiguration.supportsFrameSemantics(.personSegmentationWithDepth) {
            configuration.frameSemantics.insert(.personSegmentationWithDepth)
            view.renderOptions.remove(.disablePersonOcclusion)
        } else {
            view.renderOptions.insert(.disablePersonOcclusion)
        }
        if usesMesh { view.environment.sceneUnderstanding.options.insert(.occlusion) } else { view.environment.sceneUnderstanding.options.remove(.occlusion) }
        if let map = pendingWorldMap {
            configuration.initialWorldMap = map
            pendingWorldMap = nil
        }
        let options = runOptions
        runOptions = []
        if !showsPeopleInFront, profile.usesDepth, ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
            configuration.frameSemantics.insert(.sceneDepth)
        }
        if profile.targetFrameRate <= 30,
           let format = ARWorldTrackingConfiguration.supportedVideoFormats.first(where: { $0.framesPerSecond == 30 }) {
            configuration.videoFormat = format
        }
        status.diagnostics.hasDepth = configuration.frameSemantics.contains(.sceneDepth)
        view.session.run(configuration, options: options)
        #endif
    }

    func apply(_ profile: PerformanceProfile, settings: GameSettings) {
        var new = profile
        if settings.showsSkeleton { new.visionRate = new.skeletonRate }
        let needsRestart = isRunning && (new.targetFrameRate != self.profile.targetFrameRate || new.usesDepth != self.profile.usesDepth)
        self.profile = new
        effects.budget = new.particleBudget
        effects.reducedFlash = settings.reducedFlash
        cameraTracking?.apply(new)
        view.contentScaleFactor = UIScreen.main.scale * new.renderScale * (RuntimeEnvironment.isUITest ? 0.7 : 1)
        if needsRestart { startCamera() }
    }

    func setDetectsPeople(_ enabled: Bool) { cameraTracking?.setDetectsPeople(enabled) }

    // MARK: Shared space

    /// Identifies this phone to the others. Nil when the players are simulated.
    var space: UUID? { cameraTracking?.space }

    func receiveSpaceData(_ data: Data) { cameraTracking?.receiveSpaceData(data) }

    // MARK: Room

    /// LiDAR phones and tablets measure the room; the others find flat surfaces.
    var usesMesh: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        detail == .mesh && ARWorldTrackingConfiguration.supportsSceneReconstruction(.meshWithClassification)
        #endif
    }

    #if !targetEnvironment(simulator)
    private var pendingWorldMap: ARWorldMap?
    private var runOptions: ARSession.RunOptions = []
    #endif

    func setDetail(_ new: SpaceDetail, showsPeopleInFront: Bool = false) {
        guard new != detail || showsPeopleInFront != self.showsPeopleInFront else { return }
        detail = new
        self.showsPeopleInFront = showsPeopleInFront
        if new != .mesh {
            occluders.children.removeAll()
            occludedMap = nil
        }
        if isSimulatedWorld { buildBackdrop() }
        if isRunning { startCamera() }
    }

    private func receive(_ new: SpaceScan) {
        scan = new
        onScan?(new)
    }

    /// Feeds the floor plan with where the player walks.
    private func noteSpace(from eye: SIMD3<Float>, now: TimeInterval) {
        guard detail != .none, now - lastNoteAt > 0.2, status.warning?.isLost != true else { return }
        lastNoteAt = now
        guard !isSimulatedWorld else { return }
        scanner.note(position: Vec3(eye), floor: hasSeenFloor ? floorHeight : nil)
    }

    private var relocalizingSince: TimeInterval?

    /// Raids and training use no floor plan, so after an interruption any new start is better than a long wait.
    private func giveUpRelocalizing(now: TimeInterval) {
        guard detail == .surfaces, !isShared, status.warning == .relocalizing else {
            relocalizingSince = nil
            return
        }
        guard let since = relocalizingSince else {
            relocalizingSince = now
            return
        }
        if now - since > 6 {
            relocalizingSince = nil
            scanAgain()
        }
    }

    private var safety = SafetyMonitor()

    private func watchSteps(from eye: SIMD3<Float>, now: TimeInterval, dt: Double) {
        guard !isSimulatedWorld, status.warning?.isLost != true else {
            if status.hazard != nil { status.hazard = nil }
            safety = SafetyMonitor()
            return
        }
        _ = safety.update(position: Vec3(eye), map: scan?.layout.map, now: now, dt: dt)
        if safety.warning != status.hazard { status.hazard = safety.warning }
    }

    /// Forgets the room and starts over.
    func scanAgain() {
        scan = nil
        hasSeenFloor = false
        floorHeight = nil
        floorIsFixed = false
        scanner.reset()
        #if targetEnvironment(simulator)
        scanner.restore(.practice, marks: [])
        #else
        runOptions = [.resetTracking, .removeExistingAnchors, .resetSceneReconstruction]
        if isRunning { startCamera() }
        #endif
    }

    /// Moves the floor by hand when the phone has got it wrong.
    func adjustFloor(by metres: Double) {
        let height = (floorHeight ?? Double(cameraTransform.translation.y) - 1.4) + metres
        floorHeight = height
        hasSeenFloor = true
        floorIsFixed = true
        scanner.setFloor(height)
    }

    /// The door or window the player points at.
    func markEntry(_ kind: SpaceFeature.Kind) -> Vec3? {
        guard let ray = aimRay, let scan else { return nil }
        let level = Ray(origin: ray.origin, direction: ray.direction.flat.normalized)
        // Without a wall in the plan, a door is about as far away as people point at things.
        let reach = scan.layout.map.distance(along: level, limit: 8) ?? 2.5
        var point = level.origin + level.direction * reach
        point.y = scan.layout.map.floor
        scanner.mark(kind, at: point, facing: level.direction * -1)
        return point
    }

    /// What is needed to find this room again. Nil when the phone has not seen enough.
    func worldMap() async -> Data? {
        #if targetEnvironment(simulator)
        nil
        #else
        await withCheckedContinuation { result in
            view.session.getCurrentWorldMap { map, _ in
                result.resume(returning: map.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) })
            }
        }
        #endif
    }

    /// Looks for a room scanned earlier. `status.warning` is `relocalizing` until it is found.
    func restore(_ space: SavedSpace) -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        guard let map = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: space.worldMap) else { return false }
        scan = nil
        scanner.reset()
        scanner.restore(space.map, marks: space.marks)
        floorHeight = space.map.floor
        hasSeenFloor = true
        floorIsFixed = true
        pendingWorldMap = map
        runOptions = [.resetTracking, .removeExistingAnchors]
        startCamera()
        return true
        #endif
    }

    /// Virtual things disappear behind what stands in the room. Phones with LiDAR do this by themselves.
    func occlude(_ map: SpaceMap) {
        guard !usesMesh, !isSimulatedWorld, map != occludedMap, GameClock.now - occludedAt > 3 else { return }
        occludedMap = map
        occludedAt = GameClock.now
        occluders.children.removeAll()
        guard let mesh = Self.boxes(map.blocks()) else { return }
        occluders.addChild(ModelEntity(mesh: mesh, materials: [OcclusionMaterial()]))
    }

    /// One mesh for all of them, because hundreds of entities would be slow.
    static func boxes(_ blocks: [SpaceMap.Block]) -> MeshResource? {
        guard !blocks.isEmpty else { return nil }
        var points: [SIMD3<Float>] = [], indices: [UInt32] = []
        for block in blocks {
            // A little smaller than measured: hiding something that is in plain view is worse than the opposite.
            let low = SIMD3<Float>(block.position), half = SIMD3<Float>(Float(block.size.x) * 0.48, Float(block.size.y) * 0.97, Float(block.size.z) * 0.48)
            let first = UInt32(points.count)
            for i in 0..<8 {
                points.append(low + SIMD3<Float>(i & 1 == 0 ? -half.x : half.x, i & 2 == 0 ? 0 : half.y, i & 4 == 0 ? -half.z : half.z))
            }
            for face in [[0, 2, 3, 1], [4, 5, 7, 6], [0, 4, 6, 2], [1, 3, 7, 5], [2, 6, 7, 3], [0, 1, 5, 4]] as [[UInt32]] {
                for corner in [0, 1, 2, 0, 2, 3] { indices.append(first + face[corner]) }
            }
        }
        var descriptor = MeshDescriptor()
        descriptor.positions = MeshBuffers.Positions(points)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }

    // MARK: One space for all phones

    private static let originName = "strike.origin"

    /// The host's phone: marks where its coordinates begin. ARKit passes the mark on to the others.
    func shareOrigin() {
        #if !targetEnvironment(simulator)
        guard !hasSharedOrigin else { return }
        hasSharedOrigin = true
        view.session.add(anchor: ARAnchor(name: Self.originName, transform: matrix_identity_float4x4))
        #endif
    }
    private var hasSharedOrigin = false

    /// How the host's coordinates lie in this phone's own.
    /// - Parameter hostView: where the host says it is, in its own coordinates. Used until the mark has arrived.
    func frame(ofHost space: UUID?, hostView: Viewpoint?) -> SpaceFrame? {
        #if targetEnvironment(simulator)
        return .identity
        #else
        guard cameraTracking != nil else { return .identity }
        guard let space, let anchors = view.session.currentFrame?.anchors else { return nil }
        func place(_ m: simd_float4x4) -> (position: Vec3, yaw: Double) {
            (Vec3(SIMD3(m.columns.3.x, m.columns.3.y, m.columns.3.z)), Double(atan2(m.columns.2.x, m.columns.2.z)))
        }
        if let origin = anchors.first(where: { $0.name == Self.originName && $0.sessionIdentifier == space }) {
            let at = place(origin.transform)
            return SpaceFrame(yaw: at.yaw, offset: at.position)
        }
        guard let hostView, let phone = anchors.lazy.compactMap({ $0 as? ARParticipantAnchor }).first(where: { $0.sessionIdentifier == space }) else { return nil }
        return SpaceFrame(from: (hostView.position, hostView.yaw), to: place(phone.transform))
        #endif
    }

    // MARK: Geometry

    /// Maps between camera image, screen and tracking space for the current layout.
    var mapper: CoordinateMapper {
        updateOrientation()
        let size = view.bounds.size
        if let cameraTracking {
            return CoordinateMapper(imageSize: cameraTracking.imageSize, viewSize: size, orientation: cameraTracking.orientation)
        }
        return CoordinateMapper(imageSize: CGSize(width: 1920, height: 1440), viewSize: size, orientation: .sensorNative)
    }

    var reticlePoint: CGPoint { CGPoint(x: view.bounds.midX, y: view.bounds.midY) }

    /// World-space ray through the reticle.
    var aimRay: Ray? {
        guard let ray = view.ray(through: reticlePoint) else { return nil }
        return Ray(origin: Vec3(ray.origin), direction: Vec3(ray.direction))
    }

    private func updateOrientation() {
        guard let orientation = view.window?.windowScene?.interfaceOrientation else { return }
        cameraTracking?.setOrientation(orientation == .landscapeLeft ? .rotated180 : .sensorNative)
    }

    // MARK: Weapon

    /// Loads every model the player may use next, so switching never stalls, and drops the others:
    /// textures of all weapons together would take hundreds of megabytes.
    func preload(_ weapons: [WeaponID]) async {
        for id in weapons where models[id] == nil { models[id] = await WeaponModel.load(id) }
        models = models.filter { weapons.contains($0.key) || $0.key == shownWeapon }
        if let shownWeapon { showWeapon(shownWeapon) }
    }

    func showWeapon(_ id: WeaponID) {
        shownWeapon = id
        guard let model = models[id] else {
            Task {
                let model = await WeaponModel.load(id)
                models[id] = models[id] ?? model
                if shownWeapon == id { showWeapon(id) }
            }
            return
        }
        guard model !== weapon else { return }
        weapon?.root.removeFromParent()
        weapon = model
        model.dress(loadout[fitting: id], finish: finish(id))
        weaponAnchor.addChild(model.root)
    }

    /// The parts drawn on the player's weapons.
    func setFittings(_ loadout: Loadout) {
        self.loadout = loadout
        if let shownWeapon { weapon?.dress(loadout[fitting: shownWeapon], finish: finish(shownWeapon)) }
    }

    func hideWeapon() {
        shownWeapon = nil
        lens?.stop()
        weapon?.root.removeFromParent()
        weapon = nil
    }

    func applyWeaponPose(_ pose: ViewModelPose, of definition: WeaponDefinition, reticle: UIColor, dt: Double) {
        weapon?.apply(pose)
        if let weapon {
            if let lens = definition.lens {
                let middle = weapon.root.convert(position: [0, 0, Float(lens.offset)], to: nil)
                let edge = weapon.root.convert(position: [0, Float(lens.radius), Float(lens.offset)], to: nil)
                let points = pose.aim > ScopeLens.startsAt ? (view.project(middle), view.project(edge)) : (nil, nil)
                if let center = points.0, let rim = points.1 {
                    self.lens?.update(lens: (center, hypot(rim.x - center.x, rim.y - center.y)), zoom: definition.aimZoom, aim: pose.aim, tint: reticle)
                } else { self.lens?.stop() }
            } else { self.lens?.stop() }
            let muzzle = weapon.root.convert(position: weapon.muzzlePosition, to: weaponAnchor)
            effects.muzzleLight.position = muzzle
            effects.muzzleFlash.position = muzzle
        }
        effects.floor = floorHeight.map(Float.init)
        effects.update(dt: Float(dt), muzzleGlow: pose.muzzleGlow, camera: cameraTransform)
    }

    /// Draws a tracer from the muzzle to `end`, or `range` metres along the reticle ray.
    func launchTracer(to end: Vec3?, shot: FiredShot, range: Double = 12) {
        guard let weapon, let ray = aimRay else { return }
        let from = weapon.root.convert(position: weapon.muzzlePosition, to: nil)
        let goal = SIMD3(end ?? ray.origin + ray.direction * range)
        let heavy = Float(min(2.6, 0.7 + Double(shot.weapon.damage) / 45))
        effects.launch(from: from, to: goal, strikes: end != nil, width: heavy)
        if shot.weapon.weaponClass == .shotgun {
            // The cloud is one shot; the extra streaks only show it.
            let away = simd_length(goal - from) * 0.11
            for _ in 0..<6 { effects.launch(from: from, to: goal + SIMD3<Float>.random(in: -away...away), strikes: false, width: 0.7) }
        }
        let isSilenced = loadout[fitting: shot.weapon.id][.muzzle] == .suppressor
        effects.flashSize = isSilenced ? 0 : 0.075 + 0.0011 * Float(min(90, shot.weapon.damage))
        // Drifts forward out of the barrel. Heavy weapons smoke more.
        let isHeavy = shot.weapon.damage >= 60
        if isHeavy || effects.budget >= 14 {
            effects.puff(at: from, size: isHeavy ? 0.10 : 0.045, opacity: isHeavy ? 0.45 : 0.25, velocity: simd_normalize(goal - from) * 0.5 + [0, 0.15, 0])
        }
    }

    func ejectCasing() {
        guard let weapon else { return }
        effects.ejectCasing(at: weapon.root.convert(position: weapon.ejectionPort, to: nil),
                            right: weapon.root.convert(direction: [1, 0, 0], to: nil), up: weapon.root.convert(direction: [0, 1, 0], to: nil))
    }

    /// Call every frame while the barrel is too hot.
    func smokeFromMuzzle() {
        guard let weapon, GameClock.now - lastSmokeAt > 0.12 else { return }
        lastSmokeAt = GameClock.now
        effects.puff(at: weapon.root.convert(position: weapon.muzzlePosition, to: nil), size: 0.09)
    }

    // MARK: Raids

    func add(_ anchor: AnchorEntity) { view.scene.addAnchor(anchor) }

    /// Screen position of a point in the room, nil behind the camera.
    func screenPoint(of point: Vec3) -> CGPoint? {
        let local = cameraTransform.rotation.inverse.act(SIMD3(point) - cameraTransform.translation)
        guard local.z < -0.05 else { return nil }
        return view.project(SIMD3(point))
    }

    private func findFloor(from eye: SIMD3<Float>, now: TimeInterval) {
        if isSimulatedWorld {
            floorHeight = 0
            return
        }
        // Eye height of a phone held for aiming, until the real floor is known.
        if floorHeight == nil { floorHeight = Double(eye.y) - 1.4 }
        guard detail != .none, !floorIsFixed, now - lastFloorAt > 0.4 else { return }
        lastFloorAt = now
        let down = ARRaycastQuery(origin: eye, direction: [0, -1, 0], allowing: .existingPlaneInfinite, alignment: .horizontal)
        // Tables count as planes as well, so take the lowest one in reach.
        let heights = view.session.raycast(down).map { $0.worldTransform.columns.3.y }.filter { (0.6...2.3).contains(eye.y - $0) }
        guard let lowest = heights.min().map(Double.init) else { return }
        let old = floorHeight ?? lowest
        floorHeight = hasSeenFloor ? old + (lowest - old) * 0.3 : lowest
        hasSeenFloor = true
    }

    private var floorIsFixed = false

    // MARK: Targets

    func addTarget(_ target: TrainingTarget) {
        let entity = TargetEntity(target)
        targets[target.id] = entity
        targetsRoot.addChild(entity.root)
    }

    func updateTargets(_ list: [TrainingTarget], now: TimeInterval, dt: Double) {
        for target in list { targets[target.id]?.update(position: target.position(at: now), dt: Float(dt)) }
    }

    func removeTarget(_ id: Int, burstAt point: Vec3?) {
        targets.removeValue(forKey: id)?.root.removeFromParent()
        if let point { effects.impact(at: SIMD3(point), strength: 1.4) }
    }

    func removeAllTargets() {
        targets.values.forEach { $0.root.removeFromParent() }
        targets.removeAll()
    }

    // MARK: Simulation

    /// Simulator only: dragging looks around because there is no motion data.
    func look(deltaX: Double, deltaY: Double) {
        guard isSimulatedWorld else { return }
        simulatedCamera.yaw -= deltaX * 0.004
        simulatedCamera.pitch = min(1.2, max(-1.2, simulatedCamera.pitch - deltaY * 0.004))
    }

    #if targetEnvironment(simulator)
    /// Turns the synthetic camera, for tests that record how things move. Phones have no such function.
    func turn(to point: Vec3) {
        let way = point - simulatedCamera.position, flat = (way.x * way.x + way.z * way.z).squareRoot()
        simulatedCamera.yaw += remainder(atan2(-way.x, -way.z) - simulatedCamera.yaw, 2 * .pi) * 0.12
        simulatedCamera.pitch += (atan2(way.y, flat) - simulatedCamera.pitch) * 0.12
    }
    #endif

    private func buildSimulatedWorld() {
        let world = AnchorEntity(world: SIMD3<Float>.zero)
        simulatedWorld = world
        buildBackdrop()
        ArmorySet.makeLights(target: [0, 1.4, -2.5]).forEach { world.addChild($0) }
        let camera = PerspectiveCamera()
        camera.camera.near = 0.01
        camera.camera.fieldOfViewInDegrees = Float(simulatedCamera.fieldOfView * 180 / .pi)
        weaponAnchor.addChild(camera)
        simulatedCameraEntity = camera
        view.scene.addAnchor(world)
        view.environment.background = .color(UIColor(white: 0.03, alpha: 1))
        Task { [view] in
            if let environment = await ArmorySet.makeEnvironment() { view.environment.lighting.resource = environment }
        }
    }

    private var simulatedWorld: AnchorEntity?
    private var backdrop: Entity?

    /// A flat with walls and furniture for games that need a room, an empty hall for the others.
    private func buildBackdrop() {
        backdrop?.removeFromParent()
        let new = detail == .mesh ? ArmorySet.makeFlat(.practice) : ArmorySet.makeRoom(size: 14)
        simulatedWorld?.addChild(new)
        backdrop = new
        if detail == .mesh {
            scanner.restore(.practice, marks: [])
            // Looks through the doorway into the other room.
            simulatedCamera.yaw = -1.2
        }
    }

    private static func makeKeyLight() -> Entity {
        // Real rooms are often dim; this keeps the weapon readable without lighting anything else.
        let light = PointLight()
        light.light.intensity = 900
        light.light.attenuationRadius = 1.4
        light.position = [-0.15, 0.35, 0.05]
        return light
    }

    // MARK: Frame

    private func update(dt rawDelta: TimeInterval) {
        let now = GameClock.now
        // SceneEvents reports zero on the first frame.
        let dt = (lastFrameAt.map { now - $0 } ?? rawDelta) * (RuntimeEnvironment.isShowingMotion ? 0.2 : 1)
        lastFrameAt = now
        updateFrameRate(dt: dt)
        if status.warning == .failed, now - lastRestartAt > 2 {
            lastRestartAt = now
            startCamera()
        }
        giveUpRelocalizing(now: now)

        if isSimulatedWorld {
            weaponAnchor.position = SIMD3(simulatedCamera.position)
            weaponAnchor.orientation = simd_quatf(angle: Float(simulatedCamera.yaw), axis: [0, 1, 0])
                * simd_quatf(angle: Float(simulatedCamera.pitch), axis: [1, 0, 0])
        }
        let transform = isSimulatedWorld ? weaponAnchor.transform : view.cameraTransform
        cameraTransform = transform
        findFloor(from: transform.translation, now: now)
        noteSpace(from: transform.translation, now: now)
        watchSteps(from: transform.translation, now: now, dt: dt)
        let forward = transform.rotation.act([0, 0, -1])
        let yaw = Double(atan2(-forward.x, -forward.z))
        let pitch = Double(asin(min(1, max(-1, forward.y))))
        var yawRate = 0.0, pitchRate = 0.0
        if let last = lastAngles, dt > 0 {
            yawRate = remainder(yaw - last.yaw, 2 * .pi) / dt
            pitchRate = (pitch - last.pitch) / dt
        }
        lastAngles = (yaw, pitch)

        if let simulatedTracking {
            let mapper = mapper
            var camera = simulatedCamera
            if !isSimulatedWorld {
                camera = SimulatedCamera(position: Vec3(transform.translation), yaw: yaw, pitch: pitch)
            } else {
                // Vision space covers the whole 4:3 image, the view only its aspect-fill crop.
                camera.fieldOfView = 2 * atan(tan(simulatedCamera.fieldOfView / 2) * mapper.screenScale / max(1, Double(view.bounds.height)))
            }
            simulatedTracking.update(camera: camera, aspect: mapper.aspect, now: now)
        } else {
            updateOrientation()
        }
        onFrame?(Frame(now: now, dt: dt, cameraPosition: Vec3(transform.translation), cameraYaw: yaw, cameraPitch: pitch,
                       yawRate: yawRate, pitchRate: pitchRate))
    }

    private var frameCount = 0
    private var frameWindow = 0.0

    private func updateFrameRate(dt: Double) {
        frameCount += 1
        frameWindow += dt
        guard frameWindow >= 0.5 else { return }
        status.diagnostics.framesPerSecond = Double(frameCount) / frameWindow
        frameCount = 0
        frameWindow = 0
    }
}

extension Vec3 {
    init(_ v: SIMD3<Float>) { self.init(Double(v.x), Double(v.y), Double(v.z)) }
}

extension SIMD3 where Scalar == Float {
    init(_ v: Vec3) { self.init(Float(v.x), Float(v.y), Float(v.z)) }
}
