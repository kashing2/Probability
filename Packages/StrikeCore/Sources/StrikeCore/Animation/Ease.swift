import Foundation

/// Curves from 0 to 1. Input outside 0...1 is clamped.
public enum Ease {
    public static func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    /// `smooth`, running from `a` to `b`.
    public static func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double { smooth((x - a) / (b - a)) }

    /// Fast at first, like anything that blows apart.
    public static func out(_ x: Double) -> Double {
        let left = 1 - min(1, max(0, x))
        return 1 - left * left * left
    }

    /// Slow at first, like something being pulled in.
    public static func into(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * t
    }

    /// Shoots a little past 1 and settles.
    public static func overshoot(_ x: Double) -> Double {
        let t = min(1, max(0, x)) - 1
        return 1 + 2.7 * t * t * t + 1.7 * t * t
    }

    /// Opens with a small overshoot, stays, and snaps shut.
    public static func openAndClose(_ x: Double) -> Double {
        x < 0.3 ? overshoot(x / 0.3) : 1 - into((x - 0.72) / 0.28)
    }
}
