import AVFAudio
import StrikeCore

/// Plays synthesized effects through a small pool of reusable player nodes.
@MainActor
final class AudioPlayer {
    private let engine = AVAudioEngine()
    private var voices: [AVAudioPlayerNode] = []
    private var nextVoice = 0
    private var buffers: [SoundCue: AVAudioPCMBuffer] = [:]
    private var isReady = false
    var settings = GameSettings()

    /// Renders all effects off the main thread, then starts the engine.
    func prepare() async {
        guard !isReady else { return }
        let rendered = await Task.detached(priority: .userInitiated) { () -> [(SoundCue, [Float])] in
            let synth = SoundSynth()
            return SoundCue.all.map { ($0, synth.render($0)) }
        }.value
        guard !isReady, let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else { return }
        for (cue, samples) in rendered {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                  let channel = buffer.floatChannelData?[0] else { continue }
            buffer.frameLength = AVAudioFrameCount(samples.count)
            for (i, sample) in samples.enumerated() { channel[i] = sample }
            buffers[cue] = buffer
        }
        for _ in 0..<12 {
            let node = AVAudioPlayerNode()
            engine.attach(node)
            engine.connect(node, to: engine.mainMixerNode, format: format)
            voices.append(node)
        }
        isReady = true
        startEngine()
    }

    /// Also call after interruptions, route changes and returning to the foreground.
    func startEngine() {
        guard isReady, !engine.isRunning else { return }
        // Ambient respects the silent switch and mixes with the player's own music.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        try? engine.start()
    }

    func play(_ cue: SoundCue, gain: Double = 1) {
        guard isReady, let buffer = buffers[cue] else { return }
        let group = Self.isInterface(cue) ? settings.interfaceVolume : settings.weaponVolume
        let volume = Float(settings.masterVolume * group * gain)
        guard volume > 0.001 else { return }
        startEngine()
        guard engine.isRunning else { return }
        let voice = voices[nextVoice]
        nextVoice = (nextVoice + 1) % voices.count
        voice.volume = volume
        voice.scheduleBuffer(buffer, at: nil, options: .interrupts)
        voice.play()
    }

    private static func isInterface(_ cue: SoundCue) -> Bool {
        switch cue {
        case .menuTap, .menuConfirm, .menuBack, .logoReveal, .countdownTick, .matchStart, .victory, .defeat: true
        default: false
        }
    }
}
