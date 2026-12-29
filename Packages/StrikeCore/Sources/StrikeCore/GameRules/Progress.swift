import Foundation

/// Coins are only ever earned by playing.
public enum CoinRule {
    /// Matches against bots pay a quarter, and only so much a day.
    public static let dailyBotLimit = 100

    /// What a finished match pays, line by line.
    public static func match(_ stats: PlayerStats, isVictory: Bool, duration: TimeInterval, isAgainstBots: Bool = false) -> [(title: String, coins: Int)] {
        // Leaving early or ending the match at once pays little.
        let share = min(1, max(0, duration) / 120)
        let lines = [("TOOK PART", Int((60 * share).rounded())), ("ELIMINATIONS", stats.eliminations * 15), ("ASSISTS", stats.assists * 8),
                     ("VICTORY", isVictory ? Int((75 * share).rounded()) : 0)]
        return lines.map { ($0.0, isAgainstBots ? $0.1 / 4 : $0.1) }.filter { $0.1 > 0 }
    }
}

/// What the player owns and has achieved. Stays on this phone and is never sent.
public struct PlayerProgress: Codable, Equatable, Sendable {
    public private(set) var coins = 0
    public private(set) var attachments: Set<AttachmentID> = []
    public private(set) var finishes: Set<WeaponFinish> = [.standard]
    public private(set) var finish: [String: WeaponFinish] = [:]
    /// Best score by raid and difficulty.
    public private(set) var bestScores: [String: Int] = [:]
    public private(set) var raidsCleared = 0
    public private(set) var raidExperience = 0
    /// Day number and coins earned from bots on it.
    private var botDay = 0
    private var botCoins = 0

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case coins, attachments, finishes, finish, bestScores, raidsCleared, raidExperience, botDay, botCoins
    }

    /// Missing values and parts of other versions fall back to the defaults, so progress survives updates.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T { (try? c.decodeIfPresent(T.self, forKey: key)) ?? fallback }
        coins = max(0, value(.coins, 0))
        attachments = Set(value(.attachments, [String]()).compactMap(AttachmentID.init(rawValue:)))
        finishes = Set(value(.finishes, [String]()).compactMap(WeaponFinish.init(rawValue:))).union([.standard])
        finish = value(.finish, [String: String]()).compactMapValues(WeaponFinish.init(rawValue:))
        bestScores = value(.bestScores, [:])
        raidsCleared = value(.raidsCleared, 0)
        raidExperience = value(.raidExperience, 0)
        botDay = value(.botDay, 0)
        botCoins = value(.botCoins, 0)
    }

    public static func decode(_ data: Data?) -> PlayerProgress {
        data.flatMap { try? JSONDecoder().decode(PlayerProgress.self, from: $0) } ?? PlayerProgress()
    }

    // MARK: Earning

    public mutating func earn(_ amount: Int) { coins += max(0, amount) }

    /// Returns what was credited; nothing more once the day's limit is reached.
    public mutating func earnFromBots(_ amount: Int, day: Int) -> Int {
        if day != botDay {
            botDay = day
            botCoins = 0
        }
        let credited = min(max(0, amount), max(0, CoinRule.dailyBotLimit - botCoins))
        botCoins += credited
        coins += credited
        return credited
    }

    // MARK: Buying

    public mutating func buy(_ attachment: AttachmentID) -> Bool {
        guard !attachments.contains(attachment), coins >= attachment.price else { return false }
        coins -= attachment.price
        attachments.insert(attachment)
        return true
    }

    public mutating func buy(_ finish: WeaponFinish) -> Bool {
        guard !finishes.contains(finish), coins >= finish.price else { return false }
        coins -= finish.price
        finishes.insert(finish)
        return true
    }

    public func finish(of weapon: WeaponID) -> WeaponFinish { finish[weapon.rawValue] ?? .standard }

    public mutating func setFinish(_ new: WeaponFinish, of weapon: WeaponID) {
        guard finishes.contains(new) else { return }
        finish[weapon.rawValue] = new == .standard ? nil : new
    }

    // MARK: Raids

    public func bestScore(_ map: RaidMap, _ difficulty: RaidDifficulty) -> Int? { bestScores[Self.key(map, difficulty)] }

    /// Books a finished raid and returns whether its score is a new best.
    public mutating func record(_ result: RaidResult) -> Bool {
        earn(result.coins)
        raidExperience += result.experience
        if result.isCleared { raidsCleared += 1 }
        let key = Self.key(result.map, result.difficulty)
        guard result.score > bestScores[key] ?? 0 else { return false }
        bestScores[key] = result.score
        return true
    }

    // MARK: Operations

    public func bestScore(_ config: OperationConfig) -> Int? { bestScores[Self.key(config)] }
    /// Longest survival, over all difficulties.
    public var bestWave: Int { bestScores["survival.wave"] ?? 0 }

    public mutating func record(_ result: OperationResult) -> Bool {
        earn(result.coins)
        raidExperience += result.experience
        if result.isCleared { raidsCleared += 1 }
        if result.config.mode.isSurvival { bestScores["survival.wave"] = max(bestWave, result.wavesCleared) }
        let key = Self.key(result.config)
        guard result.score > bestScores[key] ?? 0 else { return false }
        bestScores[key] = result.score
        return true
    }

    private static func key(_ config: OperationConfig) -> String { "\(config.mode.key).\(config.difficulty.rawValue)" }
    private static func key(_ map: RaidMap, _ difficulty: RaidDifficulty) -> String { "\(map.rawValue).\(difficulty.rawValue)" }
}
