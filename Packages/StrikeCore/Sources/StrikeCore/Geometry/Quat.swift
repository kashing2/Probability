import Foundation

/// Rotation. Small and independent of simd, like `Vec3`.
public struct Quat: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double
    public var w: Double

    public init(x: Double, y: Double, z: Double, w: Double) {
        self.x = x
        self.y = y
        self.z = z
        self.w = w
    }

    public static let identity = Quat(x: 0, y: 0, z: 0, w: 1)

    public init(_ angle: Double, around axis: Vec3) {
        let a = axis.normalized, s = sin(angle / 2)
        self.init(x: a.x * s, y: a.y * s, z: a.z * s, w: cos(angle / 2))
    }

    /// The shortest turn from one direction to another.
    public init(from a: Vec3, to b: Vec3) {
        let a = a.normalized, b = b.normalized, d = a.dot(b)
        if d > 0.999999 { self = .identity; return }
        if d < -0.999999 {
            let side = abs(a.x) < 0.9 ? a.cross(Vec3(1, 0, 0)) : a.cross(Vec3(0, 1, 0))
            self.init(.pi, around: side)
            return
        }
        let c = a.cross(b), l = (c.dot(c) + (1 + d) * (1 + d)).squareRoot()
        self.init(x: c.x / l, y: c.y / l, z: c.z / l, w: (1 + d) / l)
    }

    static func pitch(_ a: Double) -> Quat { Quat(a, around: Vec3(1, 0, 0)) }
    static func yaw(_ a: Double) -> Quat { Quat(a, around: Vec3(0, 1, 0)) }
    static func roll(_ a: Double) -> Quat { Quat(a, around: Vec3(0, 0, 1)) }

    /// First `b`, then `a`.
    public static func * (a: Quat, b: Quat) -> Quat {
        Quat(x: a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, y: a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
             z: a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, w: a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z)
    }

    public var inverse: Quat { Quat(x: -x, y: -y, z: -z, w: w) }

    public func act(_ v: Vec3) -> Vec3 {
        let u = Vec3(x, y, z), t = u.cross(v) * 2
        return v + t * w + u.cross(t)
    }

    public func blended(to b: Quat, _ t: Double) -> Quat {
        let sign = x * b.x + y * b.y + z * b.z + w * b.w < 0 ? -1.0 : 1.0
        let q = Quat(x: x + (b.x * sign - x) * t, y: y + (b.y * sign - y) * t, z: z + (b.z * sign - z) * t, w: w + (b.w * sign - w) * t)
        let l = (q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w).squareRoot()
        return Quat(x: q.x / l, y: q.y / l, z: q.z / l, w: q.w / l)
    }
}

extension Vec3 {
    public func cross(_ o: Vec3) -> Vec3 { Vec3(y * o.z - z * o.y, z * o.x - x * o.z, x * o.y - y * o.x) }
}
