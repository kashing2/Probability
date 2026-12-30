import Foundation

/// Modes that take place in the scanned room, alone or together.
public enum OperationMode: Equatable, Hashable, Codable, Sendable {
    case survival
    case mission(MissionKind)

    public var name: String {
        switch self {
        case .survival: "ZOMBIE APOCALYPSE"
        case .mission(let kind): kind.name
        }
    }

    public var isSurvival: Bool { self == .survival }

    /// Key for best scores.
    public var key: String {
        switch self {
        case .survival: "survival"
        case .mission(let kind): "mission.\(kind.rawValue)"
        }
    }
}

public enum MissionKind: String, Codable, CaseIterable, Sendable {
    case rescue, eliminate, intel, evacuate, stealth, defend, salvage, campaign

    public var name: String {
        switch self {
        case .rescue: "HOSTAGE RESCUE"
        case .eliminate: "SEARCH AND DESTROY"
        case .intel: "INTEL RECOVERY"
        case .evacuate: "TIMED EVACUATION"
        case .stealth: "SILENT ENTRY"
        case .defend: "HOLD THE LINE"
        case .salvage: "SALVAGE RUN"
        case .campaign: "FULL OPERATION"
        }
    }

    public var summary: String {
        switch self {
        case .rescue: "Free the hostage and bring them out alive."
        case .eliminate: "Take out every hostile and their commander."
        case .intel: "Find the classified files, then get out."
        case .evacuate: "Shut down the beacons and leave before time runs out."
        case .stealth: "Copy the data without raising the alarm. Quiet weapons help."
        case .defend: "Start the uplink and hold the area until it is through."
        case .salvage: "Collect the supply crates before the patrols close in."
        case .campaign: "Three objectives in a row, a new plan every time."
        }
    }
}

public struct OperationConfig: Codable, Equatable, Hashable, Sendable {
    public static let maximumTeam = 4

    public var mode: OperationMode
    public var difficulty: RaidDifficulty

    public init(mode: OperationMode, difficulty: RaidDifficulty = .normal) {
        self.mode = mode
        self.difficulty = difficulty
    }
}

// MARK: - Foes

public enum FoeKind: String, Codable, CaseIterable, Sendable {
    case shambler, mourner, sprinter, crawler, bloater, screamer, riot, goliath, matriarch
    case vanta, marksman, vanguard

    public struct Traits: Sendable {
        public var name: String
        public var hint: String
        /// File of the 3D model.
        public var model: String
        public var health: Double
        /// Metres, standing.
        public var height: Double
        /// Half the width of the body.
        public var radius: Double
        public var speed: Double
        /// From body to body.
        var reach: Double
        var damage: Double
        var windUp: TimeInterval
        var attackEvery: TimeInterval
        var score: Int
        var coins: Int
        /// Share of damage that gets through the front of the torso, and through the head.
        var armor = 1.0
        var headArmor = 1.0
        /// What a wave pays for one.
        var cost: Int
        var fromWave: Int
    }

