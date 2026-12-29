import Foundation

/// Thrown by hand along the aim. One kind per life.
public enum GadgetID: String, Codable, CaseIterable, Sendable {
    case frag, smoke, flash

    /// Metres within which a frag hurts.
    public static let blastRadius = 2.0
    public static let blastDamage = 90.0
    public static let smokeRadius = 1.3
    public static let smokeDuration: TimeInterval = 9

    public var name: String { rawValue.uppercased() }

    public var summary: String {
        switch self {
        case .frag: "Goes off after \(fuse.formatted()) seconds. Up to \(Int(Self.blastDamage)) damage close by, also to you."
        case .smoke: "Hides everyone behind it for \(Int(Self.smokeDuration)) seconds. No names, no target colour."
        case .flash: "Whites out the screen of everyone looking at it."
        }
    }

    /// How many a player starts a life with.
    public var count: Int { self == .flash ? 2 : 1 }

    /// Seconds from the throw until it takes effect.
    public var fuse: TimeInterval {
        switch self {
        case .frag: 2.2
        case .smoke, .flash: 1.5
        }
    }

    /// How far a blast is from the body below a phone. Someone standing right on it is at zero, not at arm's height.
    public static func distance(from blast: Vec3, toBodyBelow phone: Vec3) -> Double {
        Vec3(blast.x - phone.x, max(0, blast.y - phone.y), blast.z - phone.z).length
    }

    /// Nil beyond the blast.
    public static func blastDamage(at distance: Double) -> Int? {
        guard distance >= 0, distance < blastRadius else { return nil }
        // Full strength up to half a metre.
        let t = max(0, distance - 0.5) / (blastRadius - 0.5)
        return Int((blastDamage * (1 - 0.85 * t)).rounded())
    }

    /// 0...1 for someone `distance` metres away who looks `angle` radians past it.
    public static func flashStrength(distance: Double, angle: Double) -> Double {
        guard distance.isFinite, angle.isFinite else { return 0 }
        let near = min(1, max(0, (9 - distance) / 4))
        return near * (1 - 0.85 * Ease.smooth(abs(angle), 0.6, 1.5))
    }
}

/// Where something thrown is at any moment. The same on every phone for the same start.
public struct GadgetFlight: Equatable, Sendable {
    private static let step = 1.0 / 60
    /// Every sixtieth of a second until it takes effect.
    public let path: [Vec3]
    public var end: Vec3 { path[path.count - 1] }

    init(path: [Vec3]) { self.path = path }

    public init(origin: Vec3, velocity: Vec3, floor: Double, duration: TimeInterval) {
        var position = origin, velocity = velocity, path = [origin]
        for _ in 0..<min(600, max(1, Int((duration / Self.step).rounded()))) {
            velocity.y -= 9.8 * Self.step
            position = position + velocity * Self.step
            if position.y < floor + 0.04, velocity.y < 0 {
                position.y = floor + 0.04
                velocity = Vec3(velocity.x * 0.55, velocity.y < -0.8 ? velocity.y * -0.35 : 0, velocity.z * 0.55)
            }
            path.append(position)
        }
        self.path = path
    }

    /// The same throw in the coordinates of another phone.
    public func mapped(by frame: SpaceFrame) -> GadgetFlight { GadgetFlight(path: path.map(frame.map)) }

    public func position(after time: TimeInterval) -> Vec3 {
        let index = min(Double(path.count - 1), max(0, time / Self.step)), i = Int(index)
        guard i + 1 < path.count else { return end }
        return path[i] + (path[i + 1] - path[i]) * (index - Double(i))
    }

    /// Velocity for a throw along the aim: a little upwards, so level aim lands a few metres away.
    public static func velocity(along direction: Vec3) -> Vec3 { direction.normalized * 5.2 + Vec3(0, 2.2, 0) }
}

/// A throw in the thrower's own coordinates, with everything others need to place it in theirs.
public struct GadgetThrow: Codable, Equatable, Sendable {
    public struct Mark: Codable, Equatable, Sendable {
        public var player: PlayerID
        public var position: Vec3

        public init(player: PlayerID, position: Vec3) {
            self.player = player
            self.position = position
        }
    }

