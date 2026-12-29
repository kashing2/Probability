import Foundation

public enum SoundCue: Hashable, Sendable {
    case shot(WeaponID)
    case dryFire, magazineOut, magazineIn, reloadComplete, weaponSwitch
    case menuTap, menuConfirm, menuBack, logoReveal
    case hitConfirm, elimination, damageTaken, lowHealth
    case countdownTick, matchStart, victory, defeat
    case targetPop
    // Handling of particular weapons
    case boltAction, shellIn, overheat
    // Skills
    case skillReady, shieldUp, shieldHit, healing, overcharge, radarPing, jam, cloak
    // Raids
    case riftOpen, windUp, enemyShot, enemySpit, enemyHeavy, enemyDown, bossDown, explosion, whoosh, roar, weakHit, coin, boon
    // Gadgets and the timed reload
    case bounce, smoke, flash, perfectReload
    // Operations: the infected, the room and the devices
    case groan, snarl, shriek, gurgle, distantMoan, stomp, breach, glass, creak, gust
    case trackerPulse, trackerBeep, siren, objective, radioCall, downed, pickup

    public static var all: [SoundCue] {
        WeaponID.allCases.map { .shot($0) } + [
            .dryFire, .magazineOut, .magazineIn, .reloadComplete, .weaponSwitch, .menuTap, .menuConfirm,
            .menuBack, .logoReveal, .hitConfirm, .elimination, .damageTaken, .lowHealth, .countdownTick,
            .matchStart, .victory, .defeat, .targetPop, .boltAction, .shellIn, .overheat, .skillReady, .shieldUp, .shieldHit,
            .healing, .overcharge, .radarPing, .jam, .cloak, .riftOpen, .windUp, .enemyShot, .enemySpit, .enemyHeavy, .enemyDown,
            .bossDown, .explosion, .whoosh, .roar, .weakHit, .coin, .boon, .bounce, .smoke, .flash, .perfectReload,
            .groan, .snarl, .shriek, .gurgle, .distantMoan, .stomp, .breach, .glass, .creak, .gust,
            .trackerPulse, .trackerBeep, .siren, .objective, .radioCall, .downed, .pickup
        ]
    }
}

extension SoundCue {
    /// WAV files in the app bundle, for weapon sounds. Several takes keep rapid fire from sounding looped.
    public var recordings: [String] {
        switch self {
        case .shot(let id): (1...3).map { "shot_\(id.rawValue)_\($0)" }
        case .magazineOut, .magazineIn, .reloadComplete, .weaponSwitch, .dryFire: ["\(self)"]
        case .boltAction: ["reloadComplete"]
        case .shellIn: ["magazineIn"]
        default: []
        }
    }
}

/// Generates every sound that is not a recording from oscillators and filtered noise.
/// Mono samples in -1...1.
public struct SoundSynth: Sendable {
    public let sampleRate: Double

    public init(sampleRate: Double = 44_100) { self.sampleRate = sampleRate }

