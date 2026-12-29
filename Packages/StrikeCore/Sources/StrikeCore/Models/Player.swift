import Foundation

/// In-match player slot (1...6).
public struct PlayerID: RawRepresentable, Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public init(_ value: UInt8) { rawValue = value }
    public static func < (a: PlayerID, b: PlayerID) -> Bool { a.rawValue < b.rawValue }
    public var description: String { "P\(rawValue)" }

    public init(from decoder: Decoder) throws {
        rawValue = try decoder.singleValueContainer().decode(UInt8.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

public enum Team: UInt8, Codable, CaseIterable, Sendable {
    case alpha = 1
    case bravo = 2

    public var displayName: String { self == .alpha ? "ALPHA" : "BRAVO" }
    public var opponent: Team { self == .alpha ? .bravo : .alpha }
}

public enum AccentColor: String, Codable, CaseIterable, Sendable {
    case amber, blue, green, violet, cyan, coral
}

public struct Loadout: Codable, Equatable, Sendable {
    public var primary: WeaponID
    public var secondary: WeaponID
    public var skill: SkillID
    public var gadget: GadgetID
    /// Keyed by weapon name, so it stays a plain dictionary on the wire.
    private var fittings: [String: Fitting] = [:]

    public init(primary: WeaponID = .vx4, secondary: WeaponID = .p12, skill: SkillID = .shield, gadget: GadgetID = .frag) {
        self.primary = primary
        self.secondary = secondary
        self.skill = skill
        self.gadget = gadget
    }

    public var weapons: [WeaponID] { primary == secondary ? [primary] : [primary, secondary] }

    /// The parts on a weapon. Kept for weapons that are not carried right now as well.
    public subscript(fitting id: WeaponID) -> Fitting {
        get { fittings[id.rawValue] ?? Fitting() }
        set { fittings[id.rawValue] = newValue.attachments.isEmpty ? nil : newValue }
    }

    /// Carried weapons with their parts applied.
    public func definition(of id: WeaponID, in catalog: WeaponCatalog = .standard) -> WeaponDefinition {
        catalog[id].fitted(with: fittings[id.rawValue])
    }

    func definitions(in catalog: WeaponCatalog) -> [WeaponID: WeaponDefinition] {
        Dictionary(uniqueKeysWithValues: weapons.map { ($0, definition(of: $0, in: catalog)) })
    }
}

public struct RosterEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: PlayerID
    public var nickname: String
    public var accent: AccentColor
    public var team: Team
    public var loadout: Loadout
    public var isReady: Bool
    public var isHost: Bool
    public var isConnected: Bool
    /// AR session of the player's phone in the current match.
    public var space: UUID?

    public init(id: PlayerID, nickname: String, accent: AccentColor, team: Team,
                loadout: Loadout, isReady: Bool = false, isHost: Bool = false, isConnected: Bool = true) {
        self.id = id
        self.nickname = nickname
        self.accent = accent
        self.team = team
        self.loadout = loadout
        self.isReady = isReady
        self.isHost = isHost
        self.isConnected = isConnected
    }
}

public enum Nickname {
    public static let maxLength = 14

    /// Trims, strips control characters and limits length; never returns an empty string.
    public static func sanitize(_ raw: String) -> String {
        let scalars = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "PLAYER" : String(cleaned.prefix(maxLength))
    }
}
