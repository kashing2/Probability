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

    init(session: ARSession, status: CameraStatus) {
        self.session = session
        self.status = status
        let relay = OutputRelay()
        pipeline = VisionPipeline { output in relay.deliver(output) }
        feed = CameraFeed(pipeline: pipeline, status: status)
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

    func configure(markerSet: MarkerSetID?, players: Set<PlayerID>, localPlayer: PlayerID?) {
        pipeline.register(markerSet: markerSet, players: players, localPlayer: localPlayer)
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

    init(pipeline: VisionPipeline, status: CameraStatus) {
        self.pipeline = pipeline
        self.status = status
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
        pipeline.submit(image: frame.capturedImage, depth: frame.sceneDepth?.depthMap, timestamp: frame.timestamp,
                        orientation: current)
        publish(warning(for: frame))
    }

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
        if let light = frame.lightEstimate?.ambientIntensity, light < 250 { return .lowLight }
        switch frame.camera.trackingState {
        case .normal: return nil
        case .notAvailable: return .initializing
        case .limited(let reason):
            switch reason {
            case .excessiveMotion: return .movingTooFast
            case .insufficientFeatures: return .lowDetail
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
