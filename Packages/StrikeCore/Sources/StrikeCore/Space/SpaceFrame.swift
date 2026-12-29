import Foundation

/// Turns and moves points from one phone's coordinates into another's. All phones agree on which way is down.
public struct SpaceFrame: Equatable, Codable, Sendable {
    /// Turn to the left, radians.
    public var yaw: Double
    public var offset: Vec3

    public init(yaw: Double = 0, offset: Vec3 = .zero) {
        self.yaw = yaw
        self.offset = offset
    }

    public static let identity = SpaceFrame()

    /// From one thing whose place and heading are known in both.
    public init(from theirs: (position: Vec3, yaw: Double), to mine: (position: Vec3, yaw: Double)) {
        yaw = remainder(mine.yaw - theirs.yaw, 2 * .pi)
        offset = .zero
        offset = mine.position - turn(theirs.position)
    }

    public func turn(_ v: Vec3) -> Vec3 {
        let s = sin(yaw), c = cos(yaw)
        return Vec3(v.x * c + v.z * s, v.y, v.z * c - v.x * s)
    }

    public func map(_ p: Vec3) -> Vec3 { turn(p) + offset }

    public var inverse: SpaceFrame {
        var f = SpaceFrame(yaw: -yaw)
        f.offset = f.turn(offset) * -1
        return f
    }

    /// Follows small corrections smoothly and jumps when the difference is large.
    public func blended(towards new: SpaceFrame, amount: Double) -> SpaceFrame {
        guard (new.offset - offset).length < 1, abs(remainder(new.yaw - yaw, 2 * .pi)) < 0.5 else { return new }
        let t = min(1, max(0, amount))
        return SpaceFrame(yaw: yaw + remainder(new.yaw - yaw, 2 * .pi) * t, offset: offset + (new.offset - offset) * t)
    }
}

extension Vec3 {
    /// The way something looks that has turned `yaw` to the left of -Z.
    public init(heading yaw: Double) { self.init(-sin(yaw), 0, -cos(yaw)) }

    /// The turn that makes something look this way.
    public var heading: Double { atan2(-x, -z) }
}
