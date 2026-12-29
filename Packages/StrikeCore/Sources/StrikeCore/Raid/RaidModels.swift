import Foundation

public enum RaidDifficulty: String, Codable, CaseIterable, Sendable {
    case normal, hard, nightmare

    public var name: String { rawValue.uppercased() }
    var health: Double { self == .normal ? 1 : self == .hard ? 1.35 : 1.8 }
    var damage: Double { self == .normal ? 0.75 : self == .hard ? 1.1 : 1.5 }
    var count: Double { self == .normal ? 1 : self == .hard ? 1.25 : 1.5 }
    public var coins: Double { self == .normal ? 1 : self == .hard ? 1.5 : 2 }
    /// How many enemies may wind up an attack at the same time.
    var attackers: Int { self == .normal ? 2 : self == .hard ? 3 : 4 }
    /// Chance that an ordinary enemy arrives as a stronger one.
    var eliteChance: Double { self == .normal ? 0 : self == .hard ? 0.12 : 0.25 }
    /// Times the player gets up again.
    var secondWinds: Int { self == .nightmare ? 0 : 1 }
}

public enum RaidMap: String, Codable, CaseIterable, Sendable {
    case scrapyard, hive, endless

    public var name: String {
        switch self {
        case .scrapyard: "SCRAPYARD"
        case .hive: "THE HIVE"
        case .endless: "ENDLESS RIFT"
        }
    }

    public var summary: String {
        switch self {
        case .scrapyard: "Rogue machines pour out of the rifts. Six waves, then the Warden."
        case .hive: "Something is nesting in your room. Six waves, then the Broodmother."
        case .endless: "Waves without end, a boss every fifth. How far do you get?"
        }
    }

    public var boss: MonsterKind { self == .hive ? .broodmother : .warden }

    /// Nil when it never ends.
    public var waveCount: Int? { self == .endless ? nil : Self.waves(self).count }

    static func waves(_ map: RaidMap) -> [[(MonsterKind, Int)]] {
        switch map {
        case .scrapyard: [
            [(.drone, 7)],
            [(.drone, 6), (.crawler, 6)],
            [(.wisp, 7), (.drone, 6), (.mender, 1)],
            [(.brute, 2), (.crawler, 9)],
            [(.drone, 9), (.wisp, 6), (.mender, 2)],
            [(.brute, 3), (.drone, 6), (.wisp, 6), (.mender, 1)],
            [(.warden, 1)]
        ]
        case .hive: [
            [(.crawler, 9)],
            [(.spitter, 3), (.crawler, 8)],
            [(.wisp, 10), (.spitter, 4)],
            [(.crawler, 13), (.mender, 2)],
            [(.spitter, 6), (.wisp, 8)],
            [(.brute, 2), (.crawler, 9), (.spitter, 3), (.mender, 1)],
            [(.broodmother, 1)]
        ]
        case .endless: []
        }
    }
}

public enum MonsterKind: String, Codable, CaseIterable, Sendable {
    case drone, crawler, wisp, spitter, mender, brute, pylon, warden, broodmother

    public struct Traits: Sendable {
        public var name: String
        public var hint: String
        public var health: Double
        /// Metres.
        public var radius: Double
        /// Centre above the floor, or nil for a flying enemy.
        public var standing: Double?
        var speed: Double
        /// Preferred distance from the player.
        var distance: Double
        var attackEvery: TimeInterval
        var windUp: TimeInterval
        var coins: Int
        var score: Int
        /// Share of damage that gets through anywhere but the weak point.
        var armor = 1.0
        /// Weak point: forwards, upwards and its radius.
        public var weakPoint: (forward: Double, up: Double, radius: Double)?
    }

