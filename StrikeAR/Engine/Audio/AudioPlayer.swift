import AVFAudio
import StrikeCore

/// Plays recorded weapon sounds and synthesized effects through a small pool of reusable player nodes.
@MainActor
final class AudioPlayer {
    private let engine = AVAudioEngine()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var buffers: [SoundCue: [AVAudioPCMBuffer]] = [:]
    private var nextTake: [SoundCue: Int] = [:]
    private var isReady = false
    var settings = GameSettings()

    /// Renders all effects off the main thread, then starts the engine.
    func prepare() async {
        guard !isReady else { return }
        let rendered = await Task.detached(priority: .userInitiated) { () -> [(SoundCue, [Float])] in
            let synth = SoundSynth()
            return SoundCue.all.filter { $0.recordings.isEmpty }.map { ($0, synth.render($0)) }
        }.value
        guard !isReady, let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        for (cue, samples) in rendered {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData?[0] else { continue }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            for (i, sample) in samples.enumerated() { channel[i] = sample }
            buffers[cue] = [buffer]
        }
        for cue in SoundCue.all where !cue.recordings.isEmpty {
            buffers[cue] = cue.recordings.compactMap { Self.recording($0, format: format) }
        }
        for _ in 0..<20 {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            voices.append(node)
        }
        isReady = true
        startEngine()
    }

    /// Nil when the file is missing or not in `format`.
    static func recording(_ name: String, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "wav"), let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == format.sampleRate, file.processingFormat.channelCount == format.channelCount,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil else { return nil }
        return buffer
    }

    /// Also call after interruptions, route changes and returning to the foreground.
    func startEngine() {
        guard isReady, !engine.isRunning else { return }
        // Ambient respects the silent switch and mixes with the player's own music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    /// `pan` runs from -1 (left) to 1 (right).
    func play(_ cue: SoundCue, gain: Double = 1, pan: Double = 0) {
        guard isReady, let takes = buffers[cue], !takes.isEmpty else { return }
        let take = nextTake[cue, default: 0]
        nextTake[cue] = (take + 1) % takes.count
        let group = Self.isInterface(cue) ? settings.interfaceVolume : settings.weaponVolume
        let volume = Float(settings.masterVolume * group * gain)
        guard volume > 0.001 else { return }
        startEngine()
        guard engine.isRunning else { return }
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        voice.volume = volume
        voice.pan = Float(pan)
        voice.scheduleBuffer(takes[take % takes.count], at: nil, options: .interrupts)
        voice.play()
    }

    private static func isInterface(_ cue: SoundCue) -> Bool {
        switch cue {
        case .menuTap, .menuConfirm, .menuBack, .logoReveal, .countdownTick, .matchStart, .victory, .defeat: true
        default: false
        }
    }
}
