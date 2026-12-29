import AVFAudio
import StrikeCore

/// Plays recorded weapon sounds and synthesized effects.
@MainActor
final class AudioPlayer {
    private let output = AudioOutput()
    var settings = GameSettings()

    /// Loads all sounds and starts the engine. Does not wait for either.
    func prepare() { output.prepare() }

    /// Also call after interruptions, route changes and returning to the foreground.
    func startEngine() { output.start() }

    /// `pan` runs from -1 (left) to 1 (right).
    func play(_ cue: SoundCue, gain: Double = 1, pan: Double = 0) {
        let group = Self.isInterface(cue) ? settings.interfaceVolume : settings.weaponVolume
        let volume = Float(settings.masterVolume * group * gain)
        guard volume > 0.001 else { return }
        output.play(cue, volume: volume, pan: Float(pan))
    }

    /// Heard from a place in the room: from the right side, quieter with distance, dull behind a wall.
    func play(_ cue: SoundCue, at point: Vec3, gain: Double = 1, isBehindWall: Bool = false) {
        let volume = Float(settings.masterVolume * settings.weaponVolume * gain)
        guard volume > 0.001, point.isFinite else { return }
        output.play(cue, volume: volume, at: point, isBehindWall: isBehindWall)
    }

    /// Where the player's head is. Call every frame while using sounds with a place.
    func listen(from view: Viewpoint) { output.listen(from: view) }

    /// Nil when the file is missing or not in `format`.
    nonisolated static func recording(_ name: String, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"), let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == format.sampleRate, file.processingFormat.channelCount == format.channelCount,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else { return nil }
        return buffer
    }

    private static func isInterface(_ cue: SoundCue) -> Bool {
        switch cue {
        case .menuTap, .menuConfirm, .menuBack, .logoReveal, .countdownTick, .matchStart, .victory, .defeat: true
        default: false
        }
    }
}

/// Owns the audio engine and a small pool of reusable player nodes.
///
/// Everything runs on one queue of its own. Starting the engine waits for the system's audio service, which
/// can take seconds after an interruption; on the main thread that would freeze the game.
/// Unchecked: all state is touched on `queue` only.
private final class AudioOutput: @unchecked Sendable {
    /// A sound that had to wait longer than this no longer matches what is on screen.
    private static let maximumDelay = 0.2

    private let queue = DispatchQueue(label: "strikear.audio", qos: .userInteractive)
    private var engine: AVAudioEngine?
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var buffers: [SoundCue: [AVAudioPCMBuffer]] = [:]
    private var nextTake: [SoundCue: Int] = [:]
    private let room = AVAudioEnvironmentNode()
    private var placedVoices: [AVAudioPlayerNode] = []
    private var nextPlacedVoice = 0
    private var lastListenAt: TimeInterval = 0

    func prepare() { queue.async { self.load() } }

    func start() { queue.async { self.startEngine() } }

    func play(_ cue: SoundCue, volume: Float, pan: Float) {
        let requestedAt = GameClock.now
        queue.async {
            guard let take = self.nextTake(of: cue, requestedAt: requestedAt) else { return }
            let voice = self.voices[self.nextVoice]
            self.nextVoice = (self.nextVoice + 1) % self.voices.count
            voice.volume = volume
            voice.pan = pan
            voice.scheduleBuffer(take, at: nil, options: .interrupts)
            voice.play()
        }
    }

    func play(_ cue: SoundCue, volume: Float, at point: Vec3, isBehindWall: Bool) {
        let requestedAt = GameClock.now
        queue.async {
            guard let take = self.nextTake(of: cue, requestedAt: requestedAt) else { return }
            let voice = self.placedVoices[self.nextPlacedVoice]
            self.nextPlacedVoice = (self.nextPlacedVoice + 1) % self.placedVoices.count
            voice.volume = volume
            voice.position = AVAudio3DPoint(x: Float(point.x), y: Float(point.y), z: Float(point.z))
            voice.occlusion = isBehindWall ? -18 : 0
            voice.scheduleBuffer(take, at: nil, options: .interrupts)
            voice.play()
        }
    }

    func listen(from view: Viewpoint) {
        let now = GameClock.now
        guard now - lastListenAt > 0.03 else { return }
        lastListenAt = now
        queue.async {
            self.room.listenerPosition = AVAudio3DPoint(x: Float(view.position.x), y: Float(view.position.y), z: Float(view.position.z))
            let ahead = Vec3(heading: view.yaw)
            self.room.listenerVectorOrientation = AVAudio3DVectorOrientation(forward: AVAudio3DVector(x: Float(ahead.x), y: 0, z: Float(ahead.z)), up: AVAudio3DVector(x: 0, y: 1, z: 0))
        }
    }

    /// Variants in turn. Nil when the sound would come too late or nothing can be played.
    private func nextTake(of cue: SoundCue, requestedAt: TimeInterval) -> AVAudioPCMBuffer? {
        guard let takes = buffers[cue], !takes.isEmpty else { return nil }
        startEngine()
        guard engine?.isRunning == true, GameClock.now - requestedAt < Self.maximumDelay else { return nil }
        let take = nextTake[cue, default: 0]
        nextTake[cue] = (take + 1) % takes.count
        return takes[take % takes.count]
    }

    private func load() {
        guard engine == nil, let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        let synth = SoundSynth()
        for cue in SoundCue.all {
            if cue.recordings.isEmpty {
                buffers[cue] = Self.buffer(synth.render(cue), format: format).map { [$0] }
            } else {
                buffers[cue] = cue.recordings.compactMap { AudioPlayer.recording($0, format: format) }
            }
        }
        let engine = AVAudioEngine()
        for _ in 0..<20 {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            voices.append(node)
        }
        engine.attach(room)
        engine.connect(room, to: engine.mainMixerNode, format: AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2))
        room.outputType = .auto
        room.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        room.distanceAttenuationParameters.referenceDistance = 1.2
        room.distanceAttenuationParameters.maximumDistance = 25
        room.distanceAttenuationParameters.rolloffFactor = 0.9
        room.reverbParameters.enable = true
        room.reverbParameters.loadFactoryReverbPreset(.mediumRoom)
        room.reverbParameters.level = -12
        for _ in 0..<16 {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: room, format: format)
            // Real left, right, front and back on headphones.
            node.renderingAlgorithm = .auto
            node.reverbBlend = 0.18
            placedVoices.append(node)
        }
        self.engine = engine
        startEngine()
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for (i, sample) in samples.enumerated() { channel[i] = sample }
        return buffer
    }

    private func startEngine() {
        guard let engine, !engine.isRunning else { return }
        // Ambient respects the silent switch and mixes with the player's own music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }
}
