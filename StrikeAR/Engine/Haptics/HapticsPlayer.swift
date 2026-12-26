import CoreHaptics

enum HapticCue {
    case fire(heavy: Bool), reloadComplete, hitConfirmed, damage, lowHealth, victory
}

@MainActor
final class HapticsPlayer {
    private var engine: CHHapticEngine?
    var isEnabled = true

    func prepare() {
        guard engine == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        engine = try? CHHapticEngine()
        engine?.isAutoShutdownEnabled = true
        engine?.playsHapticsOnly = true
    }

    func play(_ cue: HapticCue) {
        guard isEnabled, let engine else { return }
        // Auto-shutdown stops the engine when idle, so start it every time; this is a no-op while running.
        do {
            try engine.start()
            let pattern = try CHHapticPattern(events: Self.events(for: cue), parameters: [])
            try engine.makePlayer(with: pattern).start(atTime: CHHapticTimeImmediate)
        } catch {
            // Haptics are optional feedback; nothing in the game depends on them.
        }
    }

    private static func events(for cue: HapticCue) -> [CHHapticEvent] {
        switch cue {
        case .fire(let heavy): [tap(0, heavy ? 0.9 : 0.45, heavy ? 0.4 : 0.6)]
        case .reloadComplete: [tap(0, 0.4, 0.8), tap(0.07, 0.65, 0.5)]
        case .hitConfirmed: [tap(0, 0.55, 1)]
        case .damage: [tap(0, 1, 0.2), rumble(0, 0.14, 0.6)]
        case .lowHealth: [tap(0, 0.6, 0.1), tap(0.18, 0.4, 0.1)]
        case .victory: [tap(0, 0.5, 0.6), tap(0.13, 0.6, 0.6), tap(0.26, 0.8, 0.6), rumble(0.39, 0.4, 0.7)]
        }
    }

    private static func parameters(_ intensity: Float, _ sharpness: Float) -> [CHHapticEventParameter] {
        [CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
         CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)]
    }

    private static func tap(_ time: TimeInterval, _ intensity: Float, _ sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticTransient, parameters: parameters(intensity, sharpness), relativeTime: time)
    }

    private static func rumble(_ time: TimeInterval, _ duration: TimeInterval, _ intensity: Float) -> CHHapticEvent {
        CHHapticEvent(eventType: .hapticContinuous, parameters: parameters(intensity, 0.2), relativeTime: time, duration: duration)
    }
}
