import Foundation

/// Identifies one transport connection. The host's own player uses a loopback peer.
public struct PeerID: Hashable, Sendable {
    public let rawValue: Int
    public init(_ rawValue: Int) { self.rawValue = rawValue }
}

public enum HostOutput: Equatable, Sendable {
    case send(PeerID, Envelope)
    case disconnect(PeerID)
    /// Something a player does in a co-op operation. The host's phone runs its rules, because it knows the room.
    case operate(PlayerID, OperatorInput)
}

/// Transport-agnostic host: admits players, owns the lobby and drives `MatchEngine`.
public struct HostCoordinator: Sendable {
    public enum StartProblem: String, Error, Sendable {
        case needMorePlayers = "At least two connected players are required."
        case notEveryoneReady = "Every player must be ready."
        case needBothTeams = "Both teams need at least one player."
        case tooManyPlayers = "Co-op is for up to four players."
        case alreadyRunning = "A match is already running."
    }

    private struct Member {
        var peer: PeerID?
        var resumeToken: String
        var lastHeard: TimeInterval
    }

    public let roomName: String
    public let roomCode: String
    public private(set) var config: MatchConfig
    public private(set) var matchID: UInt32
    public private(set) var spaceGeneration: UInt32 = 0
    public private(set) var engine: MatchEngine?
    public private(set) var roster: [PlayerID: RosterEntry] = [:]

    private let catalog: WeaponCatalog
    private var members: [PlayerID: Member] = [:]
    private var filters: [PeerID: SequenceFilter] = [:]
    private var kickedTokens: Set<String> = []
    private var sequence: UInt32 = 0
    private var lastSnapshot: TimeInterval = -.infinity

    public init(roomName: String, roomCode: String, config: MatchConfig = MatchConfig(),
                catalog: WeaponCatalog = .standard) {
        self.roomName = roomName
        self.roomCode = roomCode
        self.config = config
        self.catalog = catalog
        matchID = UInt32.random(in: 1...UInt32.max)
    }

    public var lobby: LobbyState {
        LobbyState(roomName: roomName, config: config, roster: roster.values.sorted { $0.id < $1.id },
                   isMatchOpen: engine != nil, spaceGeneration: spaceGeneration)
    }

    public var isMatchRunning: Bool {
        guard let engine else { return false }
        return engine.phase != .ended
    }

    // MARK: Input

    public mutating func receive(_ envelope: Envelope, from peer: PeerID, now: TimeInterval) -> [HostOutput] {
        guard filters[peer, default: SequenceFilter()].accept(envelope.sequence) else { return [] }
        if case .join(let request) = envelope.message { return admit(request, peer: peer, now: now) }
        // Identity comes from the connection, never from the envelope's sender field.
        guard let id = playerID(for: peer) else { return [.disconnect(peer)] }
        members[id]?.lastHeard = now

        switch envelope.message {
        case .ping(let sentAt):
            return [send(.pong(sentAt: sentAt, hostTime: now), to: peer)]
        case .setReady(let ready):
            return updateLobby(id) { $0.isReady = ready }
        case .setTeam(let team):
            return updateLobby(id) { $0.team = team }
        case .setLoadout(let loadout):
            guard isMatchRunning else { return updateLobby(id) { $0.loadout = loadout } }
            // The roster keeps it for the next match as well.
            guard roster[id]?.loadout != loadout else { return [] }
            roster[id]?.loadout = loadout
            engine?.setNextLoadout(loadout, for: id)
            return broadcastLobby()
        case .leave:
            return remove(id, now: now) + [.disconnect(peer)]
        case .setSpace(let space):
            guard envelope.matchID == matchID, isMatchRunning, roster[id]?.space != space else { return [] }
            roster[id]?.space = space
            return broadcastLobby()
        case .shot, .reloadStarted, .reloadCancelled, .reloadPerfected, .useSkill, .throwGadget, .blast, .buy, .setDoneShopping, .requestPause, .linked:
            guard envelope.matchID == matchID else { return [] }
            return handleGameplay(envelope.message, from: id, now: now)
        case .operate(let input):
            guard envelope.matchID == matchID, config.mode == .coop, engine?.phase.isActive == true else { return [] }
            return [.operate(id, input)]
        case .join, .pong, .welcome, .rejected, .lobby, .events, .snapshot, .operation, .layout, .hostClosing:
            return []
        }
    }

