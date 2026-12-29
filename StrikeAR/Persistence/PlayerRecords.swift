import Foundation
import SwiftData
import StrikeCore

@Model
final class PlayerProfile {
    var nickname: String
    var accentRaw: String
    var primaryRaw: String
    var secondaryRaw: String
    var hasCompletedOnboarding: Bool
    // Defaults let stores written by earlier versions open.
    var skillRaw: String = "shield"
    var gadgetRaw: String = "frag"
    /// Attachments by weapon name, as JSON.
    var fittingsData: Data?
    /// Coins, purchases and raid records, as JSON.
    var progressData: Data?

    init(nickname: String = "PLAYER", accent: AccentColor = .amber, loadout: Loadout = Loadout()) {
        self.nickname = nickname
        accentRaw = accent.rawValue
        primaryRaw = loadout.primary.rawValue
        secondaryRaw = loadout.secondary.rawValue
        hasCompletedOnboarding = false
    }

    var accent: AccentColor {
        get { AccentColor(rawValue: accentRaw) ?? .amber }
        set { accentRaw = newValue.rawValue }
    }

    var loadout: Loadout {
        get {
            var loadout = Loadout(primary: WeaponID(rawValue: primaryRaw) ?? .vx4, secondary: WeaponID(rawValue: secondaryRaw) ?? .p12,
                                  skill: SkillID(rawValue: skillRaw) ?? .shield, gadget: GadgetID(rawValue: gadgetRaw) ?? .frag)
            let fittings = fittingsData.flatMap { try? JSONDecoder().decode([String: Fitting].self, from: $0) } ?? [:]
            for id in WeaponID.allCases { loadout[fitting: id] = fittings[id.rawValue] ?? Fitting() }
            return loadout
        }
        set {
            skillRaw = newValue.skill.rawValue
            gadgetRaw = newValue.gadget.rawValue
            let fittings = WeaponID.allCases.reduce(into: [String: Fitting]()) { $0[$1.rawValue] = newValue[fitting: $1] }
            fittingsData = try? JSONEncoder().encode(fittings.filter { !$0.value.attachments.isEmpty })
            primaryRaw = newValue.primary.rawValue
            secondaryRaw = newValue.secondary.rawValue
        }
    }
}

@Model
final class MatchRecord {
    var playedAt: Date
    var modeRaw: String
    var isVictory: Bool
    var eliminations: Int
    var deaths: Int
    var assists: Int
    var shotsFired: Int
    var hits: Int
    var damageDealt: Int
    var damageReceived: Int
    var duration: Double
    /// The default lets stores written by earlier versions open.
    var bestStreak: Int = 0

    init(result: MatchResult, stats: PlayerStats, isVictory: Bool, playedAt: Date = .now) {
        self.playedAt = playedAt
        modeRaw = result.mode.rawValue
        self.isVictory = isVictory
        eliminations = stats.eliminations
        deaths = stats.deaths
        assists = stats.assists
        shotsFired = stats.shotsFired
        hits = stats.hits
        damageDealt = stats.damageDealt
        damageReceived = stats.damageReceived
        duration = result.playedDuration
        bestStreak = stats.bestStreak
    }

    var mode: GameMode? { GameMode(rawValue: modeRaw) }
    var accuracy: Double { shotsFired > 0 ? Double(hits) / Double(shotsFired) : 0 }
    var experience: Int { CareerLevel.experience(eliminations: eliminations, assists: assists, hits: hits, isVictory: isVictory) }
}

struct CareerSummary {
    var matches = 0
    var wins = 0
    var eliminations = 0
    var deaths = 0
    var accuracy = 0.0
    var bestStreak = 0
    var experience = 0

    var level: CareerLevel { CareerLevel(experience: experience) }
}

@MainActor
final class PlayerStore {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    let profile: PlayerProfile

    init(inMemory: Bool = false) {
        let schema = Schema([PlayerProfile.self, MatchRecord.self])
        func make(_ inMemory: Bool) throws -> ModelContainer {
            try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)])
        }
        // An unreadable store must not stop the game; progress is then kept for this launch only.
        if let persistent = try? make(inMemory) {
            container = persistent
        } else {
            do { container = try make(true) } catch { fatalError("SwiftData schema is invalid: \(error)") }
        }
        if let existing = try? container.mainContext.fetch(FetchDescriptor<PlayerProfile>()).first {
            profile = existing
        } else {
            profile = PlayerProfile()
            container.mainContext.insert(profile)
        }
    }

    func save() { try? context.save() }

    func record(_ result: MatchResult, for player: PlayerID) {
        guard let state = result.ranking.first(where: { $0.id == player }) else { return }
        context.insert(MatchRecord(result: result, stats: state.stats, isVictory: result.isVictory(for: player)))
        save()
    }

    /// Newest first.
    func recentMatches(limit: Int = 30) -> [MatchRecord] {
        var request = FetchDescriptor<MatchRecord>(sortBy: [SortDescriptor(\.playedAt, order: .reverse)])
        request.fetchLimit = limit
        return (try? context.fetch(request)) ?? []
    }

    func career() -> CareerSummary {
        let records = (try? context.fetch(FetchDescriptor<MatchRecord>())) ?? []
        var summary = CareerSummary()
        var shots = 0, hits = 0
        for r in records {
            summary.matches += 1
            summary.wins += r.isVictory ? 1 : 0
            summary.eliminations += r.eliminations
            summary.deaths += r.deaths
            shots += r.shotsFired
            hits += r.hits
            summary.bestStreak = max(summary.bestStreak, r.bestStreak)
            summary.experience += r.experience
        }
        summary.experience += PlayerProgress.decode(profile.progressData).raidExperience
        summary.accuracy = shots > 0 ? Double(hits) / Double(shots) : 0
        return summary
    }
}