    /// Empty for recorded sounds.
    public func render(_ cue: SoundCue) -> [Float] {
        var canvas = Canvas(sampleRate: sampleRate, seed: seed(for: cue))
        switch cue {
        case .shot, .dryFire, .magazineOut, .magazineIn, .reloadComplete, .weaponSwitch, .boltAction, .shellIn: return []
        case .menuTap:
            canvas.click(at: 0, frequency: 1700, decay: 0.014, gain: 0.3)
        case .menuConfirm:
            canvas.click(at: 0, frequency: 980, decay: 0.03, gain: 0.35)
            canvas.tone(at: 0.03, duration: 0.14, from: 660, to: 880, decay: 0.06, gain: 0.22)
        case .menuBack:
            canvas.tone(at: 0, duration: 0.1, from: 620, to: 420, decay: 0.05, gain: 0.25)
        case .logoReveal:
            canvas.noise(at: 0, duration: 0.6, decay: 0.35, cutoff: 0.05, gain: 0.3)
            canvas.click(at: 0.45, frequency: 340, decay: 0.09, gain: 0.8)
            canvas.tone(at: 0.45, duration: 0.8, from: 82, to: 60, decay: 0.3, gain: 0.5)
            canvas.click(at: 0.62, frequency: 1300, decay: 0.03, gain: 0.35)
        case .hitConfirm:
            canvas.tone(at: 0, duration: 0.07, from: 1450, to: 1300, decay: 0.022, gain: 0.45)
        case .elimination:
            canvas.tone(at: 0, duration: 0.12, from: 980, to: 940, decay: 0.05, gain: 0.45)
            canvas.tone(at: 0.09, duration: 0.25, from: 1470, to: 1400, decay: 0.09, gain: 0.45)
        case .damageTaken:
            canvas.noise(at: 0, duration: 0.12, decay: 0.05, cutoff: 0.1, gain: 0.6)
            canvas.tone(at: 0, duration: 0.18, from: 170, to: 80, decay: 0.07, gain: 0.6)
        case .lowHealth:
            canvas.tone(at: 0, duration: 0.14, from: 64, to: 52, decay: 0.05, gain: 0.7)
            canvas.tone(at: 0.2, duration: 0.14, from: 60, to: 48, decay: 0.05, gain: 0.5)
        case .countdownTick:
            canvas.tone(at: 0, duration: 0.1, from: 740, to: 740, decay: 0.035, gain: 0.4)
        case .matchStart:
            canvas.tone(at: 0, duration: 0.45, from: 1110, to: 1110, decay: 0.16, gain: 0.35)
            canvas.tone(at: 0, duration: 0.45, from: 555, to: 555, decay: 0.2, gain: 0.35)
        case .victory: melody([392, 523.25, 659.25, 783.99], step: 0.13, into: &canvas)
        case .defeat: melody([392, 349.23, 293.66], step: 0.2, into: &canvas)
        case .targetPop:
            // Struck steel.
            canvas.noise(at: 0, duration: 0.05, decay: 0.012, cutoff: 0.6, gain: 0.5)
            canvas.click(at: 0, frequency: 1240, decay: 0.12, gain: 0.55)
        case .overheat:
            canvas.noise(at: 0, duration: 1.1, decay: 0.4, cutoff: 0.5, gain: 0.35)
            canvas.tone(at: 0, duration: 0.3, from: 520, to: 210, decay: 0.12, gain: 0.25)
        case .skillReady:
            canvas.tone(at: 0, duration: 0.12, from: 880, to: 880, decay: 0.05, gain: 0.25)
            canvas.tone(at: 0.08, duration: 0.3, from: 1320, to: 1320, decay: 0.11, gain: 0.25)
        case .shieldUp:
            canvas.tone(at: 0, duration: 0.5, from: 180, to: 620, decay: 0.3, gain: 0.35)
            canvas.tone(at: 0.02, duration: 0.5, from: 272, to: 930, decay: 0.25, gain: 0.2)
        case .shieldHit:
            canvas.click(at: 0, frequency: 760, decay: 0.07, gain: 0.5)
            canvas.tone(at: 0, duration: 0.2, from: 500, to: 260, decay: 0.08, gain: 0.3)
        case .healing: melody([523.25, 659.25, 880], step: 0.1, into: &canvas)
        case .overcharge:
            canvas.tone(at: 0, duration: 0.6, from: 110, to: 880, decay: 0.45, gain: 0.35)
            canvas.noise(at: 0, duration: 0.5, decay: 0.3, cutoff: 0.35, gain: 0.2)
        case .radarPing:
            canvas.tone(at: 0, duration: 0.9, from: 1180, to: 1160, decay: 0.25, gain: 0.4)
            canvas.tone(at: 0.35, duration: 0.6, from: 1180, to: 1160, decay: 0.2, gain: 0.16)
        case .jam:
            for i in 0..<9 { canvas.tone(at: Double(i) * 0.05, duration: 0.05, from: i % 2 == 0 ? 240 : 1500, to: i % 3 == 0 ? 90 : 420, decay: 0.05, gain: 0.3) }
            canvas.noise(at: 0, duration: 0.45, decay: 0.3, cutoff: 0.8, gain: 0.2)
        case .cloak:
            canvas.noise(at: 0, duration: 0.6, decay: 0.3, cutoff: 0.12, gain: 0.3)
            canvas.tone(at: 0, duration: 0.6, from: 900, to: 180, decay: 0.3, gain: 0.2)
        case .riftOpen:
            canvas.tone(at: 0, duration: 0.8, from: 60, to: 210, decay: 0.45, gain: 0.45)
            canvas.noise(at: 0, duration: 0.7, decay: 0.35, cutoff: 0.18, gain: 0.35)
        case .windUp:
            canvas.tone(at: 0, duration: 0.5, from: 260, to: 1040, decay: 0.5, gain: 0.2)
        case .enemyShot:
            canvas.tone(at: 0, duration: 0.25, from: 1300, to: 320, decay: 0.09, gain: 0.4)
            canvas.noise(at: 0, duration: 0.08, decay: 0.03, cutoff: 0.5, gain: 0.25)
        case .enemySpit:
            canvas.noise(at: 0, duration: 0.3, decay: 0.1, cutoff: 0.22, gain: 0.5)
            canvas.tone(at: 0, duration: 0.25, from: 220, to: 420, decay: 0.09, gain: 0.35)
        case .enemyHeavy:
            canvas.tone(at: 0, duration: 0.6, from: 340, to: 70, decay: 0.25, gain: 0.6)
            canvas.noise(at: 0, duration: 0.3, decay: 0.12, cutoff: 0.2, gain: 0.4)
        case .enemyDown:
            canvas.noise(at: 0, duration: 0.4, decay: 0.11, cutoff: 0.3, gain: 0.6)
            canvas.click(at: 0, frequency: 420, decay: 0.09, gain: 0.5)
            canvas.tone(at: 0, duration: 0.35, from: 460, to: 90, decay: 0.13, gain: 0.4)
        case .bossDown:
            canvas.noise(at: 0, duration: 1.9, decay: 0.6, cutoff: 0.12, gain: 0.8)
            canvas.tone(at: 0, duration: 1.8, from: 160, to: 34, decay: 0.8, gain: 0.7)
            canvas.click(at: 0.1, frequency: 210, decay: 0.3, gain: 0.5)
        case .explosion:
            canvas.noise(at: 0, duration: 0.9, decay: 0.24, cutoff: 0.16, gain: 0.8)
            canvas.tone(at: 0, duration: 0.6, from: 130, to: 40, decay: 0.2, gain: 0.7)
        case .whoosh:
            canvas.noise(at: 0, duration: 0.35, decay: 0.16, cutoff: 0.3, gain: 0.45)
            canvas.tone(at: 0, duration: 0.3, from: 520, to: 200, decay: 0.12, gain: 0.15)
        case .roar:
            canvas.tone(at: 0, duration: 1.3, from: 74, to: 52, decay: 0.7, gain: 0.6)
            canvas.tone(at: 0, duration: 1.3, from: 111, to: 70, decay: 0.6, gain: 0.45)
            canvas.noise(at: 0, duration: 1.3, decay: 0.6, cutoff: 0.09, gain: 0.7)
        case .weakHit:
            canvas.tone(at: 0, duration: 0.09, from: 1900, to: 1700, decay: 0.03, gain: 0.45)
            canvas.click(at: 0, frequency: 2300, decay: 0.03, gain: 0.35)
        case .coin:
            canvas.tone(at: 0, duration: 0.08, from: 1568, to: 1568, decay: 0.03, gain: 0.25)
            canvas.tone(at: 0.06, duration: 0.3, from: 2093, to: 2093, decay: 0.1, gain: 0.25)
        case .boon: melody([440, 554.37, 659.25, 880], step: 0.08, into: &canvas)
        case .bounce:
            canvas.click(at: 0, frequency: 780, decay: 0.03, gain: 0.5)
            canvas.noise(at: 0, duration: 0.06, decay: 0.02, cutoff: 0.4, gain: 0.3)
        case .smoke:
            canvas.noise(at: 0, duration: 0.12, decay: 0.05, cutoff: 0.2, gain: 0.7)
            canvas.noise(at: 0.05, duration: 1.6, decay: 0.7, cutoff: 0.6, gain: 0.22)
        case .flash:
            canvas.noise(at: 0, duration: 0.35, decay: 0.07, cutoff: 0.6, gain: 0.8)
            canvas.tone(at: 0.02, duration: 1.7, from: 3300, to: 3250, decay: 0.7, gain: 0.12)
        case .perfectReload:
            canvas.click(at: 0, frequency: 1250, decay: 0.05, gain: 0.45)
            canvas.tone(at: 0.05, duration: 0.3, from: 1318, to: 1318, decay: 0.09, gain: 0.3)
            canvas.tone(at: 0.11, duration: 0.35, from: 1976, to: 1976, decay: 0.11, gain: 0.3)
        case .groan:
            canvas.voice(at: 0, duration: 1.5, pitch: [82, 96, 88, 70], formants: [(520, 90, 1), (980, 120, 0.6), (2300, 220, 0.25)], rasp: 0.35, gain: 0.9)
        case .snarl:
            canvas.voice(at: 0, duration: 0.7, pitch: [120, 165, 105], formants: [(680, 110, 1), (1250, 160, 0.8), (2700, 260, 0.4)], rasp: 0.75, gain: 1)
        case .shriek:
            canvas.voice(at: 0, duration: 1.8, pitch: [420, 780, 820, 760, 540], formants: [(980, 130, 1), (1900, 200, 0.9), (3300, 300, 0.7)], rasp: 0.55, gain: 1)
            canvas.voice(at: 0.05, duration: 1.7, pitch: [433, 811, 845, 790, 520], formants: [(1100, 150, 1), (2500, 260, 0.7)], rasp: 0.4, gain: 0.5)
        case .gurgle:
            for i in 0..<9 { canvas.voice(at: Double(i) * 0.085, duration: 0.12, pitch: [70 + Double(i % 3) * 14, 52], formants: [(380 + Double(i % 4) * 90, 90, 1), (900, 160, 0.4)], rasp: 0.6, gain: 0.8) }
        case .distantMoan:
            canvas.voice(at: 0, duration: 1.9, pitch: [104, 128, 118, 92], formants: [(430, 70, 1), (760, 110, 0.35)], rasp: 0.15, gain: 0.5)
        case .stomp:
            canvas.tone(at: 0, duration: 0.45, from: 92, to: 34, decay: 0.13, gain: 0.9)
            canvas.noise(at: 0, duration: 0.25, decay: 0.05, cutoff: 0.08, gain: 0.7)
        case .breach:
            // Wood giving way.
            canvas.noise(at: 0, duration: 0.5, decay: 0.07, cutoff: 0.22, gain: 0.9)
            canvas.tone(at: 0, duration: 0.3, from: 150, to: 60, decay: 0.07, gain: 0.7)
            for i in 0..<6 { canvas.click(at: 0.05 + Double(i * i) * 0.017, frequency: 300 + Double(i) * 70, decay: 0.02, gain: 0.3) }
        case .glass:
            canvas.noise(at: 0, duration: 0.2, decay: 0.03, cutoff: 0.9, gain: 0.6)
            for i in 0..<14 { canvas.click(at: Double(i * i) * 0.0048, frequency: 2300 + Double((i * 7) % 11) * 260, decay: 0.035, gain: 0.22) }
        case .creak:
            canvas.voice(at: 0, duration: 1.4, pitch: [34, 52, 61, 45, 30], formants: [(620, 60, 1), (1480, 90, 0.6), (2600, 140, 0.3)], rasp: 0.1, gain: 0.45)
        case .gust:
            canvas.noise(at: 0, duration: 1.9, decay: 1.4, cutoff: 0.03, gain: 0.35)
            canvas.voice(at: 0.1, duration: 1.8, pitch: [210, 260, 235, 190], formants: [(300, 40, 1)], rasp: 1, gain: 0.25)
        case .trackerPulse:
            canvas.tone(at: 0, duration: 0.12, from: 210, to: 150, decay: 0.04, gain: 0.3)
        case .trackerBeep:
            canvas.tone(at: 0, duration: 0.11, from: 1720, to: 1690, decay: 0.045, gain: 0.45)
        case .siren:
            for i in 0..<3 { canvas.tone(at: Double(i) * 0.6, duration: 0.55, from: 480, to: 760, decay: 0.7, gain: 0.35) }
        case .objective:
            canvas.tone(at: 0, duration: 0.2, from: 784, to: 784, decay: 0.09, gain: 0.3)
            canvas.tone(at: 0.12, duration: 0.5, from: 1175, to: 1175, decay: 0.18, gain: 0.3)
        case .radioCall:
            canvas.noise(at: 0, duration: 0.09, decay: 0.06, cutoff: 0.6, gain: 0.35)
            canvas.tone(at: 0.08, duration: 0.09, from: 980, to: 980, decay: 0.08, gain: 0.3)
            canvas.tone(at: 0.19, duration: 0.09, from: 1240, to: 1240, decay: 0.08, gain: 0.3)
        case .downed:
            canvas.tone(at: 0, duration: 1.2, from: 220, to: 55, decay: 0.5, gain: 0.6)
            canvas.noise(at: 0, duration: 0.5, decay: 0.15, cutoff: 0.1, gain: 0.6)
        case .pickup:
            canvas.click(at: 0, frequency: 640, decay: 0.03, gain: 0.4)
            canvas.tone(at: 0.04, duration: 0.2, from: 988, to: 1318, decay: 0.08, gain: 0.28)
        }
        return canvas.finished()
    }