    public var traits: Traits {
        switch self {
        case .shambler: Traits(name: "SHAMBLER", hint: "Slow, but never alone. Aim for the head.", model: "shambler", health: 85, height: 1.72, radius: 0.2, speed: 0.55, reach: 1.3, damage: 12, windUp: 0.65, attackEvery: 1.6, score: 60, coins: 1, cost: 1, fromWave: 1)
        case .mourner: Traits(name: "MOURNER", hint: "Lurches forward in bursts.", model: "mourner", health: 65, height: 1.62, radius: 0.18, speed: 0.72, reach: 1.3, damage: 10, windUp: 0.55, attackEvery: 1.4, score: 70, coins: 1, cost: 1, fromWave: 1)
        case .sprinter: Traits(name: "SPRINTER", hint: "Runs in a zigzag. Hit it before it arrives.", model: "sprinter", health: 60, height: 1.7, radius: 0.19, speed: 1.9, reach: 1.35, damage: 9, windUp: 0.4, attackEvery: 1.1, score: 110, coins: 1, cost: 2, fromWave: 2)
        case .crawler: Traits(name: "CRAWLER", hint: "Low and easy to miss behind furniture.", model: "shambler", health: 45, height: 0.45, radius: 0.24, speed: 0.6, reach: 1.2, damage: 9, windUp: 0.5, attackEvery: 1.4, score: 80, coins: 1, cost: 1, fromWave: 3)
        case .bloater: Traits(name: "BLOATER", hint: "Bursts into poison. Shoot it next to the others.", model: "bloater", health: 190, height: 1.72, radius: 0.32, speed: 0.42, reach: 1.4, damage: 15, windUp: 0.9, attackEvery: 4, score: 180, coins: 2, cost: 4, fromWave: 4)
        case .screamer: Traits(name: "SCREAMER", hint: "Her scream drives the others mad. Silence her first.", model: "screamer", health: 80, height: 1.8, radius: 0.18, speed: 0.8, reach: 1.3, damage: 9, windUp: 1.2, attackEvery: 9, score: 200, coins: 2, cost: 4, fromWave: 5)
        case .riot: Traits(name: "RIOT OFFICER", hint: "Armoured front. Aim for the legs or get behind it.", model: "riot", health: 210, height: 1.8, radius: 0.25, speed: 0.6, reach: 1.4, damage: 18, windUp: 0.7, attackEvery: 1.8, score: 240, coins: 3, armor: 0.3, headArmor: 0.45, cost: 5, fromWave: 6)
        case .goliath: Traits(name: "GOLIATH", hint: "Step aside when it charges. Hit the growth in its chest.", model: "goliath", health: 1700, height: 2.15, radius: 0.42, speed: 0.65, reach: 1.8, damage: 32, windUp: 1.1, attackEvery: 2.6, score: 2500, coins: 25, armor: 0.55, cost: 0, fromWave: 5)
        case .matriarch: Traits(name: "THE MATRIARCH", hint: "Disappears and comes back from somewhere else. Watch the doors.", model: "matriarch", health: 1450, height: 2.05, radius: 0.24, speed: 0.95, reach: 1.8, damage: 24, windUp: 0.8, attackEvery: 2.4, score: 2500, coins: 25, armor: 0.7, cost: 0, fromWave: 10)
        case .vanta: Traits(name: "VANTA TROOPER", hint: "Moves from cover to cover.", model: "vanta", health: 95, height: 1.8, radius: 0.22, speed: 1.05, reach: 0, damage: 7, windUp: 0.55, attackEvery: 2.4, score: 140, coins: 2, armor: 0.8, cost: 2, fromWave: 1)
        case .marksman: Traits(name: "MARKSMAN", hint: "The red line shows where the shot will go.", model: "vanta", health: 75, height: 1.8, radius: 0.22, speed: 0.9, reach: 0, damage: 26, windUp: 1.5, attackEvery: 4.5, score: 200, coins: 2, cost: 3, fromWave: 1)
        case .vanguard: Traits(name: "VANGUARD", hint: "Heavy plates in front. Flank it or aim for the head.", model: "vanguard", health: 260, height: 1.86, radius: 0.27, speed: 0.7, reach: 0, damage: 8, windUp: 0.8, attackEvery: 2.8, score: 350, coins: 4, armor: 0.4, headArmor: 0.7, cost: 5, fromWave: 1)
        }
    }

    public var isBoss: Bool { self == .goliath || self == .matriarch }
    public var isInfected: Bool { !isSoldier }
    public var isSoldier: Bool { self == .vanta || self == .marksman || self == .vanguard }
}

public struct Foe: Equatable, Codable, Identifiable, Sendable {
    public enum Activity: String, Codable, Sendable {
        /// Climbing in or rising from the floor. Cannot be hit during the first moments.
        case arriving
        case idle, walking
        /// About to strike, throw or shoot. The warning before every attack.
        case windingUp
        case striking
        case screaming
        case charging
        case stunned
        /// Crouched behind something.
        case hiding
        case shooting
        /// The Matriarch between two places.
        case vanished
        case dead
    }

    /// How much a soldier knows.
    public enum Awareness: String, Codable, Sendable { case calm, curious, searching, fighting }

    public let id: Int
    public let kind: FoeKind
    public internal(set) var isElite = false
    public internal(set) var health: Double
    public internal(set) var maxHealth: Double
    /// On the floor between the feet.
    public internal(set) var position: Vec3
    /// Radians, 0 = -Z.
    public internal(set) var yaw: Double
    public internal(set) var activity = Activity.arriving
    public internal(set) var since: TimeInterval = 0
    public internal(set) var until: TimeInterval = 0
    /// Metres walked, which drives the legs.
    public internal(set) var stride = 0.0
    /// Metres per second right now.
    public internal(set) var pace = 0.0
    /// On all fours, from the start or after losing the legs.
    public internal(set) var isCrawling = false
    public internal(set) var isFrenzied = false
    public internal(set) var awareness = Awareness.calm
    /// Direction a weapon points: up is positive.
    public internal(set) var aimPitch = 0.0
    /// Where the last hit came from, for the reaction.
    public internal(set) var hitYaw = 0.0
    public internal(set) var hitAt: TimeInterval = -9
    public internal(set) var hitZone = Zone.body
    /// Counts attacks, so animations can alternate.
    public internal(set) var attacks = 0
    /// Seen by the team, or marked. Until when the map shows it.
    public internal(set) var spottedUntil: TimeInterval = -1