    public var traits: Traits {
        switch self {
        case .drone: Traits(name: "DRONE", hint: "Circles you and shoots. Its bolts can be shot down.", health: 50, radius: 0.19, speed: 1.1, distance: 2.6, attackEvery: 3.4, windUp: 0.8, coins: 1, score: 100)
        case .crawler: Traits(name: "CRAWLER", hint: "Scuttles up and leaps. Shoot it before it lands.", health: 40, radius: 0.2, standing: 0.17, speed: 1.3, distance: 1.6, attackEvery: 2.8, windUp: 0.55, coins: 1, score: 80)
        case .wisp: Traits(name: "WISP", hint: "Blows up. Pop it next to the others.", health: 18, radius: 0.13, speed: 1.05, distance: 0, attackEvery: 100, windUp: 1, coins: 1, score: 60)
        case .spitter: Traits(name: "SPITTER", hint: "Lobs acid in a high arc. Take one step aside.", health: 110, radius: 0.26, standing: 0.42, speed: 0.6, distance: 3.4, attackEvery: 4, windUp: 1, coins: 2, score: 150)
        case .mender: Traits(name: "MENDER", hint: "Repairs the others. Take it out first.", health: 70, radius: 0.18, speed: 0.9, distance: 3.8, attackEvery: 100, windUp: 1, coins: 2, score: 160)
        case .brute: Traits(name: "BRUTE", hint: "Heavily armoured. Hit the glowing core.", health: 300, radius: 0.38, standing: 0.72, speed: 0.5, distance: 2.5, attackEvery: 4.6, windUp: 1.3, coins: 4, score: 400, armor: 0.4, weakPoint: (0.3, 0.16, 0.13))
        case .pylon: Traits(name: "PYLON", hint: "Shields the boss while it stands.", health: 90, radius: 0.18, speed: 1.4, distance: 2.8, attackEvery: 100, windUp: 1, coins: 1, score: 100)
        case .warden: Traits(name: "THE WARDEN", hint: "Break the pylons, then hit the eye.", health: 2100, radius: 0.5, speed: 0.6, distance: 3.6, attackEvery: 2.6, windUp: 1.1, coins: 30, score: 3000, armor: 0.7, weakPoint: (0.42, 0, 0.2))
        case .broodmother: Traits(name: "BROODMOTHER", hint: "Break the pylons, then hit the glowing sac.", health: 2000, radius: 0.55, standing: 0.62, speed: 0.55, distance: 3.6, attackEvery: 2.6, windUp: 1.1, coins: 30, score: 3000, armor: 0.7, weakPoint: (0.3, 0.32, 0.22))
        }
    }

    public var isBoss: Bool { self == .warden || self == .broodmother }
}

enum MonsterAttack: Equatable, Sendable {
    case bolts(Int, fan: Double)
    case burst(Int)
    case globs(Int)
    case heavy
    case lunge
    case summon(MonsterKind, Int)
}

public struct Monster: Equatable, Identifiable, Sendable {
    public enum Activity: Equatable, Sendable {
        /// Coming out of a rift. Cannot be hit yet.
        case arriving
        case roaming
        case windingUp
        case lunging
        /// Bosses are vulnerable for a moment after attacking.
        case recovering
    }

    public let id: Int
    public let kind: MonsterKind
    public let isElite: Bool
    public let maxHealth: Double
    public internal(set) var health: Double
    /// Centre of the body.
    public internal(set) var position: Vec3
    public internal(set) var velocity = Vec3.zero
    /// Unit vector on the floor plane towards the player.
    public internal(set) var facing = Vec3(0, 0, 1)
    public internal(set) var activity = Activity.arriving
    public internal(set) var activitySince: TimeInterval = 0
    public internal(set) var activityUntil: TimeInterval = 0
    /// Another enemy this one is repairing.
    public internal(set) var repairs: Int?
    var angle: Double
    var drift: Double
    var height: Double
    var nextAttack: TimeInterval
    var attack: MonsterAttack?
    var attackCount = 0
    var bossPhase = 1

    public var fraction: Double { max(0, health / maxHealth) }
    public var radius: Double { kind.traits.radius * (isElite ? 1.25 : 1) }

    /// 0...1 through the current activity.
    public func progress(at time: TimeInterval) -> Double {
        activityUntil > activitySince ? min(1, max(0, (time - activitySince) / (activityUntil - activitySince))) : 1
    }

