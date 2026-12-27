import Foundation

public enum GameMode: String, Codable, CaseIterable, Sendable {
    case freeForAll, teamDeathmatch, lastPlayerStanding

    public var displayName: String {
        switch self {
        case .freeForAll: "FREE FOR ALL"
        case .teamDeathmatch: "TEAM DEATHMATCH"
        case .lastPlayerStanding: "LAST PLAYER STANDING"
        }
    }

    public var isTeamBased: Bool { self == .teamDeathmatch }
    public var allowsRespawn: Bool { self != .lastPlayerStanding }
}

public struct MatchConfig: Codable, Equatable, Sendable {
    public var mode: GameMode = .freeForAll
    public var duration: TimeInterval = 300
    /// Eliminations needed to win. Ignored by Last Player Standing.
    public var scoreLimit = 15
    public var respawnDelay: TimeInterval = 5
    public var countdown: TimeInterval = 5
    public var friendlyFire = false
    public var maxHealth = 100
    public var spawnProtection: TimeInterval = 2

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
    case countdown(startsAt: TimeInterval)
    case active(endsAt: TimeInterval)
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

    public init(entry: RosterEntry, health: Int) {
        id = entry.id
        nickname = entry.nickname
        accent = entry.accent
        team = entry.team
        loadout = entry.loadout
        isConnected = entry.isConnected
        self.health = health
    }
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

public struct MatchSnapshot: Codable, Equatable, Sendable {
    public var revision: UInt32
    public var config: MatchConfig
    public var phase: MatchPhase
    public var players: [PlayerState]
    public var alphaScore: Int
    public var bravoScore: Int
    public var result: MatchResult?

    public func player(_ id: PlayerID) -> PlayerState? { players.first { $0.id == id } }
    public var aliveCount: Int { players.filter { $0.isAlive && !$0.hasForfeited }.count }
}