    private mutating func handleGameplay(_ message: Message, from id: PlayerID, now: TimeInterval) -> [HostOutput] {
        guard var engine else { return [] }
        var events: [MatchEvent] = [], hasShopped = false
        switch message {
        case .shot(let report): events = engine.handleShot(report, from: id, now: now)
        case .reloadStarted(let weapon, let at): engine.startReload(id, weapon: weapon, at: at, now: now)
        case .reloadCancelled(let weapon, let at): engine.cancelReload(id, weapon: weapon, at: at, now: now)
        case .reloadPerfected(let weapon, let at): engine.finishReload(id, weapon: weapon, at: at, now: now)
        case .throwGadget(let thrown): events = engine.throwGadget(thrown, from: id, now: now)
        case .blast(let throwID, let reaches): events = engine.blast(throwID, reaches: reaches, from: id, now: now)
        case .buy(let item): hasShopped = engine.buy(item, for: id)
        case .setDoneShopping(let isDone): hasShopped = engine.setDoneShopping(isDone, for: id)
        case .useSkill: events = engine.useSkill(id, now: now)
        case .requestPause: events = engine.pause(now: now)
        case .linked(let others): events = engine.setLinks(Set(others), for: id, now: now)
        default: break
        }
        self.engine = engine
        return hasShopped ? broadcastSnapshot(now: now) : publish(events, now: now)
    }

    public mutating func peerDisconnected(_ peer: PeerID, now: TimeInterval) -> [HostOutput] {
        filters[peer] = nil
        guard let id = playerID(for: peer) else { return [] }
        members[id]?.peer = nil
        guard isMatchRunning else { return remove(id, now: now) }
        roster[id]?.isConnected = false
        engine?.setConnected(false, player: id, now: now)
        return broadcastSnapshot(now: now)
    }

    public mutating func tick(now: TimeInterval) -> [HostOutput] {
        var output: [HostOutput] = []
        for (id, member) in members.sorted(by: { $0.key < $1.key }) {
            guard let peer = member.peer, now - member.lastHeard > StrikeProtocol.connectionTimeout else { continue }
            guard roster[id]?.isHost == false else { continue }
            output.append(.disconnect(peer))
            output += peerDisconnected(peer, now: now)
        }
        if var engine {
            let events = engine.tick(now: now)
            self.engine = engine
            output += publish(events, now: now)
            if isMatchRunning, now - lastSnapshot >= StrikeProtocol.snapshotInterval {
                output += broadcastSnapshot(now: now)
            }
        }
        return output
    }

    // MARK: Host controls

    public mutating func setConfig(_ newConfig: MatchConfig) -> [HostOutput] {
        guard !isMatchRunning else { return [] }
        config = newConfig
        return broadcastLobby()
    }

    /// Deals everyone into two teams at random, as evenly as possible.
    public mutating func shuffleTeams() -> [HostOutput] {
        guard !isMatchRunning else { return [] }
        for (i, id) in roster.keys.sorted().shuffled().enumerated() { roster[id]?.team = i.isMultiple(of: 2) ? .alpha : .bravo }
        return broadcastLobby()
    }

    public func startProblem() -> StartProblem? {
        if isMatchRunning { return .alreadyRunning }
        let present = roster.values.filter(\.isConnected)
        if present.count < 2 { return .needMorePlayers }
        if config.mode == .coop, present.count > OperationConfig.maximumTeam { return .tooManyPlayers }
        if present.contains(where: { !$0.isReady && !$0.isHost }) { return .notEveryoneReady }
        if config.mode.isTeamBased, Set(present.map(\.team)).count < 2 { return .needBothTeams }
        return nil
    }

    public mutating func startMatch(now: TimeInterval) throws -> [HostOutput] {
        if let problem = startProblem() { throw problem }
        // A rematch starts straight from the results screen; drop players who never came back.
        for (id, entry) in roster where !entry.isConnected {
            roster[id] = nil
            members[id] = nil
        }
        // Phones that already share a space keep it. A newcomer has missed its history, so then
        // everyone starts a new one.
        if roster.values.contains(where: { $0.space == nil }) { startNewSpace() }
        matchID = matchID == .max ? 1 : matchID + 1
        engine = MatchEngine(config: config, roster: lobby.roster, catalog: catalog, requiresLink: true, now: now)
        // The match ID changes, so everyone gets a fresh welcome first.
        var output: [HostOutput] = []
        let snapshot = engine?.snapshot()
        for (id, member) in members.sorted(by: { $0.key < $1.key }) {
            guard let peer = member.peer else { continue }
            output.append(send(.welcome(Welcome(playerID: id, resumeToken: member.resumeToken, matchID: matchID,
                                                lobby: lobby, snapshot: snapshot)), to: peer))
        }
        lastSnapshot = now
        return output
    }