    /// What it is winding up for, so it can be told from the way it moves.
    public internal(set) var attack = Attack.swing

    public enum Attack: String, Codable, Sendable { case swing, throwing, charge }
    public enum Zone: String, Codable, Sendable { case head, body, legs, weakPoint }

    public var isAlive: Bool { activity != .dead }
    public var isPresent: Bool { activity != .dead && activity != .vanished }
    public var fraction: Double { max(0, min(1, health / max(1, maxHealth))) }
    public var facing: Vec3 { Vec3(heading: yaw) }
    var scale: Double { isElite ? 1.12 : 1 }

    /// 0...1 through the current activity.
    public func progress(at time: TimeInterval) -> Double { until > since ? min(1, max(0, (time - since) / (until - since))) : 1 }

    public var headHeight: Double {
        let height = kind.traits.height * scale
        if isCrawling { return 0.36 }
        if activity == .hiding { return height * 0.56 }
        return height * (kind.isInfected ? 0.88 : 0.92)
    }

    /// Middle of the head. The infected lean forward.
    public var head: Vec3 { position + facing * (isCrawling ? 0.42 : kind.isSoldier ? 0.04 : 0.14) + Vec3(0, headHeight, 0) }
    /// Middle of the torso, for effects and markers.
    public var chest: Vec3 { position + Vec3(0, isCrawling ? 0.24 : headHeight * 0.72, 0) }

    /// Only bosses have one.
    public var weakPoint: (center: Vec3, radius: Double)? {
        guard kind.isBoss, isPresent else { return nil }
        return (position + facing * 0.3 + Vec3(0, kind.traits.height * (kind == .goliath ? 0.70 : 0.62), 0), 0.15)
    }
}

/// Something in the air that hurts players.
public struct FoeShot: Equatable, Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case round, heavyRound
        /// Poison, in an arc.
        case spit
        /// Thrown by the Goliath.
        case debris
    }

    public let id: Int
    public let kind: Kind
    public internal(set) var position: Vec3
    public internal(set) var velocity: Vec3
    var damage: Double
    var age: TimeInterval = 0
    var hasPassed = false

    /// Rounds are too fast to shoot down.
    public var canBeShot: Bool { kind == .spit || kind == .debris }
    public var radius: Double { kind == .debris ? 0.16 : kind == .spit ? 0.1 : 0.04 }
    var gravity: Double { kind == .spit || kind == .debris ? 3.2 : 0 }
}

// MARK: - Things in the room

public struct Supply: Equatable, Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case ammo, medkit, armor, grenade, stimulant, coins

        public var name: String {
            switch self {
            case .ammo: "AMMUNITION"
            case .medkit: "MEDKIT"
            case .armor: "ARMOUR PLATES"
            case .grenade: "GRENADE"
            case .stimulant: "STIMULANT"
            case .coins: "SUPPLY CREDITS"
            }
        }

        public var effect: String {
            switch self {
            case .ammo: "All weapons refilled"
            case .medkit: "+45 health"
            case .armor: "+40 armour"
            case .grenade: "+1 throwable"
            case .stimulant: "Double damage for 10 seconds"
            case .coins: "+10 coins"
            }
        }
    }

    public let id: Int
    public let kind: Kind
    public let position: Vec3
    let expiresAt: TimeInterval
}

/// A cloud of poison or thick smoke.
public struct Hazard: Equatable, Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case poison, smoke }

    public let id: Int
    public let kind: Kind
    public let center: Vec3
    public let radius: Double
    public let since: TimeInterval
    public let until: TimeInterval
}

