import CoreHaptics
import StrikeCore

enum HapticCue {
    case fire(WeaponID), bolt, roundLoaded, overheated, reloadComplete, hitConfirmed, weakPoint, damage, lowHealth, skill, explosion, victory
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
        case .fire(let id): fire(id)
        case .bolt: [tap(0, 0.35, 0.9), tap(0.13, 0.5, 0.7)]
        case .roundLoaded: [tap(0, 0.45, 0.75)]
        case .overheated: [rumble(0, 0.5, 0.45), tap(0, 0.6, 0.3)]
        case .reloadComplete: [tap(0, 0.4, 0.8), tap(0.07, 0.65, 0.5)]
        case .hitConfirmed: [tap(0, 0.55, 1)]
        case .weakPoint: [tap(0, 0.8, 1), tap(0.05, 0.4, 1)]
        case .skill: [rumble(0, 0.18, 0.5), tap(0.18, 0.8, 0.8)]
        case .explosion: [tap(0, 0.9, 0.1), rumble(0.02, 0.22, 0.55)]
        case .damage: [tap(0, 1, 0.2), rumble(0, 0.14, 0.6)]
        case .lowHealth: [tap(0, 0.6, 0.1), tap(0.18, 0.4, 0.1)]
        case .victory: [tap(0, 0.5, 0.6), tap(0.13, 0.6, 0.6), tap(0.26, 0.8, 0.6), rumble(0.39, 0.4, 0.7)]
        }
    }

    /// Every weapon has its own kick.
    private static func fire(_ id: WeaponID) -> [CHHapticEvent] {
        switch id {
        case .vx4: [tap(0, 0.5, 0.6)]
        case .triad: [tap(0, 0.6, 0.8)]
        case .k9: [tap(0, 0.34, 0.85)]
        case .wasp: [tap(0, 0.28, 1)]
        case .atlas: [tap(0, 0.62, 0.3), rumble(0, 0.05, 0.3)]
        case .lynx: [tap(0, 0.75, 0.6), tap(0.05, 0.25, 0.9)]
        case .p12: [tap(0, 0.55, 0.75)]
        case .magnus: [tap(0, 1, 0.45), rumble(0.01, 0.10, 0.45)]
        case .breach: [tap(0, 1, 0.15), rumble(0, 0.16, 0.8)]
        case .raptor: [tap(0, 1, 0.35), rumble(0, 0.22, 0.65)]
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
