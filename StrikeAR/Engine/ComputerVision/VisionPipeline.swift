import ARKit
import Vision
import StrikeCore

/// Runs body-pose detection on its own queue, then updates the player tracker.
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
        var usesDepth = true
        var detectsPeople = true
    }

    private let queue = DispatchQueue(label: "strikear.vision", qos: .userInitiated)
    private let lock = NSLock()
    private var gate = FrameGate(rate: 12)
    private var settings = Settings()

    private var tracker = PlayerTracker()
    private var locator = PhoneLocator()
    private let poseRequest = VNDetectHumanBodyPoseRequest()

    /// Called on the vision queue.
    private let onOutput: @Sendable (Output) -> Void

    init(onOutput: @escaping @Sendable (Output) -> Void) { self.onOutput = onOutput }

    func apply(_ profile: PerformanceProfile) {
        lock.lock()
        defer { lock.unlock() }
        gate.rate = profile.visionRate
        settings.usesDepth = profile.usesDepth
    }

    /// Training has no other players, so it skips the expensive part.
    func setDetectsPeople(_ enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        settings.detectsPeople = enabled
    }

    func register(players: Set<PlayerID>, spaces: [PlayerID: UUID], localPlayer: PlayerID?) {
        queue.async {
            self.tracker.register(players: players, localPlayer: localPlayer)
            self.locator.register(spaces)
        }
    }

    func reset() { queue.async { self.tracker.reset() } }

    /// Safe to call from any queue, at camera rate. Never blocks on inference.
    func submit(image: CVPixelBuffer, depth: CVPixelBuffer?, phones: [PhonePose], lens: CameraLens, timestamp: TimeInterval) {
        lock.lock()
        let accepted = gate.tryBegin(at: timestamp)
        let current = settings
        let skipped = gate.skippedWhileBusy
        lock.unlock()
        guard accepted else { return }

        queue.async {
            let output = autoreleasepool {
                self.process(image: image, depth: current.usesDepth ? depth : nil, phones: phones, lens: lens,
                             timestamp: timestamp, detectsPeople: current.detectsPeople, skipped: skipped)
            }
            self.lock.lock()
            self.gate.finish()
            self.lock.unlock()
            self.onOutput(output)
        }
    }

    private func process(image: CVPixelBuffer, depth: CVPixelBuffer?, phones: [PhonePose], lens: CameraLens,
                         timestamp: TimeInterval, detectsPeople: Bool, skipped: Int) -> Output {
        let started = GameClock.now
        let orientation = lens.orientation
        let size = CGSize(width: CVPixelBufferGetWidth(image), height: CVPixelBufferGetHeight(image))
        // Only image-space conversions are used here, so the view size is irrelevant.
        let mapper = CoordinateMapper(imageSize: size, viewSize: size, orientation: orientation)
        let handler = VNImageRequestHandler(cvPixelBuffer: image, orientation: orientation == .sensorNative ? .up : .down)

        // A failed request leaves no results for this frame; the tracker then treats it as unseen.
        let succeeded = detectsPeople && (try? handler.perform([poseRequest])) != nil

        var detections: [PersonDetection] = []
        if succeeded {
            let sampler = PixelSampler(image: image, depth: depth, mapper: mapper)
            detections = (poseRequest.results ?? []).map { observation in
                let pose = Self.pose(from: observation, mapper: mapper)
                return PersonDetection(pose: pose, color: sampler.torsoColor(pose), depth: sampler.torsoDepth(pose))
            }
        }
        var sightings = locator.locate(phones, lens: lens, at: timestamp)
        if let depth {
            for i in sightings.indices {
                sightings[i].visibleDistance = sightings[i].point.flatMap { PixelSampler.depth(in: depth, at: mapper.sensor(fromTracking: $0)) }
            }
        }
        let snapshot = tracker.update(detections: detections, phones: sightings, timestamp: timestamp)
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
