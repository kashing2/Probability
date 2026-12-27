#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Identifies one printed set of player cards, so cards from another group never match.
public struct MarkerSetID: RawRepresentable, Codable, Hashable, Sendable {
    public let rawValue: String

    public init?(rawValue: String) {
        guard rawValue.count == Self.length, rawValue.allSatisfy({ RoomCode.alphabet.contains($0) }) else { return nil }
        self.rawValue = rawValue
    }

    private init(unchecked: String) { rawValue = unchecked }

    static let length = 5

    public static func random() -> MarkerSetID {
        MarkerSetID(unchecked: String((0..<length).map { _ in RoomCode.alphabet.randomElement() ?? "A" }))
    }
}

public enum MarkerSide: String, Codable, CaseIterable, Sendable {
    case front = "F"
    case back = "B"
    public var displayName: String { self == .front ? "FRONT" : "BACK" }
}

/// Contents of a player's QR card: `SAR1` + set + player + side + check character.
/// Upper-case alphanumeric only, which keeps the QR code at version 1 with large modules.
public struct MarkerPayload: Equatable, Sendable {
    public var set: MarkerSetID
    public var player: PlayerID
    public var side: MarkerSide

    public init(set: MarkerSetID, player: PlayerID, side: MarkerSide) {
        self.set = set
        self.player = player
        self.side = side
    }

    private static let prefix = "SAR1"

    public var string: String {
        let body = Self.prefix + set.rawValue + String(player.rawValue) + side.rawValue
        return body + String(Self.checkCharacter(for: body))
    }

    public init?(string: String) {
        let characters = Array(string)
        guard characters.count == 12, string.hasPrefix(Self.prefix),
              characters[11] == Self.checkCharacter(for: String(characters[0..<11])),
              let set = MarkerSetID(rawValue: String(characters[4..<9])),
              let number = UInt8(String(characters[9])), (1...UInt8(StrikeProtocol.maximumPlayers)).contains(number),
              let side = MarkerSide(rawValue: String(characters[10])) else { return nil }
        self.init(set: set, player: PlayerID(number), side: side)
    }

    private static func checkCharacter(for body: String) -> Character {
        var sum = 7
        for byte in body.utf8 { sum = (sum * 31 + Int(byte)) % 32_749 }
        return RoomCode.alphabet[sum % RoomCode.alphabet.count]
    }
}

public struct MarkerObservation: Equatable, Sendable {
    public var payload: MarkerPayload
    /// Tracking space.
    public var bounds: CGRect
    public var confidence: Double

    public init(payload: MarkerPayload, bounds: CGRect, confidence: Double) {
        self.payload = payload
        self.bounds = bounds
        self.confidence = confidence
    }
}
