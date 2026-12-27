import Foundation

/// Points at the players who recently hit the local player, wherever they are.
public struct DamageDirections: Sendable {
    public struct Hint: Equatable, Identifiable, Sendable {
        public var id: PlayerID
        /// Radians clockwise from straight ahead: 0 in front, half a turn behind.
        public var angle: Double
        /// 1 when new, fading to 0.
        public var strength: Double

        public init(id: PlayerID, angle: Double, strength: Double) {
            self.id = id
            self.angle = angle
            self.strength = strength
        }
    }

    public static let duration: TimeInterval = 2

    private var hits: [PlayerID: TimeInterval] = [:]

    public init() {}

    public mutating func add(_ attacker: PlayerID, at now: TimeInterval) { hits[attacker] = now }
    public mutating func removeAll() { hits = [:] }

    /// Attackers whose position is unknown get no hint; no direction is invented.
    public mutating func hints(phones: [PhoneSighting], from position: Vec3, yaw: Double, now: TimeInterval) -> [Hint] {
        hits = hits.filter { now - $0.value < Self.duration }
        return hits.sorted { $0.key < $1.key }.compactMap { id, at in
            guard let target = phones.first(where: { $0.player == id })?.world else { return nil }
            return Hint(id: id, angle: Self.clockwiseAngle(from: position, yaw: yaw, to: target),
                        strength: 1 - max(0, now - at) / Self.duration)
        }
    }

    /// `yaw` is 0 along -Z and grows to the left.
    public static func clockwiseAngle(from position: Vec3, yaw: Double, to target: Vec3) -> Double {
        let d = target - position
        return remainder(yaw - atan2(-d.x, -d.z), 2 * .pi)
    }
}
