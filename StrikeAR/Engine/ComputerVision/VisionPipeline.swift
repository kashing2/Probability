import ARKit
import Vision
import StrikeCore

/// Runs body-pose and QR detection on its own queue, then updates the player tracker.
///
/// One camera frame is held at a time. Frames arriving while inference is busy are dropped,
/// so the newest frame always wins and nothing queues up.
///
/// `@unchecked Sendable`: `gate` and `settings` are guarded by `lock`; every other property is
/// only touched on `queue`.
final class VisionPipeline: @unchecked Sendable {
    struct Output: Sendable {
        var snapshot: TrackingSnapshot
        var inferenceTime: TimeInterval
        var skippedFrames: Int
        var resolution: CGSize
        var orientation: CameraOrientation
    }

    private struct Settings {
        var markerInterval = 2
        var usesDepth = true
        var detectsPeople = true
    }

    private let queue = DispatchQueue(label: "strikear.vision", qos: .userInitiated)
    private let lock = NSLock()
    private var gate = FrameGate(rate: 12)
    private var settings = Settings()

    private var tracker = PlayerTracker()
    private var frameIndex = 0
    private let poseRequest = VNDetectHumanBodyPoseRequest()
    private let barcodeRequest: VNDetectBarcodesRequest = {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        return request
    }()

    /// Called on the vision queue.
    private let onOutput: @Sendable (Output) -> Void

    init(onOutput: @escaping @Sendable (Output) -> Void) { self.onOutput = onOutput }

    func apply(_ profile: PerformanceProfile) {
        lock.lock()
        defer { lock.unlock() }
        gate.rate = profile.visionRate
        settings.markerInterval = max(1, profile.markerInterval)
        settings.usesDepth = profile.usesDepth
    }

    /// The marker check screen only needs QR codes.
    func setDetectsPeople(_ enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        settings.detectsPeople = enabled
    }

    func register(markerSet: MarkerSetID?, players: Set<PlayerID>, localPlayer: PlayerID?) {
        queue.async { self.tracker.register(markerSet: markerSet, players: players, localPlayer: localPlayer) }
    }

    func reset() { queue.async { self.tracker.reset() } }

    /// Safe to call from any queue, at camera rate. Never blocks on inference.
    func submit(image: CVPixelBuffer, depth: CVPixelBuffer?, timestamp: TimeInterval, orientation: CameraOrientation) {
        lock.lock()
        let accepted = gate.tryBegin(at: timestamp)
        let current = settings
        let skipped = gate.skippedWhileBusy
        lock.unlock()
        guard accepted else { return }

        queue.async {
            let output = autoreleasepool {
                self.process(image: image, depth: current.usesDepth ? depth : nil, timestamp: timestamp,
                             orientation: orientation, settings: current, skipped: skipped)
            }
            self.lock.lock()
            self.gate.finish()
            self.lock.unlock()
            self.onOutput(output)
        }
    }

    private func process(image: CVPixelBuffer, depth: CVPixelBuffer?, timestamp: TimeInterval,
                         orientation: CameraOrientation, settings: Settings, skipped: Int) -> Output {
        let started = GameClock.now
        let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        // Only image-space conversions are used here, so the view size is irrelevant.
        let mapper = CoordinateMapper(imageSize: size, viewSize: size, orientation: orientation)
        let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: orientation == .sensorNative ? .up : .down)

        frameIndex += 1
        let readsMarkers = !settings.detectsPeople || frameIndex % settings.markerInterval == 0
        var requests: [VNRequest] = []
        if settings.detectsPeople { requests.append(poseRequest) }
        if readsMarkers { requests.append(barcodeRequest) }
        // A failed request leaves no results for this frame; the tracker then treats it as unseen.
        let succeeded = (try? handler.perform(requests)) != nil

        var detections: [PersonDetection] = []
        if succeeded, settings.detectsPeople {
            let sampler = PixelSampler(image: image, depth: depth, mapper: mapper)
            detections = (poseRequest.results ?? []).map { observation in
                let pose = Self.pose(from: observation, mapper: mapper)
                return PersonDetection(pose: pose, color: sampler.torsoColor(pose), depth: sampler.torsoDepth(pose))
            }
        }
        var markers: [MarkerObservation] = []
        if succeeded, readsMarkers {
            markers = (barcodeRequest.results ?? []).compactMap { observation in
                guard let string = observation.payloadStringValue, let payload = MarkerPayload(string: string) else { return nil }
                return MarkerObservation(payload: payload, bounds: mapper.tracking(fromVision: observation.boundingBox),
                                         confidence: Double(observation.confidence))
            }
        }
        let snapshot = tracker.update(detections: detections, markers: markers, timestamp: timestamp)
        return Output(snapshot: snapshot, inferenceTime: GameClock.now - started, skippedFrames: skipped,
                      resolution: size, orientation: orientation)
    }

    private static let joints: [(BodyJoint, VNHumanBodyPoseObservation.JointName)] = [
        (.leftShoulder, .leftShoulder), (.rightShoulder, .rightShoulder), (.leftElbow, .leftElbow),
        (.rightElbow, .rightElbow), (.leftWrist, .leftWrist), (.rightWrist, .rightWrist), (.leftHip, .leftHip),
        (.rightHip, .rightHip), (.leftKnee, .leftKnee), (.rightKnee, .rightKnee), (.leftAnkle, .leftAnkle),
        (.rightAnkle, .rightAnkle)
    ]

    /// Face landmarks are never read.
    private static func pose(from observation: VNHumanBodyPoseObservation, mapper: CoordinateMapper) -> BodyPose {
        var result: [BodyJoint: JointSample] = [:]
        for (joint, name) in joints {
            guard let point = try? observation.recognizedPoint(name), point.confidence > 0 else { continue }
            result[joint] = JointSample(position: mapper.tracking(fromVision: point.location), confidence: Double(point.confidence))
        }
        return BodyPose(joints: result)
    }
}
