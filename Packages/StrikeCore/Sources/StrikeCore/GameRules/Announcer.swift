import Foundation

/// Short messages about how the match is going, from one player's point of view.
public enum Announcement: Equatable, Sendable {
    case firstElimination
    /// Several within a few seconds.
    case multi(Int)
    /// Several without being eliminated.
    case streak(Int)
    case revenge
    case ownStreakEnded(Int)
    case tookLead
    case nextWeapon(WeaponID, step: Int)
    case enemyStreak(PlayerID, Int)
    case minuteLeft

    public func text(names: [PlayerID: String]) -> String {
        switch self {
        case .firstElimination: "FIRST ELIMINATION"
        case .multi(2): "DOUBLE"
        case .multi(3): "TRIPLE"
        case .multi(let n): "\(n) AT ONCE"
        case .streak(let n): n >= 7 ? "\(n) IN A ROW · LEGENDARY" : n >= 5 ? "\(n) IN A ROW · UNSTOPPABLE" : "\(n) IN A ROW"
        case .revenge: "REVENGE"
        case .ownStreakEnded(let n): "YOUR STREAK OF \(n) IS OVER"
        case .tookLead: "YOU TOOK THE LEAD"
        case .nextWeapon(let id, let step): "\(WeaponCatalog.standard[id].name) · \(step)/\(GameMode.ladder.count)"
        case .enemyStreak(let id, let n): "\(names[id] ?? "?") HAS \(n) IN A ROW"
        case .minuteLeft: "ONE MINUTE LEFT"
        }
    }
}

public struct Announcer: Sendable {
    public static let multiWindow: TimeInterval = 6
    private let me: PlayerID?
    private let mode: GameMode
    private var scores: [PlayerID: Int]
    private var streaks: [PlayerID: Int] = [:]
    private var isFirst: Bool
    private var multi = 0
    private var lastElimination: TimeInterval = -.infinity
    private var nemesis: PlayerID?
    private var lastRemaining: TimeInterval?

    /// The players' statistics matter when the match is already under way, as after a reconnect.
    public init(me: PlayerID?, mode: GameMode, players: [PlayerState]) {
        self.me = me
        self.mode = mode
        scores = Dictionary(uniqueKeysWithValues: players.map { ($0.id, $0.stats.eliminations) })
        streaks = Dictionary(uniqueKeysWithValues: players.map { ($0.id, $0.stats.streak) })
        isFirst = players.allSatisfy { $0.stats.eliminations == 0 }
    }

    /// Most important first. Friendly eliminations do not count.
    public mutating func elimination(shooter: PlayerID, target: PlayerID, isTeamKill: Bool, now: TimeInterval) -> [Announcement] {
        var result: [Announcement] = []
        let ended = streaks[target, default: 0]
        streaks[target] = 0
        if target == me {
            multi = 0
            nemesis = shooter
            if ended >= 3 { result.append(.ownStreakEnded(ended)) }
        }
        guard !isTeamKill else { return result }
        let othersBest = scores.filter { $0.key != shooter }.values.max() ?? 0
        let score = scores[shooter, default: 0] + 1, streak = streaks[shooter, default: 0] + 1
        scores[shooter] = score
        streaks[shooter] = streak
        defer { isFirst = false }
        guard shooter == me else {
            if streak == 3 || streak == 5 || streak == 7 { result.append(.enemyStreak(shooter, streak)) }
            return result
        }
        multi = now - lastElimination <= Self.multiWindow ? multi + 1 : 1
        lastElimination = now
        if mode == .gunGame, score < GameMode.ladder.count { result.append(.nextWeapon(GameMode.ladder[score], step: score + 1)) }
        if isFirst { result.append(.firstElimination) }
        if multi > 1 { result.append(.multi(multi)) }
        if streak >= 3 { result.append(.streak(streak)) }
        if nemesis == target {
            nemesis = nil
            result.append(.revenge)
        }
        if !isFirst, !mode.isTeamBased, score == othersBest + 1 { result.append(.tookLead) }
        return result
    }

    /// Call with the time left of a running match.
    public mutating func tick(remaining: TimeInterval) -> Announcement? {
        defer { lastRemaining = remaining }
        guard let last = lastRemaining, last > 60, remaining <= 60 else { return nil }
        return .minuteLeft
    }
}

/// Experience from finished matches. Purely for show; it never changes the game.
public struct CareerLevel: Equatable, Sendable {
    public let level: Int
    public let experience: Int
    /// 0...1 towards the next level.
    public let progress: Double
    public let toNextLevel: Int

    public init(experience: Int) {
        let xp = max(0, experience)
        var level = 1
        while xp >= Self.threshold(level + 1) { level += 1 }
        let floor = Self.threshold(level), ceiling = Self.threshold(level + 1)
        self.level = level
        self.experience = xp
        progress = Double(xp - floor) / Double(ceiling - floor)
        toNextLevel = ceiling - xp
    }

    /// Experience needed to reach a level: 500, 1500, 3000, 5000…
    static func threshold(_ level: Int) -> Int { 250 * (level - 1) * level }

    public static func experience(eliminations: Int, assists: Int, hits: Int, isVictory: Bool) -> Int {
        100 + eliminations * 100 + assists * 50 + hits * 5 + (isVictory ? 250 : 0)
    }

    public var title: String {
        switch level {
        case ..<3: "RECRUIT"
        case ..<6: "SCOUT"
        case ..<10: "OPERATOR"
        case ..<15: "SPECIALIST"
        case ..<20: "VETERAN"
        case ..<30: "ELITE"
        default: "LEGEND"
        }
    }
}

/// Why this phone's shots did or did not count. Kept for one match and never sent.
public struct ShotLog: Equatable, Sendable {
    public private(set) var fired = 0
    public private(set) var onTarget = 0
    public private(set) var missed = 0
    public private(set) var head = 0
    public private(set) var unidentified = 0
    public private(set) var overlapping = 0
    public private(set) var obstructed = 0
    public private(set) var untracked = 0

    public init() {}

    public mutating func add(_ resolution: ShotResolution) {
        fired += 1
        switch resolution {
        case .hit: onTarget += 1
        case .miss: missed += 1
        case .headArea: head += 1
        case .unidentifiedTarget: unidentified += 1
        case .ambiguousTarget: overlapping += 1
        case .obstructed: obstructed += 1
        case .trackingUnavailable: untracked += 1
        }
    }

    /// Reasons that occurred, most frequent first.
    public var reasons: [(title: String, count: Int)] {
        [("BESIDE THE BODY", missed), ("HEAD", head), ("NOT IDENTIFIED", unidentified), ("TARGETS OVERLAP", overlapping),
         ("OBSTRUCTED", obstructed), ("NO TRACKING", untracked)].filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
    }
}