    private mutating func startNewSpace() {
        spaceGeneration += 1
        for id in roster.keys { roster[id]?.space = nil }
    }

    /// Starts the match over with a new shared space, for phones that cannot find each other.
    public mutating func rescan(now: TimeInterval) -> [HostOutput] {
        guard case .linking = engine?.phase else { return [] }
        var copy = self
        copy.engine = nil
        for id in copy.roster.keys { copy.roster[id]?.space = nil }
        guard let output = try? copy.startMatch(now: now) else { return [] }
        self = copy
        return output
    }

    public mutating func skipLinking(now: TimeInterval) -> [HostOutput] {
        let events = engine?.skipLinking(now: now) ?? []
        return publish(events, now: now)
    }

    public mutating func pause(now: TimeInterval) -> [HostOutput] {
        let events = engine?.pause(now: now) ?? []
        return publish(events, now: now)
    }

    public mutating func resume(now: TimeInterval) -> [HostOutput] {
        let events = engine?.resume(now: now) ?? []
        return publish(events, now: now)
    }

    public mutating func endMatch(now: TimeInterval) -> [HostOutput] {
        let events = engine?.endMatch() ?? []
        return publish(events, now: now)
    }

    public mutating func returnToLobby(now: TimeInterval) -> [HostOutput] {
        guard engine != nil, !isMatchRunning else { return [] }
        engine = nil
        for id in roster.keys {
            roster[id]?.isReady = false
            if roster[id]?.isConnected == false {
                roster[id] = nil
                members[id] = nil
            }
        }
        return broadcastLobby()
    }

    public mutating func kick(_ id: PlayerID, now: TimeInterval) -> [HostOutput] {
        guard roster[id]?.isHost == false, let member = members[id] else { return [] }
        kickedTokens.insert(member.resumeToken)
        var output: [HostOutput] = []
        if let peer = member.peer { output = [send(.rejected(.kicked), to: peer), .disconnect(peer)] }
        return output + remove(id, now: now)
    }

    public mutating func close() -> [HostOutput] {
        broadcast(.hostClosing)
    }

    // MARK: Co-op

    /// To everyone but the host, whose phone already knows.
    public mutating func broadcast(_ update: OperationUpdate) -> [HostOutput] { broadcastToGuests(.operation(update)) }

    public mutating func broadcast(_ pieces: [LayoutPiece]) -> [HostOutput] { pieces.flatMap { broadcastToGuests(.layout($0)) } }

    private mutating func broadcastToGuests(_ message: Message) -> [HostOutput] {
        guard config.mode == .coop, isMatchRunning else { return [] }
        return members.sorted { $0.key < $1.key }.compactMap { roster[$0.key]?.isHost == false ? $0.value.peer : nil }.map { send(message, to: $0) }
    }

    // MARK: Shared space

    /// Who should receive a shared-space chunk. The origin is set from the connection, never trusted.
    public func relay(_ chunk: SpaceChunk, from peer: PeerID) -> (chunk: SpaceChunk, peers: [PeerID])? {
        guard chunk.generation == spaceGeneration, let id = playerID(for: peer) else { return nil }
        var chunk = chunk
        chunk.origin = id
        // Between matches, players who joined later have no space yet and nothing to do with this one.
        let receivers = members.filter { isMatchRunning || roster[$0.key]?.space != nil }
        return (chunk, receivers.values.compactMap(\.peer).filter { $0 != peer })
    }

    // MARK: Membership

