import Foundation

/// Soft pictures for light, smoke and fire, described as opacity over a square from -1 to 1 (y up).
/// Every shape fades out before the edge, so no picture shows its corners.
public enum SpriteShape: CaseIterable, Sendable {
    case glow, ring, smoke, flame, star, flash, vortex, streak, coin, shadow

    /// 0...1
    public func opacity(x: Double, y: Double) -> Double {
        let r = (x * x + y * y).squareRoot(), angle = atan2(y, x)
        let value: Double = switch self {
        case .glow: pow(max(0, 1 - r), 2.2)
        case .shadow: 0.75 * pow(max(0, 1 - r), 1.3)
        case .ring: exp(-pow((r - 0.84) / 0.045, 2)) + 0.35 * Ease.smooth(r, 0.35, 0.84) * (r < 0.84 ? 1 : 0)
        case .smoke: Ease.smooth(1 - r, 0.05, 0.75) * Ease.smooth(Self.cloud(x * 2.2 + 19, y * 2.2 + 42), 0.22, 0.70)
        case .flame:
            // Eaten away from the outside, with a solid heart.
            Ease.smooth(Self.cloud(x * 3 + 31, y * 3 + 11) + (0.72 - r) * 1.15, 0.42, 0.78) * Ease.smooth(1 - r, 0, 0.25)
        case .star:
            max(pow(max(0, 1 - r * 1.5), 1.6), Self.spikes(r, angle, count: 8, reach: [1, 0.5], width: 0.085))
        case .flash:
            max(pow(max(0, 1 - r * 1.45), 0.9), Self.spikes(r, angle, count: 5, reach: [0.95, 0.65, 0.85, 0.6, 0.75], width: 0.42))
        case .vortex:
            (0.35 + 0.65 * pow(0.5 + 0.5 * cos(3 * angle + 11 * r), 2)) * Ease.smooth(r, 0.12, 0.55) * Ease.smooth(1 - r, 0, 0.22)
                + 0.9 * exp(-pow((r - 0.80) / 0.05, 2))
        case .streak: (0.35 * exp(-pow(y / 0.42, 2)) + 0.65 * exp(-pow(y / 0.14, 2))) * Ease.smooth(1 - abs(y), 0, 0.3) * Ease.smooth(1 - abs(x), 0, 0.3)
        case .coin: Ease.smooth(1 - r, 0.10, 0.16) * (abs(r - 0.62) < 0.05 ? 0.55 : 1)
        }
        // Nothing may touch the border, or the square becomes visible.
        return min(1, max(0, value)) * Ease.smooth(1 - max(abs(x), abs(y)), 0, 0.04)
    }

    /// Pointed rays around the middle.
    private static func spikes(_ r: Double, _ angle: Double, count: Int, reach: [Double], width: Double) -> Double {
        let step = 2 * Double.pi / Double(count)
        let turn = (angle + 2 * .pi) / step, index = Int(turn.rounded())
        let away = abs(turn - Double(index)) * step, length = reach[index % count % reach.count]
        guard r < length else { return 0 }
        let along = 1 - r / length
        // Measured across the ray, so it is as wide near the middle as it is long.
        let across = r * sin(min(.pi / 2, away)) / (width * pow(along, 0.8) + 0.001)
        return Ease.smooth(1 - across) * pow(along, 0.5)
    }

    /// Layered value noise, roughly 0...1. The same on every launch.
    private static func cloud(_ x: Double, _ y: Double) -> Double {
        var sum = 0.0, weight = 0.53, scale = 1.0
        for _ in 0..<4 {
            sum += noise(x * scale, y * scale) * weight
            weight /= 2
            scale *= 2.07
        }
        return sum
    }

    private static func noise(_ x: Double, _ y: Double) -> Double {
        let left = x.rounded(.down), low = y.rounded(.down)
        func corner(_ dx: Double, _ dy: Double) -> Double {
            let s = sin((left + dx) * 127.1 + (low + dy) * 311.7) * 43758.5453
            return s - s.rounded(.down)
        }
        let u = Ease.smooth(x - left), v = Ease.smooth(y - low)
        let bottom = corner(0, 0) + (corner(1, 0) - corner(0, 0)) * u, top = corner(0, 1) + (corner(1, 1) - corner(0, 1)) * u
        return bottom + (top - bottom) * v
    }
}
