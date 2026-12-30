import Foundation
import Network
import Observation
import StrikeCore

/// The player's membership in a room, as host or guest. The host's own player goes through the
/// same `ClientSession` as everyone else, over an in-process loopback.
@MainActor
@Observable
final class RoomSession {
    enum Status: Equatable {
        case connecting
        case connected
        case reconnecting
        /// Final. The message is shown to the player.
        case closed(String)
    }

    private(set) var status = Status.connecting {
        didSet { if status != oldValue { log.add("connection \(status)") } }
    }
    private(set) var lobby: LobbyState?
    private(set) var snapshot: MatchSnapshot?
    private(set) var playerID: PlayerID?
    private(set) var quality = NetworkQuality.good
    private(set) var hostProblem: HostCoordinator.StartProblem?
    /// Changes whenever a new match begins.
    private(set) var matchID: UInt32 = 0
    /// Changes whenever everyone has to scan the room again.
    @ObservationIgnored private(set) var spaceGeneration: UInt32 = 0
    private(set) var serviceName: String
    let isHost: Bool
    let log = EventLog()
    let roomCode: String
    /// Any participant is a bot, so results do not count.
    private(set) var isSimulation = false

    @ObservationIgnored var onMatchEvent: ((MatchEvent) -> Void)?
    /// Co-op, on the host: what the others do.
    @ObservationIgnored var onOperatorInput: ((PlayerID, OperatorInput) -> Void)?
    /// Co-op, on the other phones: what the host's rules say.
    @ObservationIgnored var onOperation: ((OperationUpdate) -> Void)?
    @ObservationIgnored var onLayout: ((SpaceMap, [SpaceFeature]) -> Void)?
    @ObservationIgnored private var layoutAssembler = LayoutPiece.Assembler()
    /// Shared-space updates from other phones. Kept until the scene is ready for them.
    @ObservationIgnored var onSpaceData: ((Data) -> Void)? {
        didSet {
            guard let onSpaceData else { return }
            waitingSpaceData.forEach(onSpaceData)
            waitingSpaceData = []
        }
    }
    @ObservationIgnored private var waitingSpaceData: [Data] = []
    @ObservationIgnored private var assembler = SpaceAssembler()
    @ObservationIgnored private var nextTransfer: UInt32 = 0
    @ObservationIgnored private var client = ClientSession(now: GameClock.now)
    @ObservationIgnored private var host: HostCoordinator?
    @ObservationIgnored private var listener: RoomListener?
    @ObservationIgnored private var peers: [PeerID: PeerConnection] = [:]
    @ObservationIgnored private var bots: [PeerID: BotClient] = [:]
    @ObservationIgnored private var nextPeer = 1
    @ObservationIgnored private var connection: PeerConnection?
    @ObservationIgnored private var endpoint: NWEndpoint?
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var reconnectDeadline: TimeInterval?
    @ObservationIgnored private let identity: (nickname: String, accent: AccentColor, loadout: Loadout)
    @ObservationIgnored private static let localPeer = PeerID(0)

    var localEntry: RosterEntry? { lobby?.roster.first { $0.id == playerID } }
    var localState: PlayerState? { playerID.flatMap { snapshot?.player($0) } }
    var roundTrip: TimeInterval? { client.clock.smoothedRoundTrip }
    /// Totals over the currently open connections.
    var traffic: (messagesSent: Int, messagesReceived: Int, bytesSent: Int, bytesReceived: Int) {
        let all = Array(peers.values) + (connection.map { [$0] } ?? [])
        return (all.reduce(0) { $0 + $1.messagesSent }, all.reduce(0) { $0 + $1.messagesReceived },
                all.reduce(0) { $0 + $1.bytesSent }, all.reduce(0) { $0 + $1.bytesReceived })
    }

    // MARK: Creating and joining

    private init(isHost: Bool, roomCode: String, serviceName: String, profile: PlayerProfile) {
        self.isHost = isHost
        self.roomCode = roomCode
        self.serviceName = serviceName
        identity = (profile.nickname, profile.accent, profile.loadout)
    }

