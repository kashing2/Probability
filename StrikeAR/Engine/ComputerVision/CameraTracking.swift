import ARKit
import StrikeCore

/// Connects the ARKit session to the vision pipeline and publishes results on the main actor.
/// ARKit is the only camera client; vision reuses its frames.
@MainActor
final class CameraTracking: TrackingProvider {
    let isSimulated = false
    private(set) var snapshot = TrackingSnapshot.empty
    let feed: CameraFeed
    private let pipeline: VisionPipeline
    private weak var session: ARSession?
    private let status: CameraStatus
    private var lastOutputAt: TimeInterval = 0
    private(set) var orientation = CameraOrientation.sensorNative
    private(set) var imageSize = CGSize(width: 1920, height: 1440)

    /// Our own AR session's identifier, which other phones use to find us.
    var space: UUID? { session?.identifier }
    var linkedPlayers: Set<PlayerID> { snapshot.linkedPlayers }

    /// - Parameter onSpaceData: called on the camera queue with map updates for the other phones. Nil when playing alone.
    init(session: ARSession, status: CameraStatus, scanner: SpaceScanner, onSpaceData: (@Sendable (Data, Bool) -> Void)?) {
        self.session = session
        self.status = status
        let relay = OutputRelay()
        pipeline = VisionPipeline { output in relay.deliver(output) }
        feed = CameraFeed(pipeline: pipeline, status: status, scanner: scanner, onSpaceData: onSpaceData)
        session.delegateQueue = feed.queue
        session.delegate = feed
        relay.receiver = self
    }

    func apply(_ profile: PerformanceProfile) { pipeline.apply(profile) }

    func setDetectsPeople(_ enabled: Bool) { pipeline.setDetectsPeople(enabled) }

    func setOrientation(_ new: CameraOrientation) {
        guard new != orientation else { return }
        orientation = new
        feed.setOrientation(new)
        // Old positions are meaningless in the rotated image.
        pipeline.reset()
        snapshot = .empty
    }

    func configure(players: Set<PlayerID>, spaces: [PlayerID: UUID], localPlayer: PlayerID?) {
        pipeline.register(players: players, spaces: spaces, localPlayer: localPlayer)
    }

    func receiveSpaceData(_ data: Data) {
        guard let session else { return }
        feed.receive(data, for: session)
    }

    var pictureTime: TimeInterval {
        let now = GameClock.now
        guard let time = session?.currentFrame?.timestamp else { return now }
        return min(now, max(now - 0.2, time))
    }

    func depth(at point: CGPoint) -> Double? {
        guard let map = session?.currentFrame?.sceneDepth?.depthMap else { return nil }
        let mapper = CoordinateMapper(imageSize: imageSize, viewSize: imageSize, orientation: orientation)
        return PixelSampler.depth(in: map, at: mapper.sensor(fromTracking: point))
    }

    fileprivate func receive(_ output: VisionPipeline.Output) {
        // A frame analysed before a rotation can arrive after it.
        guard output.orientation == orientation, output.snapshot.timestamp > snapshot.timestamp else { return }
        snapshot = output.snapshot
        imageSize = output.resolution
        let now = GameClock.now
        let interval = now - lastOutputAt
        lastOutputAt = now
        var diagnostics = status.diagnostics
        diagnostics.visionMilliseconds = output.inferenceTime * 1000
        if interval > 0, interval < 2 { diagnostics.visionRate = diagnostics.visionRate * 0.85 + 0.15 / interval }
        diagnostics.skippedFrames = output.skippedFrames
        diagnostics.cameraResolution = output.resolution
        status.diagnostics = diagnostics
    }
}

/// Hops vision results to the main actor.
private final class OutputRelay: @unchecked Sendable {
    /// Written once during setup and only read on the main actor.
    weak var receiver: CameraTracking?

    func deliver(_ output: VisionPipeline.Output) {
        Task { @MainActor in self.receiver?.receive(output) }
    }
}

