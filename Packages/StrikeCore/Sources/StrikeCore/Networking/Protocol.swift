import Foundation

public enum StrikeProtocol {
    /// Bump on any incompatible wire change.
    public static let version: UInt8 = 1
    public static let bonjourType = "_strikear._tcp"
    public static let maximumFrameSize = 64 * 1024
    public static let maximumPlayers = 6
    public static let heartbeatInterval: TimeInterval = 1
    public static let connectionTimeout: TimeInterval = 6
    public static let snapshotInterval: TimeInterval = 0.5
}

public struct JoinRequest: Codable, Equatable, Sendable {
    public var nickname: String
    public var accent: AccentColor
    public var loadout: Loadout
    public var roomCode: String
    /// Present when reclaiming a slot after a dropped connection.
    public var resumeToken: String?

    public init(nickname: String, accent: AccentColor, loadout: Loadout, roomCode: String, resumeToken: String? = nil) {
        self.nickname = nickname
        self.accent = accent
        self.loadout = loadout
        self.roomCode = roomCode
        self.resumeToken = resumeToken
    }
}

public struct Welcome: Codable, Equatable, Sendable {
    public var playerID: PlayerID
    public var resumeToken: String
    public var matchID: UInt32
    public var lobby: LobbyState
    public var snapshot: MatchSnapshot?
}

public enum JoinRejection: String, Codable, Error, Sendable {
    case incompatibleVersion, wrongRoomCode, roomFull, matchInProgress, kicked, malformed
}

public struct LobbyState: Codable, Equatable, Sendable {
    public var roomName: String
    public var config: MatchConfig
    public var roster: [RosterEntry]
    /// Identifies the current set of printed marker cards.
    public var markerSet: MarkerSetID
    /// True from match start until the host returns everyone to the lobby.
    public var isMatchOpen: Bool
}

public enum Message: Codable, Equatable, Sendable {
    // Client to host
    case join(JoinRequest)
    case setReady(Bool)
    case setTeam(Team)
    case setLoadout(Loadout)
    case shot(ShotReport)
    case reloadStarted(WeaponID, at: TimeInterval)
    case reloadCancelled(WeaponID, at: TimeInterval)
    case requestPause
    case leave
    case ping(sentAt: TimeInterval)
    // Host to client
    case pong(sentAt: TimeInterval, hostTime: TimeInterval)
    case welcome(Welcome)
    case rejected(JoinRejection)
    case lobby(LobbyState)
    case events([MatchEvent])
    case snapshot(MatchSnapshot)
    case hostClosing
}

public struct Envelope: Codable, Equatable, Sendable {
    /// Zero until the host assigns a match.
    public var matchID: UInt32
    /// Zero for the host or a client that has not joined yet.
    public var sender: UInt8
    public var sequence: UInt32
    public var message: Message

    public init(matchID: UInt32, sender: UInt8, sequence: UInt32, message: Message) {
        self.matchID = matchID
        self.sender = sender
        self.sequence = sequence
        self.message = message
    }

    enum CodingKeys: String, CodingKey {
        case matchID = "m", sender = "p", sequence = "s", message = "b"
    }

    /// Unique within a match.
    public var eventID: UInt64 { UInt64(sender) << 32 | UInt64(sequence) }
}

/// Frame layout: 4-byte big-endian length of the rest, 1-byte protocol version, JSON envelope.
public enum FrameCodec {
    public enum CodecError: Error, Equatable {
        case frameTooLarge(Int)
        case incompatibleVersion(UInt8)
        case malformed
    }

    public static func encode(_ envelope: Envelope) throws -> Data {
        let body = try JSONEncoder().encode(envelope)
        let length = body.count + 1
        guard length <= StrikeProtocol.maximumFrameSize else { throw CodecError.frameTooLarge(length) }
        var frame = Data(capacity: length + 4)
        withUnsafeBytes(of: UInt32(length).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(StrikeProtocol.version)
        frame.append(body)
        return frame
    }
}

/// Reassembles frames from an arbitrary byte stream.
public struct FrameDecoder: Sendable {
    private var buffer = Data()

    public init() {}

    /// Throws on corrupt or incompatible input; the caller must then drop the connection.
    public mutating func append(_ data: Data) throws -> [Envelope] {
        buffer.append(data)
        var envelopes: [Envelope] = []
        while buffer.count >= 5 {
            let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            guard length > 1 else { throw FrameCodec.CodecError.malformed }
            guard length <= StrikeProtocol.maximumFrameSize else { throw FrameCodec.CodecError.frameTooLarge(length) }
            let version = buffer[buffer.startIndex + 4]
            guard version == StrikeProtocol.version else { throw FrameCodec.CodecError.incompatibleVersion(version) }
            guard buffer.count >= length + 4 else { break }
            let body = buffer.dropFirst(5).prefix(length - 1)
            do {
                envelopes.append(try JSONDecoder().decode(Envelope.self, from: Data(body)))
            } catch {
                throw FrameCodec.CodecError.malformed
            }
            buffer = Data(buffer.dropFirst(length + 4))
        }
        return envelopes
    }
}

/// Rejects replayed envelopes. A sender's sequence only ever moves forward.
public struct SequenceFilter: Sendable {
    private var highest: UInt32 = 0
    public init() {}

    public mutating func accept(_ sequence: UInt32) -> Bool {
        guard sequence > highest else { return false }
        highest = sequence
        return true
    }
}

public enum RoomCode {
    /// No look-alike characters.
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    public static let length = 6

    public static func generate() -> String {
        var generator = SystemRandomNumberGenerator()
        return generate(using: &generator)
    }

    static func generate(using generator: inout some RandomNumberGenerator) -> String {
        String((0..<length).map { _ in alphabet[Int.random(in: alphabet.indices, using: &generator)] })
    }

    public static func normalize(_ raw: String) -> String {
        String(raw.uppercased().filter { alphabet.contains($0) }.prefix(length))
    }

    public static func isValid(_ code: String) -> Bool { code.count == length && normalize(code) == code }
}

/// Payload of the lobby's invitation QR code.
public struct RoomInvitation: Equatable, Sendable {
    public var serviceName: String
    public var code: String

    public init(serviceName: String, code: String) {
        self.serviceName = serviceName
        self.code = code
    }

    public var payload: String {
        let name = Data(serviceName.utf8).base64EncodedString()
        return "strikear-join:1:\(code):\(name)"
    }

    public init?(payload: String) {
        let parts = payload.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 4, parts[0] == "strikear-join", parts[1] == "1", RoomCode.isValid(parts[2]),
              let data = Data(base64Encoded: parts[3]), let name = String(data: data, encoding: .utf8),
              !name.isEmpty else { return nil }
        self.init(serviceName: name, code: parts[2])
    }
}