    private func melody(_ notes: [Double], step: Double, into canvas: inout Canvas) {
        for (i, note) in notes.enumerated() {
            let isLast = i == notes.count - 1
            canvas.tone(at: Double(i) * step, duration: isLast ? 0.9 : step * 1.6, from: note, to: note,
                        decay: isLast ? 0.35 : 0.12, gain: 0.32)
            canvas.tone(at: Double(i) * step, duration: isLast ? 0.9 : step * 1.6, from: note / 2, to: note / 2,
                        decay: isLast ? 0.4 : 0.14, gain: 0.2)
        }
    }

    private func seed(for cue: SoundCue) -> UInt64 {
        UInt64(SoundCue.all.firstIndex(of: cue) ?? 0) &* 7919 &+ 17
    }
}

private struct Canvas {
    let sampleRate: Double
    private var samples: [Double] = []
    private var generator: SeededGenerator

    init(sampleRate: Double, seed: UInt64) {
        self.sampleRate = sampleRate
        generator = SeededGenerator(seed: seed)
    }

    private mutating func reserve(_ start: Double, _ duration: Double) -> Range<Int> {
        let first = Int(start * sampleRate), last = Int((start + duration) * sampleRate)
        if last > samples.count { samples += [Double](repeating: 0, count: last - samples.count) }
        return first..<last
    }