    private mutating func admit(_ request: JoinRequest, peer: PeerID, now: TimeInterval) -> [HostOutput] {
        guard playerID(for: peer) == nil else { return [] }
        func refuse(_ host: inout HostCoordinator, _ reason: JoinRejection) -> [HostOutput] {
            [host.send(.rejected(reason), to: peer), .disconnect(peer)]
        }
        guard request.roomCode == roomCode else { return refuse(&self, .wrongRoomCode) }

        if let token = request.resumeToken {
            if kickedTokens.contains(token) { return refuse(&self, .kicked) }
            if let id = members.first(where: { $0.value.resumeToken == token })?.key,
               engine?.player(id)?.hasForfeited != true {
                return resume(id, peer: peer, now: now)
            }
        }
        guard !isMatchRunning else { return refuse(&self, .matchInProgress) }
        guard let slot = (1...UInt8(StrikeProtocol.maximumPlayers)).map({ PlayerID($0) })
            .first(where: { roster[$0] == nil }) else { return refuse(&self, .roomFull) }

        let alpha = roster.values.filter { $0.team == .alpha }.count
        let entry = RosterEntry(id: slot, nickname: uniqueNickname(request.nickname), accent: request.accent,
                                team: alpha * 2 <= roster.count ? .alpha : .bravo,
                                loadout: request.loadout, isHost: roster.isEmpty)
        roster[slot] = entry
        let token = UUID().uuidString
        members[slot] = Member(peer: peer, resumeToken: token, lastHeard: now)
        let welcome = Welcome(playerID: slot, resumeToken: token, matchID: matchID, lobby: lobby, snapshot: nil)
        return [send(.welcome(welcome), to: peer)] + broadcastLobby()
    }

    private mutating func resume(_ id: PlayerID, peer: PeerID, now: TimeInterval) -> [HostOutput] {
        guard var member = members[id] else { return [] }
        var output: [HostOutput] = []
        if let old = member.peer {
            filters[old] = nil
            output.append(.disconnect(old))
        }
        member.peer = peer
        member.lastHeard = now
        members[id] = member
        roster[id]?.isConnected = true
        engine?.setConnected(true, player: id, now: now)
        let welcome = Welcome(playerID: id, resumeToken: member.resumeToken, matchID: matchID,
                              lobby: lobby, snapshot: engine?.snapshot())
        output.append(send(.welcome(welcome), to: peer))
        return output + broadcastLobby()
    }

    private mutating func remove(_ id: PlayerID, now: TimeInterval) -> [HostOutput] {
        members[id] = nil
        roster[id] = nil
        var output: [HostOutput] = []
        if isMatchRunning {
            let events = engine?.forfeit(id) ?? []
            output += publish(events, now: now)
        }
        return output + broadcastLobby()
    }

    private func uniqueNickname(_ raw: String) -> String {
        let base = Nickname.sanitize(raw)
        let taken = Set(roster.values.map(\.nickname))
        guard taken.contains(base) else { return base }
        for n in 2...9 where !taken.contains("\(base.prefix(Nickname.maxLength - 2)) \(n)") {
            return "\(base.prefix(Nickname.maxLength - 2)) \(n)"
        }
        return base
    }

    private func playerID(for peer: PeerID) -> PlayerID? { members.first { $0.value.peer == peer }?.key }

    private mutating func updateLobby(_ id: PlayerID, _ change: (inout RosterEntry) -> Void) -> [HostOutput] {
        guard !isMatchRunning, var entry = roster[id] else { return [] }
        change(&entry)
        roster[id] = entry
        return broadcastLobby()
    }

    // MARK: Output

    private mutating func publish(_ events: [MatchEvent], now: TimeInterval) -> [HostOutput] {
        guard !events.isEmpty else { return [] }
        var output: [HostOutput] = []
        for (id, member) in members.sorted(by: { $0.key < $1.key }) {
            guard let peer = member.peer else { continue }
            let visible = events.filter { event in
                switch event {
                case .shotRejected(let shooter, _, _): shooter == id
                case .ammoSync(let player, _, _): player == id
                default: true
                }
            }
            if !visible.isEmpty { output.append(send(.events(visible), to: peer)) }
        }
        let changesState = events.contains { event in
            switch event {
            case .shotRejected, .ammoSync: false
            default: true
            }
        }
        return changesState ? output + broadcastSnapshot(now: now) : output
    }

    private mutating func broadcastSnapshot(now: TimeInterval) -> [HostOutput] {
        guard let snapshot = engine?.snapshot() else { return [] }
        lastSnapshot = now
        return broadcast(.snapshot(snapshot))
    }

    private mutating func broadcastLobby() -> [HostOutput] { broadcast(.lobby(lobby)) }

    private mutating func broadcast(_ message: Message) -> [HostOutput] {
        members.sorted { $0.key < $1.key }.compactMap(\.value.peer).map { send(message, to: $0) }
    }

    private mutating func send(_ message: Message, to peer: PeerID) -> HostOutput {
        sequence += 1
        return .send(peer, Envelope(matchID: matchID, sender: 0, sequence: sequence, message: message))
    }
}
