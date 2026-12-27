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

    /// 0 inside the shape, otherwise the gap to its edge.
    public func distance(to point: CGPoint) -> Double {
        if contains(point) { return 0 }
        switch self {
        case .polygon(let v):
            return v.indices.map { point.distance(toSegmentFrom: v[$0], to: v[($0 + 1) % v.count]) }.min() ?? .infinity
        case .capsule(let a, let b, let radius):
            return point.distance(toSegmentFrom: a, to: b) - radius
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

    /// - Parameter tolerance: how far outside a region still counts, in torso lengths. The regions
    ///   follow the joints, which lie inside the visible outline of a dressed person.
    public static func zone(at point: CGPoint, pose: BodyPose, tolerance: Double = 0) -> HitZone? {
        if isHead(point, pose: pose) { return nil }
        let regions = regions(for: pose)
        if let exact = regions.first(where: { $0.shape.contains(point) }) { return exact.zone }
        guard tolerance > 0, let length = pose.torsoLength else { return nil }
        // Distant people are small enough that the joint error itself outweighs their width.
        let gap = max(tolerance * length, minimumTolerance)
        let near = regions.map { (zone: $0.zone, gap: $0.shape.distance(to: point)) }.min { $0.gap < $1.gap }
        return near.flatMap { $0.gap <= gap ? $0.zone : nil }
    }

    /// In tracking units: 1.2% of the picture height.
    static let minimumTolerance = 0.012

    public static func isHead(_ point: CGPoint, pose: BodyPose) -> Bool {
        excludedHeadArea(for: pose)?.contains(point) ?? false
    }
}

public enum ShotResolution: Equatable, Sendable {
    case hit(HitClaim)
    case miss
    /// Aimed at the head, which never counts.
    case headArea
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
    public static let standardTolerance = 0.12

    public init(config: TrackingConfig = TrackingConfig()) { self.config = config }

    /// - Parameters:
    ///   - reticle: tracking space.
    ///   - reticleDepth: scene depth under the reticle, nil without a depth sensor.
    ///   - tolerance: see `HitRegionBuilder.zone`.
    public func resolve(reticle: CGPoint, snapshot: TrackingSnapshot, reticleDepth: Double? = nil,
                        tolerance: Double = standardTolerance, now: TimeInterval) -> ShotResolution {
        let age = now - snapshot.timestamp
        guard age >= -0.05, age <= config.maximumSnapshotAge else { return .trackingUnavailable }

        // Detection skips a frame now and then; a body gone for longer cannot be hit.
        let present = snapshot.people.filter { snapshot.timestamp - $0.lastSeen <= config.maximumCoast }
        // Exactly on a body beats close to one.
        var under = present.compactMap { person in HitRegionBuilder.zone(at: reticle, pose: person.pose).map { (person: person, zone: $0) } }
        if under.isEmpty {
            if present.contains(where: { HitRegionBuilder.isHead(reticle, pose: $0.pose) }) { return .headArea }
            under = present.compactMap { person in
                HitRegionBuilder.zone(at: reticle, pose: person.pose, tolerance: tolerance).map { (person: person, zone: $0) }
            }
        }
        guard let target = under.first(where: { a in under.allSatisfy { $0.person.id == a.person.id || a.person.isClearlyInFront(of: $0.person) } })
        else { return under.isEmpty ? .miss : .ambiguousTarget }

        switch target.person.identity {
        case .ambiguous:
            return .ambiguousTarget
        case .unknown, .tentative:
            return .unidentifiedTarget
        case .identified(let player, let confidence):
            if let reticleDepth, let distance = target.person.distance, reticleDepth < distance - obstacleMargin {
                return .obstructed
            }
            // Without a depth sensor, the target's own phone tells how far away they are.
            let phoneDistance = snapshot.phones.first { $0.player == player && $0.distance > 0 }?.distance
            return .hit(HitClaim(target: player, zone: target.zone, identityConfidence: confidence,
                                 snapshotAge: max(0, age), distance: target.person.distance ?? phoneDistance))
        }
    }
}

extension TrackedPerson {
    /// Measured by depth when both have it, otherwise by apparent size.
    func isClearlyInFront(of other: TrackedPerson) -> Bool {
        if let mine = distance, let theirs = other.distance { return theirs - mine > 0.6 }
        guard let mine = pose.torsoLength, let theirs = other.pose.torsoLength else { return false }
        return mine > theirs * TrackingConfig.clearSizeRatio
    }
}
