import Foundation

public enum GameMode: String, Codable, CaseIterable, Sendable {
    case freeForAll, teamDeathmatch, gunGame, lastPlayerStanding, duel
    /// Everyone together against the game, see `MatchConfig.operation`.
    case coop

    public var displayName: String {
        switch self {
        case .freeForAll: "FREE FOR ALL"
        case .teamDeathmatch: "TEAM DEATHMATCH"
        case .gunGame: "GUN GAME"
        case .lastPlayerStanding: "LAST PLAYER STANDING"
        case .duel: "DUEL"
        case .coop: "CO-OP"
        }
    }

    public var summary: String {
        switch self {
        case .freeForAll: "Everyone for themselves. First to the target wins."
        case .teamDeathmatch: "Two teams share one score. Work together."
        case .gunGame: "Every elimination hands you the next weapon. Finish them all to win."
        case .lastPlayerStanding: "One life each. The last one in play wins."
        case .duel: "Short rounds with one life each. Earn cash, buy better gear, win the most rounds."
        case .coop: "Together against zombies or on a mission. The game uses your real rooms."
        }
    }

    /// Whether players bring their own weapons.
    public var usesLoadouts: Bool { self != .gunGame && self != .duel }
    /// Whether the host's elimination target applies.
    public var usesScoreLimit: Bool { self == .freeForAll || self == .teamDeathmatch }

    /// Weapons of a gun game, in order. One elimination with each wins.
    public static let ladder: [WeaponID] = [.k9, .vx4, .triad, .breach, .atlas, .lynx, .wasp, .raptor, .magnus, .p12]

    public var isTeamBased: Bool { self == .teamDeathmatch }
    public var allowsRespawn: Bool { self != .lastPlayerStanding && self != .duel && self != .coop }
    /// Played against each other.
    public static let versus = allCases.filter { $0 != .coop }
}

public struct MatchConfig: Codable, Equatable, Sendable {
    public var mode: GameMode = .freeForAll
    public var duration: TimeInterval = 300
    /// Eliminations needed to win. Only used by modes with `usesScoreLimit`.
    public var scoreLimit = 15
    public var respawnDelay: TimeInterval = 5
    public var countdown: TimeInterval = 5
    public var friendlyFire = false
    public var maxHealth = 100
    public var spawnProtection: TimeInterval = 2
    /// Whether anything can be thrown.
    public var allowsGadgets = true
    // Duels only
    public var roundsToWin = 3
    public var roundDuration: TimeInterval = 90
    public var shopTime: TimeInterval = 15
    /// What to play together. Only used by `coop`.
    public var operation = OperationConfig(mode: .survival)
    /// The operation ends a co-op match, not the clock.
    static let operationLimit: TimeInterval = 4 * 3600
    /// How long the match runs without a pause.
    var runningTime: TimeInterval { mode == .duel ? roundDuration : mode == .coop ? Self.operationLimit : duration }

    public init(mode: GameMode = .freeForAll, duration: TimeInterval = 300, scoreLimit: Int = 15) {
        self.mode = mode
        self.duration = duration
        self.scoreLimit = scoreLimit
    }
}

/// All times are host-clock seconds.
public enum MatchPhase: Codable, Equatable, Sendable {
    case lobby
    /// Phones are finding each other in the room. Lists the players who can locate everyone else.
    case linking([PlayerID])
    /// Between the rounds of a duel.
    case shopping(until: TimeInterval)
    case countdown(startsAt: TimeInterval)
    case active(endsAt: TimeInterval)
    /// A round of a duel was won, or nobody won it.
    case roundOver(until: TimeInterval, winner: PlayerID?)
    case paused(remaining: TimeInterval)
    case ended

    public var isActive: Bool { if case .active = self { true } else { false } }
}

public struct PlayerStats: Codable, Equatable, Sendable {
    public var eliminations = 0
    public var deaths = 0
    public var assists = 0
    public var shotsFired = 0
    public var hits = 0
    public var damageDealt = 0
    public var damageReceived = 0
    /// Most eliminations without being eliminated.
    public var bestStreak = 0
    public var streak = 0

    public init() {}

    public var accuracy: Double { shotsFired > 0 ? Double(hits) / Double(shotsFired) : 0 }

    public var performanceScore: Double {
        Double(eliminations * 100 + assists * 50 - deaths * 25) + Double(damageDealt) * 0.5
    }
}