    public var weakPoint: (center: Vec3, radius: Double)? {
        guard let w = kind.traits.weakPoint else { return nil }
        let scale = isElite ? 1.25 : 1
        return (position + facing * (w.forward * scale) + Vec3(0, w.up * scale, 0), w.radius * scale)
    }
}

public struct RaidProjectile: Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable { case bolt, glob, heavy }

    public let id: Int
    public let kind: Kind
    public internal(set) var position: Vec3
    public internal(set) var velocity: Vec3
    let damage: Double
    var age: TimeInterval = 0
    var hasPassed = false

    public var radius: Double {
        switch kind {
        case .bolt: 0.07
        case .glob: 0.09
        case .heavy: 0.16
        }
    }

    /// Heavy shots have to be dodged.
    public var canBeShot: Bool { kind != .heavy }
    var gravity: Double { kind == .glob ? 2.2 : 0 }
}

/// Picked between waves. Lasts for the rest of the raid.
public enum Boon: String, Codable, CaseIterable, Sendable {
    case sharpRounds, criticalEye, blastRounds, arcRounds, vitality, leech, plating, slowField, quickCharge

    public static let maximumLevel = 3

    public var name: String {
        switch self {
        case .sharpRounds: "SHARP ROUNDS"
        case .criticalEye: "CRITICAL EYE"
        case .blastRounds: "BLAST ROUNDS"
        case .arcRounds: "ARC ROUNDS"
        case .vitality: "VITALITY"
        case .leech: "LEECH"
        case .plating: "PLATING"
        case .slowField: "SLOW FIELD"
        case .quickCharge: "QUICK CHARGE"
        }
    }

    public var summary: String {
        switch self {
        case .sharpRounds: "+20% damage"
        case .criticalEye: "+50% damage to weak points"
        case .blastRounds: "Eliminated enemies explode"
        case .arcRounds: "Every fifth hit jumps to two more enemies"
        case .vitality: "+25 maximum health, and heals as much"
        case .leech: "Every elimination heals 3"
        case .plating: "15% less damage taken"
        case .slowField: "Enemy shots fly 20% slower"
        case .quickCharge: "Skill charges 40% faster"
        }
    }
}

public enum RaidEvent: Equatable, Sendable {
    case waveStarted(Int, isBoss: Bool)
    case waveCleared(Int)
    /// The raid waits for `choose(_:)`.
    case boonsOffered([Boon])
    case arrived(id: Int, kind: MonsterKind, at: Vec3)
    case windUp(id: Int, kind: MonsterKind)
    case fired(RaidProjectile.Kind, from: Vec3)
    case hit(id: Int, at: Vec3, damage: Int, isWeakPoint: Bool)
    /// No damage: the boss is shielded.
    case blocked(id: Int, at: Vec3)
    case died(MonsterKind, at: Vec3, isElite: Bool, coins: Int)
    case explosion(at: Vec3, radius: Double)
    case arc(from: Vec3, to: Vec3)
    case projectileDestroyed(at: Vec3)
    /// Flew past the player without hitting.
    case nearMiss(from: Vec3)
    case bossPhase(Int)
    case playerHurt(amount: Int, from: Vec3)
    case shieldHeld(from: Vec3)
    case healed(Int)
    case secondWind
    case skillUsed(SkillID)
    case won
    case lost
}

public struct RaidResult: Equatable, Sendable {
    public var map: RaidMap
    public var difficulty: RaidDifficulty
    public var isCleared: Bool
    public var wavesCleared: Int
    public var kills: Int
    public var shots: Int
    public var hits: Int
    public var bestCombo: Int
    public var score: Int
    public var coins: Int
    public var duration: TimeInterval

    public var accuracy: Double { shots > 0 ? min(1, Double(hits) / Double(shots)) : 0 }
    public var experience: Int { kills * 8 + wavesCleared * 20 + (isCleared ? 200 : 0) }
}
