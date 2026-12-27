#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Bones between the tracked joints. There is no head: face landmarks are never read.
public enum Skeleton {
    public static let bones: [(BodyJoint, BodyJoint)] = [
        (.leftShoulder, .rightShoulder), (.leftHip, .rightHip),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist), (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle), (.rightHip, .rightKnee), (.rightKnee, .rightAnkle)
    ]
}

/// Turns the 10 to 24 poses a second from the camera into fluid motion for drawing. Hits never use this.
public struct SkeletonSmoother: Sendable {
    public struct Figure: Equatable, Sendable {
        public var id: Int
        public var identity: TrackIdentity
        public var joints: [BodyJoint: CGPoint]
    }

    static let minimumConfidence = 0.3
    /// Per second; about 95% of the way in a tenth of a second.
    static let speed = 30.0
    /// A pose is at least one inference old when it arrives, so it is moved along with the body.
    static let maximumLead: TimeInterval = 0.15
    static let hideAfter: TimeInterval = 0.4

    private var shown: [Int: [BodyJoint: CGPoint]] = [:]
    private var last: TimeInterval?

    public init() {}

    public mutating func update(_ snapshot: TrackingSnapshot, now: TimeInterval) -> [Figure] {
        let dt = last.map { max(0, now - $0) } ?? 0
        last = now
        let step = 1 - exp(-dt * Self.speed)
        let lead = min(Self.maximumLead, max(0, now - snapshot.timestamp))
        var next: [Int: [BodyJoint: CGPoint]] = [:]
        let figures = snapshot.people.compactMap { person -> Figure? in
            guard now - person.lastSeen < Self.hideAfter else { return nil }
            var joints: [BodyJoint: CGPoint] = [:]
            for (joint, sample) in person.pose.joints where sample.confidence >= Self.minimumConfidence {
                let x = Double(sample.position.x) + Double(person.velocity.x) * lead
                let y = Double(sample.position.y) + Double(person.velocity.y) * lead
                if let old = shown[person.id]?[joint] {
                    joints[joint] = CGPoint(x: Double(old.x) + (x - Double(old.x)) * step, y: Double(old.y) + (y - Double(old.y)) * step)
                } else {
                    joints[joint] = CGPoint(x: x, y: y)
                }
            }
            next[person.id] = joints
            return Figure(id: person.id, identity: person.identity, joints: joints)
        }
        shown = next
        return figures
    }
}