    static func hosting(profile: PlayerProfile, botCount: Int = 0) -> RoomSession {
        let name = "\(Nickname.sanitize(profile.nickname)) \(Int.random(in: 10...99))"
        let session = RoomSession(isHost: true, roomCode: RoomCode.generate(), serviceName: name, profile: profile)
        session.startHosting(botCount: botCount)
        return session
    }

    static func joining(_ endpoint: NWEndpoint, name: String, roomCode: String, profile: PlayerProfile) -> RoomSession {
        let session = RoomSession(isHost: false, roomCode: roomCode, serviceName: name, profile: profile)
        session.endpoint = endpoint
        session.connect()
        session.startLoop()
        return session
    }

    private func startHosting(botCount: Int) {
        host = HostCoordinator(roomName: serviceName, roomCode: roomCode)
        deliverToHost(joinRequest(), from: Self.localPeer)
        isSimulation = botCount > 0
        for i in 0..<botCount {
            let peer = PeerID(-1 - i)
            var bot = BotClient(seed: UInt64.random(in: 0...UInt64.max), now: GameClock.now)
            let join = bot.join(roomCode: roomCode, nickname: "BOT \(i + 1)")
            bots[peer] = bot
            deliverToHost(join, from: peer)
        }
        // Rooms with bots stay private to this device.
        if botCount == 0 { startListening() }
        startLoop()
    }

    private func startListening() {
        let listener = RoomListener()
        listener.onAdvertised = { [weak self] name in self?.serviceName = name }
        listener.onFailure = { [weak self] message in self?.shutDown(message) }
        listener.onConnection = { [weak self] connection in self?.accept(connection) }
        listener.start(name: serviceName, roomCode: roomCode)
        self.listener = listener
    }

    private func accept(_ connection: PeerConnection) {
        let peer = PeerID(nextPeer)
        nextPeer += 1
        peers[peer] = connection
        connection.onEnvelope = { [weak self] envelope in self?.deliverToHost(envelope, from: peer) }
        connection.onSpace = { [weak self] chunk in self?.relay(chunk, from: peer) }
        connection.onClosed = { [weak self] _ in
            guard let self else { return }
            peers[peer] = nil
            runHost { $0.peerDisconnected(peer, now: GameClock.now) }
        }
        connection.start()
    }

    private func connect() {
        guard let endpoint else { return }
        let connection = PeerConnection(to: endpoint, roomCode: roomCode)
        connection.onReady = { [weak self] in
            guard let self else { return }
            connection.send(joinRequest())
        }
        connection.onEnvelope = { [weak self] envelope in self?.handleFromHost(envelope) }
        connection.onSpace = { [weak self] chunk in self?.receive(chunk) }
        connection.onClosed = { [weak self] failure in self?.connectionLost(failure) }
        self.connection = connection
        connection.start()
    }

    private func joinRequest() -> Envelope {
        client.outgoing(.join(JoinRequest(nickname: identity.nickname, accent: identity.accent, loadout: identity.loadout,
                                          roomCode: roomCode, resumeToken: client.resumeToken)))
    }

    // MARK: Leaving and losing the connection

    func leave() {
        if isHost {
            runHost { $0.close() }
        } else {
            send(.leave)
        }
        shutDown("You left the room.")
    }

    private func shutDown(_ message: String) {
        if case .closed = status { return }
        status = .closed(message)
        loop?.cancel()
        loop = nil
        listener?.stop()
        connection?.close()
        peers.values.forEach { $0.close() }
        peers.removeAll()
    }