/// Something surprising that happens between or during waves.
public struct Incident: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case blackout, stampede, leak, airdrop

        public var name: String {
            switch self {
            case .blackout: "BLACKOUT"
            case .stampede: "STAMPEDE"
            case .leak: "GAS LEAK"
            case .airdrop: "SUPPLY DROP"
            }
        }

        public var advice: String {
            switch self {
            case .blackout: "Only your lamp works. Listen."
            case .stampede: "They all come from one side."
            case .leak: "Keep out of the green cloud."
            case .airdrop: "Extra supplies are marked on your map."
            }
        }
    }

    public var kind: Kind
    public var since: TimeInterval
    public var until: TimeInterval
}

// MARK: - Players

public struct Operative: Equatable, Codable, Identifiable, Sendable {
    public enum Condition: String, Codable, Sendable {
        case up
        /// On the ground, waiting for help.
        case down
        /// Nobody came in time. Back with the next wave or stage.
        case out
    }

    public let id: PlayerID
    public internal(set) var name: String
    public internal(set) var skill: SkillID
    /// The phone.
    public internal(set) var position: Vec3
    public internal(set) var yaw = 0.0
    public internal(set) var pitch = 0.0
    public internal(set) var condition = Condition.up
    public internal(set) var health = 100.0
    public internal(set) var armor = 0.0
    public internal(set) var shield = 0.0
    public internal(set) var skillCharge = 0.5
    public internal(set) var skillUntil: TimeInterval = 0
    public internal(set) var stimulatedUntil: TimeInterval = 0
    /// When a downed player is lost, or a lone one gets up again.
    public internal(set) var downUntil: TimeInterval = 0
    public internal(set) var revival = 0.0
    public internal(set) var secondWinds = 0
    public internal(set) var boons: [Boon: Int] = [:]
    public internal(set) var offer: [Boon] = []
    public internal(set) var kills = 0
    public internal(set) var revives = 0
    public internal(set) var score = 0
    public internal(set) var coins = 0
    public internal(set) var shots = 0
    public internal(set) var hits = 0
    /// What the action button would do here.
    public internal(set) var interaction: Interaction?
    /// Phone lost its place in the room. Nothing attacks until it is back.
    public internal(set) var isLost = false

    public func level(_ boon: Boon) -> Int { boons[boon] ?? 0 }
    public var maximumHealth: Double { 100 + 25 * Double(level(.vitality)) }
}

public struct Interaction: Equatable, Codable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case revive, objective, free, take

        public var name: String {
            switch self {
            case .revive: "REVIVE"
            case .objective: "HOLD TO START"
            case .free: "FREE HOSTAGE"
            case .take: "TAKE"
            }
        }
    }

    public var kind: Kind
    public var title: String
    public var target: Int
    /// 0...1 while the button is held.
    public var progress: Double
}

// MARK: - Missions

public struct Objective: Equatable, Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case files, terminal, crate, beacon, uplink, hostage, commander, hostiles, extraction
    }

    public let id: Int
    public let kind: Kind
    /// Nil when it is not one place.
    public internal(set) var position: Vec3?
    public internal(set) var isDone = false
    /// 0...1 of an uplink or an interaction left half done.
    public internal(set) var progress = 0.0
    public internal(set) var radius = 1.0
}

public struct Hostage: Equatable, Codable, Sendable {
    public internal(set) var position: Vec3
    public internal(set) var yaw: Double
    public internal(set) var health = 100.0
    public internal(set) var isFree = false
    public internal(set) var stride = 0.0
    public internal(set) var pace = 0.0
    public internal(set) var follows: PlayerID?
    public internal(set) var hitAt: TimeInterval = -9
    public var isAlive: Bool { health > 0 }
}

public struct MissionState: Equatable, Codable, Sendable {
    public internal(set) var stage = 0
    public internal(set) var stageCount: Int
    public internal(set) var title: String
    public internal(set) var detail: String
    public internal(set) var objectives: [Objective] = []
    public internal(set) var hostage: Hostage?
    /// Session time at which the mission fails.
    public internal(set) var deadline: TimeInterval?
    public internal(set) var isAlarmed = false
    /// Nobody has noticed anything so far.
    public internal(set) var isSilent = true

    public var doneCount: Int { objectives.count { $0.isDone } }
}

// MARK: - State

/// Everything that is drawn and sent to the other phones.
public struct OperationState: Equatable, Codable, Sendable {
    public enum Phase: Equatable, Codable, Sendable {
        case ready
        case fighting
        /// Between two waves.
        case breather(until: TimeInterval)
        case won
        case lost(Defeat)
    }

    public enum Defeat: String, Codable, Sendable {
        case teamDown, timeUp, hostageLost, ended