    public var id: UInt32
    public var gadget: GadgetID
    /// Host clock.
    public var at: TimeInterval
    public var origin: Vec3
    public var velocity: Vec3
    public var floor: Double
    /// The thrower's phone.
    public var thrower: Vec3
    /// The phones the thrower can locate.
    public var others: [Mark]

    public init(id: UInt32, gadget: GadgetID, at: TimeInterval, origin: Vec3, velocity: Vec3, floor: Double, thrower: Vec3, others: [Mark]) {
        self.id = id
        self.gadget = gadget
        self.at = at
        self.origin = origin
        self.velocity = velocity
        self.floor = floor
        self.thrower = thrower
        self.others = others
    }

    public var flight: GadgetFlight { GadgetFlight(origin: origin, velocity: velocity, floor: floor, duration: gadget.fuse) }

    var isPlausible: Bool {
        origin.isFinite && velocity.isFinite && floor.isFinite && thrower.isFinite && velocity.length < 12 && (origin - thrower).length < 1.5
            && others.count <= StrikeProtocol.maximumPlayers && others.allSatisfy { $0.position.isFinite }
    }

    /// The same throw as seen by another phone. Nil when the two phones do not know well enough where the other is.
    public func seen(by player: PlayerID, at position: Vec3, thrower mine: Vec3) -> GadgetThrow? {
        guard let mark = others.first(where: { $0.player == player }),
              let frame = SharedFrame(theirs: (thrower, mark.position), mine: (mine, position)) else { return nil }
        var copy = self
        copy.origin = frame.map(origin)
        copy.velocity = frame.turn(velocity)
        copy.floor = frame.map(Vec3(0, floor, 0)).y
        copy.thrower = mine
        copy.others = others.map { Mark(player: $0.player, position: frame.map($0.position)) }
        return copy
    }
}

/// Converts points between the coordinates of two phones.
///
/// Every phone has its own origin and heading, but all agree on which way is down. Two places known in both
/// systems, the two phones themselves, are therefore enough.
public struct SharedFrame: Sendable {
    private let sine: Double, cosine: Double
    private let from: Vec3, to: Vec3

    public init?(theirs: (Vec3, Vec3), mine: (Vec3, Vec3)) {
        let a = theirs.1 - theirs.0, b = mine.1 - mine.0
        let lengthA = (a.x * a.x + a.z * a.z).squareRoot(), lengthB = (b.x * b.x + b.z * b.z).squareRoot()
        // Too close for a direction, or the two disagree about how far apart they are.
        guard lengthA > 0.4, lengthB > 0.4, abs(lengthA - lengthB) < max(0.6, 0.35 * max(lengthA, lengthB)) else { return nil }
        let angle = atan2(b.x, b.z) - atan2(a.x, a.z)
        sine = sin(angle)
        cosine = cos(angle)
        from = (theirs.0 + theirs.1) * 0.5
        to = (mine.0 + mine.1) * 0.5
    }

    public func turn(_ v: Vec3) -> Vec3 { Vec3(v.x * cosine + v.z * sine, v.y, v.z * cosine - v.x * sine) }
    public func map(_ p: Vec3) -> Vec3 { turn(p - from) + to }
}

/// How far someone was from a blast, as measured by the thrower's phone.
public struct BlastReach: Codable, Equatable, Sendable {
    public var player: PlayerID
    public var distance: Double

    public init(player: PlayerID, distance: Double) {
        self.player = player
        self.distance = distance
    }
}

public struct SmokeCloud: Equatable, Sendable {
    public var center: Vec3
    public var startedAt: TimeInterval

    public init(center: Vec3, startedAt: TimeInterval) {
        self.center = center
        self.startedAt = startedAt
    }

    /// Whether it stands between two points.
    public func hides(_ target: Vec3, from eye: Vec3, now: TimeInterval) -> Bool {
        // Needs a moment to spread, and thins out at the end.
        guard now >= startedAt + 0.5, now < startedAt + GadgetID.smokeDuration - 1 else { return false }
        let way = target - eye, length = way.length
        guard length > 0.01 else { return false }
        let along = min(length, max(0, (center - eye).dot(way) / length))
        return (eye + way * (along / length) - center).length < GadgetID.smokeRadius
    }
}
