import Foundation

public enum ThermalLevel: Int, Comparable, Sendable {
    case nominal, fair, serious, critical
    public static func < (a: ThermalLevel, b: ThermalLevel) -> Bool { a.rawValue < b.rawValue }
}

public struct PerformanceProfile: Equatable, Sendable {
    public var targetFrameRate: Int
    /// Upper limit. A frame is only analysed once the one before it is done.
    public var visionRate: Double
    /// Pose updates a second while skeletons are drawn, where more of them are visible.
    public var skeletonRate: Double { targetFrameRate <= 30 ? visionRate : max(visionRate, 24) }
    public var renderScale: Double
    public var particleBudget: Int
    public var usesDepth: Bool

    public static func preset(_ quality: QualityPreset) -> PerformanceProfile {
        switch quality {
        case .low: .init(targetFrameRate: 30, visionRate: 10, renderScale: 0.6, particleBudget: 8, usesDepth: false)
        case .medium: .init(targetFrameRate: 60, visionRate: 15, renderScale: 0.75, particleBudget: 14, usesDepth: true)
        case .high, .auto: .init(targetFrameRate: 60, visionRate: 20, renderScale: 0.9, particleBudget: 22, usesDepth: true)
        case .ultra: .init(targetFrameRate: 60, visionRate: 30, renderScale: 1, particleBudget: 32, usesDepth: true)
        }
    }

    /// AUTO follows device temperature. Fixed presets are honoured until the device is critical.
    public static func resolve(quality: QualityPreset, thermal: ThermalLevel) -> PerformanceProfile {
        if thermal == .critical { return preset(.low) }
        guard quality == .auto else { return preset(quality) }
        return switch thermal {
        case .nominal: preset(.high)
        case .fair: preset(.medium)
        case .serious, .critical: preset(.low)
        }
    }
}

/// Decides which camera frames reach computer vision: rate limited, one at a time, newest wins.
public struct FrameGate: Sendable {
    public var rate: Double
    private var isBusy = false
    private var lastStart: TimeInterval = -.infinity
    public private(set) var skippedWhileBusy = 0

    public init(rate: Double) { self.rate = rate }

    public mutating func tryBegin(at time: TimeInterval) -> Bool {
        // The 10% slack stops a 60 Hz camera from aliasing a 20 Hz target down to 15 Hz.
        guard time - lastStart >= 0.9 / max(1, rate) else { return false }
        guard !isBusy else {
            skippedWhileBusy += 1
            return false
        }
        isBusy = true
        lastStart = time
        return true
    }

    public mutating func finish() { isBusy = false }
}