    mutating func tone(at start: Double, duration: Double, from: Double, to: Double, decay: Double, gain: Double) {
        var phase = 0.0
        let range = reserve(start, duration)
        for i in range {
            let t = Double(i - range.lowerBound) / sampleRate
            let glide = 1 - exp(-t / max(0.001, duration * 0.3))
            phase += 2 * .pi * (from + (to - from) * glide) / sampleRate
            samples[i] += (sin(phase) + 0.18 * sin(2 * phase)) * envelope(t, decay, duration) * gain
        }
    }

    mutating func click(at start: Double, frequency: Double, decay: Double, gain: Double) {
        let duration = decay * 6
        let range = reserve(start, duration)
        for i in range {
            let t = Double(i - range.lowerBound) / sampleRate
            // Inharmonic partials read as metal.
            let ring = sin(2 * .pi * frequency * t) + 0.6 * sin(2 * .pi * frequency * 2.76 * t)
                + 0.35 * sin(2 * .pi * frequency * 5.4 * t)
            samples[i] += ring * 0.5 * envelope(t, decay, duration) * gain
        }
    }

    /// `cutoff` is the one-pole low-pass coefficient, 0...1.
    mutating func noise(at start: Double, duration: Double, decay: Double, cutoff: Double, gain: Double) {
        var low = 0.0
        let range = reserve(start, duration)
        let makeup = 1 / max(0.05, cutoff).squareRoot()
        for i in range {
            let t = Double(i - range.lowerBound) / sampleRate
            low += (Double.random(in: -1...1, using: &generator) - low) * cutoff
            samples[i] += low * makeup * envelope(t, decay, duration) * gain
        }
    }

