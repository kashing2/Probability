#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Body landmarks used by the game. Face landmarks are intentionally not representable.
public enum BodyJoint: String, CaseIterable, Codable, Sendable {
    case leftShoulder, rightShoulder, leftElbow, rightElbow, leftWrist, rightWrist
    case leftHip, rightHip, leftKnee, rightKnee, leftAnkle, rightAnkle
}

public struct JointSample: Equatable, Sendable {
    /// Tracking space.
    public var position: CGPoint
    public var confidence: Double
    public init(position: CGPoint, confidence: Double) {
        self.position = position
        self.confidence = confidence
    }
}

public struct BodyPose: Equatable, Sendable {
    public var joints: [BodyJoint: JointSample]

    public init(joints: [BodyJoint: JointSample]) { self.joints = joints }

    public func point(_ joint: BodyJoint) -> CGPoint? { joints[joint]?.position }

    public func filtered(minimumConfidence: Double) -> BodyPose {
        BodyPose(joints: joints.filter { $0.value.confidence >= minimumConfidence })
    }

    public var meanConfidence: Double {
        joints.isEmpty ? 0 : joints.values.reduce(0) { $0 + $1.confidence } / Double(joints.count)
    }

    public var bounds: CGRect { CGRect(enclosing: joints.values.map(\.position)) }

    /// Shoulder line to hip line, or nil without at least one shoulder and one hip.
    public var torsoLength: Double? {
        guard let top = shoulderCenter, let bottom = hipCenter else { return nil }
        return top.distance(to: bottom)
    }

    public var shoulderCenter: CGPoint? { Self.center(point(.leftShoulder), point(.rightShoulder)) }
    public var hipCenter: CGPoint? { Self.center(point(.leftHip), point(.rightHip)) }

    public var torsoCenter: CGPoint? {
        guard let top = shoulderCenter, let bottom = hipCenter else { return nil }
        return top.midpoint(to: bottom)
    }

    /// Torso outline. Side views collapse the shoulder width, so a minimum width relative
    /// to torso length is enforced. It never extends above the shoulder line.
    public var torsoPolygon: [CGPoint]? {
        guard let top = shoulderCenter, let bottom = hipCenter, let length = torsoLength, length > 0.01 else {
            return nil
        }
        let axis = CGPoint(x: Double(bottom.x - top.x) / length, y: Double(bottom.y - top.y) / length)
        let normal = CGPoint(x: -axis.y, y: axis.x)
        func halfWidth(_ a: BodyJoint, _ b: BodyJoint, minimum: Double) -> Double {
            guard let p = point(a), let q = point(b) else { return minimum * length }
            return max(p.distance(to: q) / 2 * 1.1, minimum * length)
        }
        let shoulderHalf = halfWidth(.leftShoulder, .rightShoulder, minimum: 0.28)
        let hipHalf = halfWidth(.leftHip, .rightHip, minimum: 0.24)
        func offset(_ p: CGPoint, _ amount: Double) -> CGPoint {
            CGPoint(x: Double(p.x) + Double(normal.x) * amount, y: Double(p.y) + Double(normal.y) * amount)
        }
        return [offset(top, shoulderHalf), offset(top, -shoulderHalf), offset(bottom, -hipHalf), offset(bottom, hipHalf)]
    }

    public var torsoBounds: CGRect? { torsoPolygon.map { CGRect(enclosing: $0) } }

    private static func center(_ a: CGPoint?, _ b: CGPoint?) -> CGPoint? {
        switch (a, b) {
        case (let a?, let b?): a.midpoint(to: b)
        case (let a?, nil): a
        case (nil, let b?): b
        case (nil, nil): nil
        }
    }
}

/// Coarse hue/brightness histogram of a torso. Kept in memory for the life of a track only.
public struct ColorSignature: Equatable, Sendable {
    public private(set) var bins: [Double]
    static let hueBins = 12
    static let greyBins = 4

    /// Samples are RGB in 0...1.
    public init?(samples: [(r: Double, g: Double, b: Double)]) {
        guard samples.count >= 16 else { return nil }
        var bins = [Double](repeating: 0, count: Self.hueBins + Self.greyBins)
        for s in samples {
            let high = max(s.r, s.g, s.b), low = min(s.r, s.g, s.b), chroma = high - low
            if chroma < 0.12 || high < 0.12 {
                bins[Self.hueBins + min(Self.greyBins - 1, max(0, Int(high * Double(Self.greyBins))))] += 1
            } else {
                var hue: Double
                if high == s.r { hue = (s.g - s.b) / chroma } else if high == s.g { hue = 2 + (s.b - s.r) / chroma } else {
                    hue = 4 + (s.r - s.g) / chroma
                }
                if hue < 0 { hue += 6 }
                bins[min(Self.hueBins - 1, Int(hue / 6 * Double(Self.hueBins)))] += 1
            }
        }
        let total = Double(samples.count)
        self.bins = bins.map { $0 / total }
    }

    /// Bhattacharyya coefficient: 1 identical, 0 disjoint.
    public func similarity(to other: ColorSignature) -> Double {
        zip(bins, other.bins).reduce(0) { $0 + ($1.0 * $1.1).squareRoot() }
    }

    mutating func blend(toward other: ColorSignature, _ t: Double) {
        for i in bins.indices { bins[i] += (other.bins[i] - bins[i]) * t }
    }
}

public struct PersonDetection: Equatable, Sendable {
    public var pose: BodyPose
    public var color: ColorSignature?
    /// Metres, from scene depth when available.
    public var depth: Double?

    public init(pose: BodyPose, color: ColorSignature? = nil, depth: Double? = nil) {
        self.pose = pose
        self.color = color
        self.depth = depth
    }
}
