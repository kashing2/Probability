import Foundation
import StrikeCore

/// A room the player has scanned before. Holds the floor plan and ARKit's map of visual features, no pictures.
struct SavedSpace: Codable, Identifiable {
    var id = UUID()
    var savedAt = Date.now
    var map: SpaceMap
    var marks: [SpaceFeature]
    /// For finding the same place again. Archived `ARWorldMap`.
    var worldMap: Data

    var area: Double { map.freeArea }
}

/// Keeps scanned rooms on this phone only. They are never sent anywhere and stay out of backups.
enum SpaceStore {
    /// What the list needs to show.
    struct Entry: Codable, Identifiable, Equatable {
        var id: UUID
        var savedAt: Date
        var area: Double
    }

    private static let limit = 4

    private static var folder: URL? {
        guard let base = try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return nil }
        var folder = base.appendingPathComponent("Spaces", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
    }

    /// Newest first.
    static func entries() -> [Entry] {
        guard let file = folder?.appendingPathComponent("index.json"), let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// Returns false when there is no room on the phone.
    static func save(_ space: SavedSpace) async -> Bool {
        await Task.detached(priority: .utility) {
            guard let folder, let data = try? PropertyListEncoder().encode(space) else { return false }
            guard (try? data.write(to: folder.appendingPathComponent("\(space.id).space"), options: [.atomic, .completeFileProtection])) != nil else { return false }
            var list = [Entry(id: space.id, savedAt: space.savedAt, area: space.area)] + entries()
            for old in list.dropFirst(limit) { try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(old.id).space")) }
            list = Array(list.prefix(limit))
            return (try? JSONEncoder().encode(list).write(to: folder.appendingPathComponent("index.json"), options: .atomic)) != nil
        }.value
    }

    static func load(_ id: UUID) async -> SavedSpace? {
        await Task.detached(priority: .userInitiated) {
            guard let folder, let data = try? Data(contentsOf: folder.appendingPathComponent("\(id).space")) else { return nil }
            return try? PropertyListDecoder().decode(SavedSpace.self, from: data)
        }.value
    }

    static func delete(_ id: UUID) {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).space"))
        try? JSONEncoder().encode(entries().filter { $0.id != id }).write(to: folder.appendingPathComponent("index.json"), options: .atomic)
    }
}
