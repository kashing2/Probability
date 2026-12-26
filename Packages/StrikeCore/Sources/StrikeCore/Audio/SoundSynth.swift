import Foundation

public enum SoundCue: Hashable, Sendable {
    case shot(WeaponID)
    case dryFire, magazineOut, magazineIn, reloadComplete, weaponSwitch
    case menuTap, menuConfirm, menuBack, logoReveal
    case hitConfirm, elimination, damageTaken, lowHealth
    case countdownTick, matchStart, victory, defeat
    case targetPop

    public static var all: [SoundCue] {
        WeaponID.allCases.map { .shot($0) } + [
            .dryFire, .magazineOut, .magazineIn, .reloadComplete, .weaponSwitch, .menuTap, .menuConfirm,
            .menuBack, .logoReveal, .hitConfirm, .elimination, .damageTaken, .lowHealth, .countdownTick,
            .matchStart, .victory, .defeat, .targetPop
        ]
    }
}

/// Generates every sound effect from oscillators and filtered noise, so the game ships
/// no recorded audio. Mono samples in -1...1.
public struct SoundSynth: Sendable {
    public let sampleRate: Double
    private let catalog: WeaponCatalog

    public init(sampleRate: Double = 44_100, catalog: WeaponCatalog = .standard) {
        self.sampleRate = sampleRate
        self.catalog = catalog
    }

    public func render(_ cue: SoundCue) -> [Float] {
        var canvas = Canvas(sampleRate: sampleRate, seed: seed(for: cue))
        switch cue {
        case .shot(let id): shot(catalog[id].sound, into: &canvas)
        case .dryFire:
            canvas.click(at: 0, frequency: 2100, decay: 0.012, gain: 0.35)
        case .magazineOut:
            canvas.click(at: 0, frequency: 900, decay: 0.03, gain: 0.45)
            canvas.noise(at: 0.03, duration: 0.12, decay: 0.05, cutoff: 0.18, gain: 0.25)
        case .magazineIn:
            canvas.noise(at: 0, duration: 0.09, decay: 0.05, cutoff: 0.2, gain: 0.22)
            canvas.click(at: 0.09, frequency: 520, decay: 0.045, gain: 0.7)
        case .reloadComplete:
            canvas.click(at: 0, frequency: 1500, decay: 0.02, gain: 0.45)
            canvas.click(at: 0.07, frequency: 760, decay: 0.04, gain: 0.65)
        case .weaponSwitch:
            canvas.noise(at: 0, duration: 0.14, decay: 0.07, cutoff: 0.12, gain: 0.3)
            canvas.click(at: 0.11, frequency: 1100, decay: 0.02, gain: 0.4)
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
            canvas.noise(at: 0, duration: 0.09, decay: 0.03, cutoff: 0.35, gain: 0.55)
            canvas.tone(at: 0, duration: 0.09, from: 520, to: 190, decay: 0.03, gain: 0.4)
        }
        return canvas.finished()
    }

    /// Pneumatic "thock": pressure burst, falling body tone, mechanical tail.
    private func shot(_ p: SoundProfile, into canvas: inout Canvas) {
        canvas.noise(at: 0, duration: p.noiseDecay * 4, decay: p.noiseDecay, cutoff: p.brightness, gain: 0.75 * p.gain)
        canvas.tone(at: 0, duration: p.bodyDecay * 4, from: p.bodyFrequency * 2.2, to: p.bodyFrequency * 0.7,
                    decay: p.bodyDecay, gain: 0.8 * p.gain)
        canvas.click(at: 0.035, frequency: p.bodyFrequency * 7, decay: 0.012, gain: 0.2 * p.gain)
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

    private func envelope(_ t: Double, _ decay: Double, _ duration: Double) -> Double {
        let attack = min(1, t / 0.001)
        let release = min(1, max(0, duration - t) / 0.004)
        return attack * release * exp(-t / decay)
    }

    /// Soft limiting keeps layered sounds inside -1...1.
    func finished() -> [Float] { samples.map { Float(tanh($0 * 1.2) * 0.9) } }
}
