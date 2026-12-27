import Foundation

/// Minimal 3D vector so gameplay maths stays independent of simd/RealityKit.
public struct Vec3: Codable, Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vec3(0, 0, 0)

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x - b.x, a.y - b.y, a.z - b.z) }
    public static func * (a: Vec3, s: Double) -> Vec3 { Vec3(a.x * s, a.y * s, a.z * s) }

    public func dot(_ o: Vec3) -> Double { x * o.x + y * o.y + z * o.z }
    public var isFinite: Bool { x.isFinite && y.isFinite && z.isFinite }
    public var length: Double { dot(self).squareRoot() }

    public var normalized: Vec3 {
        let l = length
        return l > 1e-9 ? self * (1 / l) : .zero
    }
}

public struct Ray: Equatable, Sendable {
    public var origin: Vec3
    /// Unit length.
    public var direction: Vec3

    public init(origin: Vec3, direction: Vec3) {
        self.origin = origin
        self.direction = direction.normalized
    }

    /// Distance along the ray to the first intersection with a sphere, or nil when it misses.
    public func distance(toSphereAt center: Vec3, radius: Double) -> Double? {
        let toCenter = center - origin
        let along = toCenter.dot(direction)
        let closestSquared = toCenter.dot(toCenter) - along * along
        let radiusSquared = radius * radius
        guard closestSquared <= radiusSquared else { return nil }
        let half = (radiusSquared - closestSquared).squareRoot()
        let near = along - half
        if near >= 0 { return near }
        let far = along + half
        return far >= 0 ? 0 : nil
    }
}
