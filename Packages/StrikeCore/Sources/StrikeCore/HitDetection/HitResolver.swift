#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public enum HitShape: Equatable, Sendable {
    case polygon([CGPoint])
    case capsule(from: CGPoint, to: CGPoint, radius: Double)

    public func contains(_ point: CGPoint) -> Bool {
        switch self {
        case .polygon(let vertices): Polygon.contains(point, in: vertices)
        case .capsule(let a, let b, let radius): point.distance(toSegmentFrom: a, to: b) <= radius
        }
    }
}

public struct HitRegion: Equatable, Sendable {
    public var zone: HitZone
    public var shape: HitShape
}

public enum HitRegionBuilder {
    /// Regions ordered by priority: torso first. Nothing is generated above the shoulders
    /// except raised arms, and arms never cover the head area.
    public static func regions(for pose: BodyPose) -> [HitRegion] {
        guard let length = pose.torsoLength, length > 0.01 else { return [] }
        var regions: [HitRegion] = []
        if let polygon = pose.torsoPolygon { regions.append(HitRegion(zone: .torso, shape: .polygon(polygon))) }
        func limb(_ a: BodyJoint, _ b: BodyJoint, _ zone: HitZone, _ width: Double) {
            guard let p = pose.point(a), let q = pose.point(b) else { return }
            regions.append(HitRegion(zone: zone, shape: .capsule(from: p, to: q, radius: width * length)))
        }
        limb(.leftShoulder, .leftElbow, .arm, 0.11)
        limb(.rightShoulder, .rightElbow, .arm, 0.11)
        limb(.leftElbow, .leftWrist, .arm, 0.09)
        limb(.rightElbow, .rightWrist, .arm, 0.09)
        limb(.leftHip, .leftKnee, .leg, 0.16)
        limb(.rightHip, .rightKnee, .leg, 0.16)
        limb(.leftKnee, .leftAnkle, .leg, 0.12)
        limb(.rightKnee, .rightAnkle, .leg, 0.12)
        return regions
    }

    /// Estimated head area, used only to refuse shots.
    public static func excludedHeadArea(for pose: BodyPose) -> HitShape? {
        guard let top = pose.shoulderCenter, let bottom = pose.hipCenter, let length = pose.torsoLength,
              length > 0.01 else { return nil }
        let up = CGPoint(x: Double(top.x - bottom.x) / length, y: Double(top.y - bottom.y) / length)
        func along(_ d: Double) -> CGPoint {
            CGPoint(x: Double(top.x) + Double(up.x) * d * length, y: Double(top.y) + Double(up.y) * d * length)
        }
        return .capsule(from: along(0.34), to: along(0.55), radius: 0.26 * length)
    }

    public static func zone(at point: CGPoint, pose: BodyPose) -> HitZone? {
        if let head = excludedHeadArea(for: pose), head.contains(point) { return nil }
        return regions(for: pose).first { $0.shape.contains(point) }?.zone
    }
}

public enum ShotResolution: Equatable, Sendable {
    case hit(HitClaim)
    case miss
    /// Someone is under the reticle but is not a confirmed participant.
    case unidentifiedTarget
    case ambiguousTarget
    /// Depth shows something solid in front of the target.
    case obstructed
    /// No tracking data, or data too old to trust.
    case trackingUnavailable
}

public struct HitResolver: Sendable {
    public var config: TrackingConfig
    /// Depth shortfall (metres) that counts as an obstacle.
    public var obstacleMargin = 0.6

    public init(config: TrackingConfig = TrackingConfig()) { self.config = config }

    /// - Parameters:
    ///   - reticle: tracking space.
    ///   - reticleDepth: scene depth under the reticle, nil without a depth sensor.
    public func resolve(reticle: CGPoint, snapshot: TrackingSnapshot, reticleDepth: Double? = nil,
                        now: TimeInterval) -> ShotResolution {
        let age = now - snapshot.timestamp
        guard age >= -0.05, age <= config.maximumSnapshotAge else { return .trackingUnavailable }

        let under = snapshot.people.compactMap { person -> (person: TrackedPerson, zone: HitZone)? in
            // Bodies missing from the newest frame are remembered, but cannot be hit.
            guard person.lastSeen == snapshot.timestamp,
                  let zone = HitRegionBuilder.zone(at: reticle, pose: person.pose) else { return nil }
            return (person, zone)
        }
        guard let first = under.first else { return .miss }
        guard under.count == 1 else { return .ambiguousTarget }

        switch first.person.identity {
        case .ambiguous:
            return .ambiguousTarget
        case .unknown, .tentative:
            return .unidentifiedTarget
        case .identified(let player, let confidence):
            if let reticleDepth, let distance = first.person.distance, reticleDepth < distance - obstacleMargin {
                return .obstructed
            }
            return .hit(HitClaim(target: player, zone: first.zone, identityConfidence: confidence,
                                 snapshotAge: max(0, age), distance: first.person.distance))
        }
    }
}