/// ARSession delegate. Runs on its own queue so camera delivery never waits for the main thread.
final class CameraFeed: NSObject, ARSessionDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "strikear.camera", qos: .userInteractive)
    private let pipeline: VisionPipeline
    private let status: CameraStatus
    private let lock = NSLock()
    private var orientation = CameraOrientation.sensorNative
    private var isInterrupted = false
    private var lastWarning: CameraWarning?
    private let onSpaceData: (@Sendable (Data, Bool) -> Void)?

    private let scanner: SpaceScanner

    init(pipeline: VisionPipeline, status: CameraStatus, scanner: SpaceScanner, onSpaceData: (@Sendable (Data, Bool) -> Void)?) {
        self.pipeline = pipeline
        self.status = status
        self.scanner = scanner
        self.onSpaceData = onSpaceData
    }

    func setOrientation(_ new: CameraOrientation) {
        lock.lock()
        orientation = new
        lock.unlock()
    }

    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        lock.lock()
        let current = orientation
        lock.unlock()
        pipeline.submit(image: frame.capturedImage, depth: frame.sceneDepth?.depthMap,
                        phones: onSpaceData == nil ? [] : Self.phones(in: frame), lens: Self.lens(of: frame.camera, current),
                        timestamp: frame.timestamp)
        publish(warning(for: frame))
    }

    private static func phones(in frame: ARFrame) -> [PhonePose] {
        let toCamera = frame.camera.transform.inverse
        return frame.anchors.compactMap { anchor in
            guard let participant = anchor as? ARParticipantAnchor, let space = participant.sessionIdentifier else { return nil }
            let world = participant.transform.columns.3
            let local = toCamera * world
            return PhonePose(space: space, world: Vec3(SIMD3(world.x, world.y, world.z)), camera: Vec3(SIMD3(local.x, local.y, local.z)))
        }
    }

    private static func lens(of camera: ARCamera, _ orientation: CameraOrientation) -> CameraLens {
        let k = camera.intrinsics, height = Double(camera.imageResolution.height)
        return CameraLens(focal: Double(k.columns.1.y) / height,
                          center: CGPoint(x: Double(k.columns.2.x) / height, y: Double(k.columns.2.y) / height),
                          aspect: Double(camera.imageResolution.width) / height, orientation: orientation)
    }

    // MARK: Shared space

    /// Map updates describe visual features of the room. They hold no pictures and go only to the other players.
    func session(_ session: ARSession, didOutputCollaborationData data: ARSession.CollaborationData) {
        guard let onSpaceData,
              let encoded = try? NSKeyedArchiver.archivedData(withRootObject: data, requiringSecureCoding: true) else { return }
        onSpaceData(encoded, data.priority == .critical)
    }

    func receive(_ data: Data, for session: ARSession) {
        queue.async {
            guard let update = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARSession.CollaborationData.self, from: data) else {
                let status = self.status
                Task { @MainActor in if !status.cannotReadSpace { status.cannotReadSpace = true } }
                return
            }
            session.update(with: update)
        }
    }

    /// After an interruption the map must be found again, not replaced: walls and other phones depend on it.
    func sessionShouldAttemptRelocalization(_ session: ARSession) -> Bool { true }

    // MARK: Room

    func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { scanner.receive(anchors) }
    func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { scanner.receive(anchors) }
    func session(_ session: ARSession, didRemove anchors: [ARAnchor]) { scanner.remove(anchors) }

    func sessionWasInterrupted(_ session: ARSession) {
        isInterrupted = true
        pipeline.reset()
        publish(.interrupted)
    }

    func sessionInterruptionEnded(_ session: ARSession) { isInterrupted = false }

    func session(_ session: ARSession, didFailWithError error: Error) {
        publish((error as? ARError)?.code == .cameraUnauthorized ? .permissionDenied : .failed)
    }

    private func warning(for frame: ARFrame) -> CameraWarning? {
        if isInterrupted { return .interrupted }
        // About 1000 lumens is a well-lit room; 250 is where people become hard to detect.
        if case .limited(.relocalizing) = frame.camera.trackingState { return .relocalizing }
        if let light = frame.lightEstimate?.ambientIntensity, light < 250 { return .lowLight }
        switch frame.camera.trackingState {
        case .normal: return nil
        case .notAvailable: return .initializing
        case .limited(let reason):
            switch reason {
            case .excessiveMotion: return .movingTooFast
            case .insufficientFeatures: return .lowDetail
            case .relocalizing: return .relocalizing
            default: return .initializing
            }
        }
    }

    /// Only touched on `queue`, so repeated values cost nothing on the main thread.
    private func publish(_ warning: CameraWarning?) {
        guard warning != lastWarning else { return }
        lastWarning = warning
        let status = status
        Task { @MainActor in status.warning = warning }
    }
}