/// Public per-player state replicated to every client.
public struct PlayerState: Codable, Equatable, Identifiable, Sendable {
    public var id: PlayerID
    public var nickname: String
    public var accent: AccentColor
    public var team: Team
    public var loadout: Loadout
    public var health: Int
    public var isAlive = true
    public var respawnAt: TimeInterval?
    public var protectedUntil: TimeInterval = 0
    public var isConnected = true
    /// Left for good; no longer counts as a competitor.
    public var hasForfeited = false
    public var stats = PlayerStats()
    /// 0...1
    public var skillCharge = 0.0
    /// End of the skill in use; in the past otherwise.
    public var skillUntil: TimeInterval = 0
    /// Damage the shield still takes.
    public var shield = 0
    /// An opponent's jammer hides markers and radar until then.
    public var jammedUntil: TimeInterval = 0
    /// Things left to throw; the kind is part of the loadout.
    public var gadgets = 0
    // Duels only
    public var roundWins = 0
    public var cash = 0
    /// Damage the armour still takes.
    public var armor = 0
    /// Bought since the last round. Tapping one of them again gives it back.
    public var purchases: [ShopItem] = []
    public var isDoneShopping = false

    public init(entry: RosterEntry, health: Int) {
        id = entry.id
        nickname = entry.nickname
        accent = entry.accent
        team = entry.team
        loadout = entry.loadout
        isConnected = entry.isConnected
        self.health = health
    }

    public func isUsing(_ skill: SkillID, at time: TimeInterval) -> Bool { isAlive && loadout.skill == skill && time < skillUntil }
}

public enum MatchOutcome: Codable, Equatable, Sendable {
    case player(PlayerID)
    case team(Team)
    case draw
}

public struct MatchResult: Codable, Equatable, Sendable {
    public var mode: GameMode
    public var outcome: MatchOutcome
    /// Best first.
    public var ranking: [PlayerState]
    public var alphaScore: Int
    public var bravoScore: Int
    public var mvp: PlayerID?
    public var playedDuration: TimeInterval

    public func isVictory(for player: PlayerID) -> Bool {
        switch outcome {
        case .player(let id): id == player
        case .team(let team): ranking.first { $0.id == player }?.team == team
        case .draw: false
        }
    }
}

/// Something a player was best at.
public enum Award: String, CaseIterable, Sendable {
    case sharpshooter, heavyHitter, unstoppable, teamPlayer, survivor

    public var displayName: String {
        switch self {
        case .sharpshooter: "SHARPSHOOTER"
        case .heavyHitter: "HEAVY HITTER"
        case .unstoppable: "UNSTOPPABLE"
        case .teamPlayer: "TEAM PLAYER"
        case .survivor: "SURVIVOR"
        }
    }
}

extension MatchResult {
    /// Each award goes to one player who is alone at the top of it.
    public var awards: [(award: Award, player: PlayerID, detail: String)] {
        func best(_ award: Award, _ value: (PlayerStats) -> Double?, _ detail: (PlayerStats) -> String) -> (award: Award, player: PlayerID, detail: String)? {
            let ranked = ranking.filter { !$0.hasForfeited }.compactMap { p in value(p.stats).map { (player: p, value: $0) } }.sorted { $0.value > $1.value }
            guard let first = ranked.first, ranked.count < 2 || ranked[1].value < first.value else { return nil }
            return (award, first.player.id, detail(first.player.stats))
        }
        return [
            best(.sharpshooter, { $0.shotsFired >= 10 && $0.hits > 0 ? $0.accuracy : nil }, { "\(Int(($0.accuracy * 100).rounded()))% HIT" }),
            best(.heavyHitter, { $0.damageDealt > 0 ? Double($0.damageDealt) : nil }, { "\($0.damageDealt) DAMAGE" }),
            best(.unstoppable, { $0.bestStreak >= 2 ? Double($0.bestStreak) : nil }, { "\($0.bestStreak) IN A ROW" }),
            best(.teamPlayer, { $0.assists > 0 ? Double($0.assists) : nil }, { "\($0.assists) ASSIST\($0.assists == 1 ? "" : "S")" }),
            ranking.count > 2 ? best(.survivor, { -Double($0.deaths) }, { "OUT \($0.deaths) TIME\($0.deaths == 1 ? "" : "S")" }) : nil
        ].compactMap { $0 }
    }
}

public struct MatchSnapshot: Codable, Equatable, Sendable {
    public var revision: UInt32
    public var config: MatchConfig
    public var phase: MatchPhase
    public var players: [PlayerState]
    public var alphaScore: Int
    public var bravoScore: Int
    /// Counts from 1 in duels.
    public var round: Int
    public var result: MatchResult?

    public func player(_ id: PlayerID) -> PlayerState? { players.first { $0.id == id } }
    public var aliveCount: Int { players.filter { $0.isAlive && !$0.hasForfeited }.count }
}