    private func connectionLost(_ failure: ConnectionFailure) {
        connection = nil
        if failure == .incompatibleVersion { return shutDown("The host uses a different version of STRIKE AR.") }
        // Never got in: explain instead of retrying.
        guard client.resumeToken != nil else {
            return shutDown(failure == .handshake || failure == .closed
                ? "Could not join. Check the room code."
                : "The room could not be reached. Make sure both phones are on the same Wi-Fi.")
        }
        let now = GameClock.now
        let deadline = reconnectDeadline ?? now + 25
        reconnectDeadline = deadline
        guard now < deadline else { return shutDown("The connection to the host was lost.") }
        status = .reconnecting
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, status == .reconnecting else { return }
            client.prepareForReconnect(now: GameClock.now)
            connect()
        }
    }

    // MARK: Player actions

    func setReady(_ ready: Bool) { send(.setReady(ready)) }
    func setTeam(_ team: Team) { send(.setTeam(team)) }
    func setLoadout(_ loadout: Loadout) { send(.setLoadout(loadout)) }
    func requestPause() { send(.requestPause) }
    func useSkill() { send(.useSkill) }
    func throwGadget(_ thrown: GadgetThrow) { send(.throwGadget(thrown)) }
    func reportBlast(_ throwID: UInt32, _ reaches: [BlastReach]) { send(.blast(throwID: throwID, reaches)) }
    func buy(_ item: ShopItem) { send(.buy(item)) }
    func setDoneShopping(_ isDone: Bool) { send(.setDoneShopping(isDone)) }
    func announceSpace(_ space: UUID) { send(.setSpace(space)) }
    func reportLinks(_ players: Set<PlayerID>) { send(.linked(players.sorted())) }

    /// Host-clock time for a moment on this device.
    func hostTime(_ local: TimeInterval) -> TimeInterval { client.clock.hostTime(local: local) }
    var hostNow: TimeInterval { hostTime(GameClock.now) }

    func reportShot(_ report: ShotReport) { send(.shot(report)) }
    func reportReload(_ weapon: WeaponID, at time: TimeInterval) { send(.reloadStarted(weapon, at: hostTime(time))) }
    func reportReloadCancelled(_ weapon: WeaponID, at time: TimeInterval) { send(.reloadCancelled(weapon, at: hostTime(time))) }
    func reportPerfectReload(_ weapon: WeaponID, at time: TimeInterval) { send(.reloadPerfected(weapon, at: hostTime(time))) }

    private func send(_ message: Message) {
        let envelope = client.outgoing(message)
        if isHost { deliverToHost(envelope, from: Self.localPeer) } else { connection?.send(envelope) }
    }

    // MARK: Co-op

    func operate(_ input: OperatorInput) { send(.operate(input)) }
    func broadcast(_ update: OperationUpdate) { runHost { $0.broadcast(update) } }
    func broadcast(_ map: SpaceMap, marks: [SpaceFeature], revision: Int) { runHost { $0.broadcast(LayoutPiece.split(map, marks: marks, revision: revision)) } }

    // MARK: Host actions

    func setConfig(_ config: MatchConfig) {
        var config = config
        // Simulators on busy machines need seconds for every tap.
        if RuntimeEnvironment.isUITest { config.shopTime = 60 }
        runHost { $0.setConfig(config) }
    }
    func shuffleTeams() { runHost { $0.shuffleTeams() } }
    func rescan() { runHost { $0.rescan(now: GameClock.now) } }
    func skipLinking() { runHost { $0.skipLinking(now: GameClock.now) } }
    func kick(_ player: PlayerID) { runHost { $0.kick(player, now: GameClock.now) } }
    func startMatch() { runHost { (try? $0.startMatch(now: GameClock.now)) ?? [] } }
    func resumeMatch() { runHost { $0.resume(now: GameClock.now) } }
    func endMatch() { runHost { $0.endMatch(now: GameClock.now) } }
    func returnToLobby() { runHost { $0.returnToLobby(now: GameClock.now) } }

    // MARK: Shared space

    func sendSpaceData(_ data: Data, isCritical: Bool, generation: UInt32) {
        guard let playerID, generation == spaceGeneration else { return }
        nextTransfer &+= 1
        for chunk in SpaceChunk.split(data, generation: generation, origin: playerID, transfer: nextTransfer, isCritical: isCritical) {
            if isHost { relay(chunk, from: Self.localPeer) } else { connection?.send(chunk) }
        }
    }

    private func relay(_ chunk: SpaceChunk, from peer: PeerID) {
        guard let relayed = host?.relay(chunk, from: peer) else { return }
        for target in relayed.peers {
            if target == Self.localPeer { receive(relayed.chunk) } else { peers[target]?.send(relayed.chunk) }
        }
    }

    private func receive(_ chunk: SpaceChunk) {
        guard chunk.generation == spaceGeneration, let data = assembler.add(chunk) else { return }
        if let onSpaceData { onSpaceData(data) } else { waitingSpaceData.append(data) }
    }

    // MARK: Message flow

    private func deliverToHost(_ envelope: Envelope, from peer: PeerID) {
        runHost { $0.receive(envelope, from: peer, now: GameClock.now) }
    }

    private func runHost(_ body: (inout HostCoordinator) -> [HostOutput]) {
        guard var coordinator = host else { return }
        let outputs = body(&coordinator)
        host = coordinator
        let problem = coordinator.startProblem()
        if problem != hostProblem { hostProblem = problem }
        for output in outputs {
            switch output {
            case .send(Self.localPeer, let envelope):
                handleFromHost(envelope)
            case .send(let peer, let envelope):
                if bots[peer] != nil { bots[peer]?.receive(envelope, now: GameClock.now) } else { peers[peer]?.send(envelope) }
            case .disconnect(let peer):
                peers.removeValue(forKey: peer)?.close()
                bots[peer] = nil
            case .operate(let player, let input):
                onOperatorInput?(player, input)
            }
        }
    }

    private func handleFromHost(_ envelope: Envelope) {
        let events = client.receive(envelope, now: GameClock.now)
        for event in events {
            switch event {
            case .joined:
                status = .connected
            case .rejected(let reason):
                publishReplica()
                return shutDown(Self.explain(reason))
            case .hostClosed:
                if !isHost { return shutDown("The host closed the room.") }
            case .match(let matchEvent):
                log.add(matchEvent)
                onMatchEvent?(matchEvent)
            case .operation(let update):
                onOperation?(update)
            case .layout(let piece):
                if let plan = layoutAssembler.add(piece) { onLayout?(plan.map, plan.marks) }
            case .lobbyChanged, .matchStarted, .snapshotApplied, .returnedToLobby:
                break
            }
        }
        if case .welcome = envelope.message {
            status = .connected
            reconnectDeadline = nil
        }
        publishReplica()
    }

    /// Copies replica state into observed properties, only when it changed.
    private func publishReplica() {
        if playerID != client.playerID { playerID = client.playerID }
        if lobby != client.lobby { lobby = client.lobby }
        if snapshot != client.snapshot { snapshot = client.snapshot }
        if let generation = client.lobby?.spaceGeneration, generation != spaceGeneration {
            spaceGeneration = generation
            // The scene of the old space must not receive data of the new one.
            onSpaceData = nil
            waitingSpaceData = []
            assembler = SpaceAssembler()
        }
        if matchID != client.matchID {
            matchID = client.matchID
            layoutAssembler = LayoutPiece.Assembler()
        }
    }

    private static func explain(_ reason: JoinRejection) -> String {
        switch reason {
        case .incompatibleVersion: "The host uses a different version of STRIKE AR."
        case .wrongRoomCode: "Wrong room code."
        case .roomFull: "The room is full."
        case .matchInProgress: "A match is already running in this room."
        case .kicked: "The host removed you from the room."
        case .malformed: "The host refused the connection."
        }
    }

    // MARK: Loop

    private func startLoop() {
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func tick() {
        let now = GameClock.now
        if let ping = client.heartbeat(now: now) {
            if isHost { deliverToHost(ping, from: Self.localPeer) } else { connection?.send(ping) }
        }
        if isHost {
            for peer in bots.keys.sorted(by: { $0.rawValue > $1.rawValue }) {
                for envelope in bots[peer]?.update(now: now) ?? [] { deliverToHost(envelope, from: peer) }
            }
            runHost { $0.tick(now: now) }
        } else if status == .connected, client.hasTimedOut(now: now) {
            connection?.close()
            connectionLost(.closed)
        }
        let current = client.quality(now: now)
        if current != quality { quality = current }
    }
}