    /// A throat: rough pulses through a few resonances. `rasp` mixes in breath and unsteadiness.
    mutating func voice(at start: Double, duration: Double, pitch: [Double], formants: [(frequency: Double, width: Double, gain: Double)], rasp: Double, gain: Double) {
        let range = reserve(start, duration)
        var phase = 0.0, wobble = 0.0, breath = 0.0
        var filters = formants.map { f in
            let r = exp(-.pi * f.width / sampleRate)
            return (a: 2 * r * cos(2 * .pi * f.frequency / sampleRate), b: -r * r, scale: (1 - r) * 6 * f.gain, y1: 0.0, y2: 0.0)
        }
        for i in range {
            let t = Double(i - range.lowerBound) / sampleRate, along = t / duration * Double(pitch.count - 1), k = min(pitch.count - 2, Int(along))
            let blend = (along - Double(k)), smooth = blend * blend * (3 - 2 * blend)
            let noise = Double.random(in: -1...1, using: &generator)
            wobble += (noise * 40 - wobble) * 0.0012
            breath += (noise - breath) * 0.5
            phase += (pitch[k] + (pitch[k + 1] - pitch[k]) * smooth) * (1 + wobble * (0.6 + rasp)) / sampleRate
            let cycle = phase - phase.rounded(.down)
            // Sharp closing of the vocal folds.
            var x = (cycle < 0.6 ? cycle / 0.6 : 1 - (cycle - 0.6) / 0.4 * 2) - 0.35
            x = x * (1 - rasp * 0.5) + breath * rasp * (0.5 + 0.8 * (1 - cycle))
            var sum = 0.0
            for n in filters.indices {
                let y = x * filters[n].scale + filters[n].a * filters[n].y1 + filters[n].b * filters[n].y2
                filters[n].y2 = filters[n].y1
                filters[n].y1 = y
                sum += y
            }
            let shape = min(1, t / 0.06) * min(1, max(0, duration - t) / (duration * 0.35))
            samples[i] += sum * shape * gain
        }
    }

    private func envelope(_ t: Double, _ decay: Double, _ duration: Double) -> Double {
        let attack = min(1, t / 0.001)
        let release = min(1, max(0, duration - t) / 0.004)
        return attack * release * exp(-t / decay)
    }

    /// Soft limiting keeps layered sounds inside -1...1.
    func finished() -> [Float] { samples.map { Float(tanh($0 * 1.2) * 0.9) } }
}
