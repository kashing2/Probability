import Foundation

public enum ClientEvent: Equatable, Sendable {
    case joined(PlayerID)
    case rejected(JoinRejection)
    case lobbyChanged
    case matchStarted
    case match(MatchEvent)
    case snapshotApplied
    case returnedToLobby
    case hostClosed
    case operation(OperationUpdate)
    case layout(LayoutPiece)
}

/// Transport-agnostic client replica of the host's state.
public struct ClientSession: Sendable {
    public private(set) var playerID: PlayerID?
    public private(set) var resumeToken: String?
    public private(set) var matchID: UInt32 = 0
    public private(set) var lobby: LobbyState?
    public private(set) var snapshot: MatchSnapshot?
    public private(set) var clock = ClockSync()
    public private(set) var lastHeard: TimeInterval
    private var filter = SequenceFilter()
    private var sequence: UInt32 = 0
    private var lastPing: TimeInterval = -.infinity

    public init(now: TimeInterval) { lastHeard = now }

    public var me: PlayerState? { playerID.flatMap { snapshot?.player($0) } }
    public var myEntry: RosterEntry? { lobby?.roster.first { $0.id == playerID } }

    public func hasTimedOut(now: TimeInterval) -> Bool { now - lastHeard > StrikeProtocol.connectionTimeout }

    public func quality(now: TimeInterval) -> NetworkQuality {
        NetworkQuality(roundTrip: clock.smoothedRoundTrip, silence: now - lastHeard)
    }

    /// Call when a new transport connection replaces a dropped one.
    public mutating func prepareForReconnect(now: TimeInterval) {
        filter = SequenceFilter()
        sequence = 0
        lastHeard = now
        lastPing = -.infinity
    }

    public mutating func outgoing(_ message: Message) -> Envelope {
        sequence += 1
        return Envelope(matchID: matchID, sender: playerID?.rawValue ?? 0, sequence: sequence, message: message)
    }

    /// Returns a heartbeat when one is due. Pings faster until the clock settles.
    public mutating func heartbeat(now: TimeInterval) -> Envelope? {
        guard playerID != nil else { return nil }
        let interval = clock.isSynchronized ? StrikeProtocol.heartbeatInterval : 0.2
        guard now - lastPing >= interval else { return nil }
        lastPing = now
        return outgoing(.ping(sentAt: now))
    }

    public mutating func receive(_ envelope: Envelope, now: TimeInterval) -> [ClientEvent] {
        guard filter.accept(envelope.sequence) else { return [] }
        lastHeard = now
        switch envelope.message {
        case .welcome(let welcome):
            let isFirst = playerID == nil
            let isNewMatch = welcome.snapshot != nil && (snapshot == nil || welcome.matchID != matchID)
            playerID = welcome.playerID
            resumeToken = welcome.resumeToken
            matchID = welcome.matchID
            lobby = welcome.lobby
            snapshot = welcome.snapshot
            return (isFirst ? [.joined(welcome.playerID)] : []) + (isNewMatch ? [.matchStarted] : [.lobbyChanged])
        case .rejected(let reason):
            return [.rejected(reason)]
        case .lobby(let state):
            lobby = state
            if snapshot != nil, !state.isMatchOpen {
                snapshot = nil
                return [.returnedToLobby, .lobbyChanged]
            }
            return [.lobbyChanged]
        case .events(let events):
            guard envelope.matchID == matchID else { return [] }
            return events.map { .match($0) }
        case .snapshot(let new):
            guard envelope.matchID == matchID, new.revision > (snapshot?.revision ?? 0) else { return [] }
            snapshot = new
            return [.snapshotApplied]
        case .pong(let sentAt, let hostTime):
            clock.record(sentAt: sentAt, hostTime: hostTime, receivedAt: now)
            return []
        case .operation(let update):
            return envelope.matchID == matchID ? [.operation(update)] : []
        case .layout(let piece):
            return envelope.matchID == matchID ? [.layout(piece)] : []
        case .hostClosing:
            return [.hostClosed]
        default:
            return []
        }
    }
}