        public var text: String {
            switch self {
            case .teamDown: "THE TEAM IS DOWN"
            case .timeUp: "TIME IS UP"
            case .hostageLost: "THE HOSTAGE DID NOT MAKE IT"
            case .ended: "YOU ENDED IT"
            }
        }
    }

    public internal(set) var config: OperationConfig
    public internal(set) var phase = Phase.ready
    public internal(set) var time: TimeInterval = 0
    public internal(set) var wave = 0
    /// Foes still to beat in this wave.
    public internal(set) var remaining = 0
    public internal(set) var operatives: [Operative] = []
    public internal(set) var foes: [Foe] = []
    public internal(set) var shots: [FoeShot] = []
    public internal(set) var supplies: [Supply] = []
    public internal(set) var hazards: [Hazard] = []
    public internal(set) var incident: Incident?
    public internal(set) var mission: MissionState?
    public internal(set) var marks: [TeamMark] = []

    public var isOver: Bool {
        switch phase {
        case .won, .lost: true
        default: false
        }
    }

    public func operative(_ id: PlayerID) -> Operative? { operatives.first { $0.id == id } }
    public var boss: Foe? { foes.first { $0.kind.isBoss && $0.isAlive } }
    public func isIncident(_ kind: Incident.Kind) -> Bool { incident.map { $0.kind == kind && time < $0.until } ?? false }
}

/// A place a player points out to the others.
public struct TeamMark: Equatable, Codable, Identifiable, Sendable {
    public let id: Int
    public let by: PlayerID
    public let position: Vec3
    public let isDanger: Bool
    public let until: TimeInterval
}

public enum OperationEvent: Equatable, Codable, Sendable {
    case waveStarted(Int, boss: FoeKind?)
    case waveCleared(Int)
    case incident(Incident.Kind)
    case arrived(id: Int, kind: FoeKind, at: Vec3)
    /// Climbing in through a real door or window.
    case breach(at: Vec3, facing: Vec3, isWindow: Bool)
    case growl(kind: FoeKind, at: Vec3)
    case windUp(id: Int, kind: FoeKind, at: Vec3)
    case scream(at: Vec3)
    case swing(at: Vec3)
    case slam(at: Vec3, radius: Double)
    case gunshot(from: Vec3, heavy: Bool)
    case spat(from: Vec3)
    case hit(id: Int, at: Vec3, damage: Int, zone: Foe.Zone, by: PlayerID, isArmored: Bool)
    /// Lost its legs and keeps crawling.
    case crippled(id: Int, at: Vec3)
    case died(id: Int, kind: FoeKind, at: Vec3, by: PlayerID?, isHeadshot: Bool)
    case explosion(at: Vec3, radius: Double)
    case arc(from: Vec3, to: Vec3)
    case burst(at: Vec3)
    /// A shot of the enemy ends at a real surface.
    case impact(at: Vec3)
    case shotDestroyed(at: Vec3)
    case nearMiss(PlayerID, from: Vec3)
    case hurt(PlayerID, amount: Int, from: Vec3)
    case shieldHeld(PlayerID, from: Vec3)
    case poisoned(PlayerID)
    case healed(PlayerID, Int)
    case down(PlayerID)
    case revived(PlayerID, by: PlayerID?)
    case out(PlayerID)
    case taken(PlayerID, Supply.Kind)
    case skillUsed(PlayerID, SkillID)
    case boonsOffered
    case thrown(GadgetID, by: PlayerID, origin: Vec3, velocity: Vec3)
    case gadget(GadgetID, at: Vec3)
    case spotted(id: Int, at: Vec3)
    case alarm
    case stageStarted(title: String, detail: String)
    case objectiveDone(Objective.Kind, at: Vec3)
    case hostageFreed
    case hostageHurt
    case marked(by: PlayerID, at: Vec3, isDanger: Bool)
    case won
    case lost(OperationState.Defeat)
}

public struct OperationResult: Codable, Equatable, Sendable {
    public var config: OperationConfig
    public var isCleared: Bool
    public var wavesCleared: Int
    public var kills: Int
    public var shots: Int
    public var hits: Int
    public var revives: Int
    public var score: Int
    public var coins: Int
    public var duration: TimeInterval
    public var isSilent: Bool

    public var accuracy: Double { shots > 0 ? min(1, Double(hits) / Double(shots)) : 0 }
    public var experience: Int { kills * 8 + wavesCleared * 25 + revives * 30 + (isCleared ? 250 : 0) + (isCleared && isSilent ? 150 : 0) }
}
