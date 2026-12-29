import XCTest
@testable import StrikeCore

/// In-memory network connecting real host and client logic through encoded bytes.
struct LoopbackRoom {
    var host = HostCoordinator(roomName: "Test", roomCode: "ABC234")
    var clients: [Int: ClientSession] = [:]
    var decoders: [Int: FrameDecoder] = [:]
    var events: [Int: [ClientEvent]] = [:]
    var dropped: Set<Int> = []
    var now: TimeInterval = 100
    /// Client clocks run this far behind the host.
    let skew: TimeInterval = 40

    mutating func join(_ peer: Int, code: String = "ABC234", loadout: Loadout = Loadout(primary: .raptor)) {
        clients[peer] = ClientSession(now: now - skew)
        decoders[peer] = FrameDecoder()
        send(peer, .join(JoinRequest(nickname: "Player", accent: .blue, loadout: loadout, roomCode: code)))
    }

    mutating func send(_ peer: Int, _ message: Message) {
        guard let envelope = clients[peer]?.outgoing(message) else { return }
        transmit(peer, envelope)
    }

    mutating func transmit(_ peer: Int, _ envelope: Envelope) {
        var decoder = FrameDecoder()
        for case .envelope(let decoded) in try! decoder.append(try! FrameCodec.encode(envelope)) {
            route(host.receive(decoded, from: PeerID(peer), now: now))
        }
    }

    mutating func route(_ outputs: [HostOutput]) {
        for output in outputs {
            switch output {
            case .send(let peer, let envelope):
                guard !dropped.contains(peer.rawValue) else { continue }
                for case .envelope(let decoded) in try! decoders[peer.rawValue]!.append(try! FrameCodec.encode(envelope)) {
                    let new = clients[peer.rawValue]!.receive(decoded, now: now - skew)
                    events[peer.rawValue, default: []] += new
                }
            case .disconnect(let peer):
                dropped.insert(peer.rawValue)
            case .operate: break
            }
        }
    }

    mutating func advance(_ seconds: TimeInterval, step: TimeInterval = 0.1) {
        for _ in 0..<Int((seconds / step).rounded()) {
            now += step
            for peer in clients.keys.sorted() where !dropped.contains(peer) {
                if let ping = clients[peer]!.heartbeat(now: now - skew) { transmit(peer, ping) }
            }
            route(host.tick(now: now))
        }
    }

    mutating func shoot(_ peer: Int, at target: PlayerID, id: UInt32) {
        let firedAt = clients[peer]!.clock.hostTime(local: now - skew)
        send(peer, .shot(ShotReport(shotID: id, weapon: .raptor, firedAt: firedAt,
                                    claim: HitClaim(target: target, zone: .torso, identityConfidence: 0.9, snapshotAge: 0.05))))
    }

    mutating func startTwoPlayerMatch() throws {
        join(1); join(2)
        send(2, .setReady(true))
        advance(1)
        route(try host.startMatch(now: now))
        link()
        advance(8)
    }

    /// Both phones have found each other in the room.
    mutating func link() {
        send(1, .linked([PlayerID(2)]))
        send(2, .linked([PlayerID(1)]))
    }
}

final class NetworkingTests: XCTestCase {
    func testEveryMessageRoundTrips() throws {
        let lobby = LobbyState(roomName: "R", config: MatchConfig(), roster: [], isMatchOpen: false)
        var engine = MatchEngine(config: MatchConfig(), roster: [], now: 0)
        let messages: [Message] = [
            .join(JoinRequest(nickname: "A", accent: .amber, loadout: Loadout(), roomCode: "ABC234", resumeToken: "t")),
            .setReady(true), .setTeam(.bravo), .setLoadout(Loadout()), .requestPause, .setSpace(UUID()), .linked([PlayerID(2)]), .leave, .ping(sentAt: 1),
            .shot(ShotReport(shotID: 1, weapon: .vx4, firedAt: 2, claim: HitClaim(target: PlayerID(2), zone: .arm, identityConfidence: 0.7, snapshotAge: 0.1, distance: 4))),
            .reloadStarted(.k9, at: 1), .reloadCancelled(.k9, at: 2), .pong(sentAt: 1, hostTime: 5),
            .welcome(Welcome(playerID: PlayerID(1), resumeToken: "t", matchID: 9, lobby: lobby, snapshot: engine.snapshot())),
            .operate(.pose(Vec3(1, 1.5, -2), yaw: 0.5, pitch: -0.1, isLost: false, isHolding: true)), .operate(.fire(origin: .zero, direction: Vec3(0, 0, -1), .vx4, spread: 0.2, isSteady: true)),
            .operate(.choose(.leech)), .operation(OperationUpdate(state: OperationState(config: .init(mode: .mission(.campaign))), events: [.waveStarted(2, boss: .goliath), .hurt(PlayerID(1), amount: 4, from: .zero)])),
            .rejected(.roomFull), .lobby(lobby), .snapshot(engine.snapshot()), .hostClosing,
            .events([.respawn(PlayerID(1)), .phaseChanged(.active(endsAt: 3)), .phaseChanged(.linking([PlayerID(1)])), .elimination(shooter: PlayerID(1), target: PlayerID(2), weapon: .p12, assists: [PlayerID(3)])])
        ]
        var decoder = FrameDecoder()
        for (i, message) in messages.enumerated() {
            let envelope = Envelope(matchID: 7, sender: 1, sequence: UInt32(i + 1), message: message)
            XCTAssertEqual(try decoder.append(try FrameCodec.encode(envelope)), [.envelope(envelope)])
        }
    }

    func testShotFrameIsCompact() throws {
        let shot = ShotReport(shotID: 4000, weapon: .raptor, firedAt: 123456.789123, claim: HitClaim(target: PlayerID(2), zone: .torso, identityConfidence: 0.8123456, snapshotAge: 0.0512345, distance: 7.12345))
        XCTAssertLessThan(try FrameCodec.encode(Envelope(matchID: .max, sender: 1, sequence: 99999, message: .shot(shot))).count, 300)
    }

    func testDecoderHandlesFragmentsAndRejectsGarbage() throws {
        let a = Envelope(matchID: 1, sender: 1, sequence: 1, message: .leave)
        let b = Envelope(matchID: 1, sender: 1, sequence: 2, message: .setReady(true))
        let bytes = try FrameCodec.encode(a) + FrameCodec.encode(b)
        var decoder = FrameDecoder()
        var received: [Frame] = []
        for byte in bytes { received += try decoder.append(Data([byte])) }
        XCTAssertEqual(received, [.envelope(a), .envelope(b)])

        var bad = FrameDecoder()
        XCTAssertThrowsError(try bad.append(Data([0, 0, 0, 3, StrikeProtocol.version, 1, 2])))
        var huge = FrameDecoder()
        XCTAssertThrowsError(try huge.append(Data([0x7F, 0xFF, 0xFF, 0xFF, StrikeProtocol.version])))
        var versioned = FrameDecoder()
        XCTAssertThrowsError(try versioned.append(Data([0, 0, 0, 9, 200, 1]))) {
            XCTAssertEqual($0 as? FrameCodec.CodecError, .incompatibleVersion(200))
        }
    }

    func testClockSyncPrefersFastestSample() {
        var clock = ClockSync()
        clock.record(sentAt: 0, hostTime: 100.4, receivedAt: 0.5)
        clock.record(sentAt: 1, hostTime: 101.005, receivedAt: 1.01)
        XCTAssertEqual(clock.offset, 100, accuracy: 0.0001)
        XCTAssertEqual(clock.localTime(host: clock.hostTime(local: 5)), 5, accuracy: 1e-9)
    }

    func testRoomCodeAndInvitation() {
        XCTAssertTrue(RoomCode.isValid(RoomCode.generate()))
        XCTAssertEqual(RoomCode.normalize(" abc-234 "), "ABC234")
        let invitation = RoomInvitation(serviceName: "Kai's Room: 1", code: "ABC234")
        XCTAssertEqual(RoomInvitation(payload: invitation.payload), invitation)
        XCTAssertNil(RoomInvitation(payload: "strikear-join:1:abc:xx"))
    }

    func testJoinRules() {
        var room = LoopbackRoom()
        room.join(1, code: "WRONG2")
        XCTAssertEqual(room.events[1], [.rejected(.wrongRoomCode)])
        room = LoopbackRoom()
        for peer in 1...6 { room.join(peer) }
        XCTAssertEqual(Set(room.host.lobby.roster.map(\.nickname)).count, 6, "Duplicate nicknames are made unique")
        XCTAssertEqual(room.host.lobby.roster.filter(\.isHost).map(\.id), [PlayerID(1)])
        room.join(7)
        XCTAssertEqual(room.events[7], [.rejected(.roomFull)])
    }

    func testLoadoutChangedDuringAMatch() throws {
        var room = LoopbackRoom()
        try room.startTwoPlayerMatch()
        let new = Loadout(primary: .atlas, secondary: .wasp)
        room.send(2, .setLoadout(new))
        XCTAssertEqual(room.clients[1]?.lobby?.roster.last?.loadout, new)
        XCTAssertEqual(room.clients[2]?.me?.loadout.primary, .raptor)
        room.shoot(1, at: PlayerID(2), id: 1)
        room.advance(1.5)
        room.shoot(1, at: PlayerID(2), id: 2)
        XCTAssertEqual(room.clients[2]?.me?.isAlive, false)
        room.advance(6)
        XCTAssertEqual(room.clients[2]?.me?.loadout, new)
    }

    func testShuffledTeamsAreEven() {
        var room = LoopbackRoom()
        for peer in 1...5 { room.join(peer) }
        for peer in 1...5 { room.send(peer, .setTeam(.alpha)) }
        room.route(room.host.shuffleTeams())
        XCTAssertEqual(room.clients[3]?.lobby?.roster.filter { $0.team == .alpha }.count, 3)
    }

    func testStartRequirements() {
        var room = LoopbackRoom()
        room.join(1)
        XCTAssertEqual(room.host.startProblem(), .needMorePlayers)
        room.join(2)
        XCTAssertEqual(room.host.startProblem(), .notEveryoneReady)
        room.send(2, .setReady(true))
        XCTAssertNil(room.host.startProblem())
        var config = MatchConfig(mode: .teamDeathmatch)
        room.route(room.host.setConfig(config))
        room.send(2, .setTeam(.alpha))
        XCTAssertEqual(room.host.startProblem(), .needBothTeams)
        config.mode = .freeForAll
        room.route(room.host.setConfig(config))
        XCTAssertNil(room.host.startProblem())
        XCTAssertEqual(room.clients[2]?.lobby?.config.mode, .freeForAll)
    }

    func testTwoPlayerMatchEndToEnd() throws {
        var room = LoopbackRoom()
        room.route(room.host.setConfig(MatchConfig(scoreLimit: 1)))
        try room.startTwoPlayerMatch()
        XCTAssertTrue(room.events[2]!.contains(.matchStarted))
        XCTAssertEqual(room.clients[2]!.clock.offset, room.skew, accuracy: 0.001)
        XCTAssertEqual(room.clients[1]?.snapshot?.phase.isActive, true)
        room.shoot(1, at: PlayerID(2), id: 1)
        XCTAssertEqual(room.clients[2]?.me?.health, 15)
        room.advance(1.5)
        room.shoot(1, at: PlayerID(2), id: 2)
        XCTAssertEqual(room.clients[2]?.snapshot?.result?.outcome, .player(PlayerID(1)))
        XCTAssertEqual(room.clients[1]?.snapshot, room.clients[2]?.snapshot)
        room.route(room.host.returnToLobby(now: room.now))
        XCTAssertTrue(room.events[2]!.contains(.returnedToLobby))
        XCTAssertNil(room.clients[2]?.snapshot)
    }

    func testRematchFromResultsStartsFresh() throws {
        var room = LoopbackRoom()
        room.route(room.host.setConfig(MatchConfig(scoreLimit: 1)))
        try room.startTwoPlayerMatch()
        let firstMatch = room.clients[2]!.matchID
        room.route(room.host.endMatch(now: room.now))
        XCTAssertNotNil(room.clients[2]?.snapshot?.result)
        room.route(try room.host.startMatch(now: room.now))
        XCTAssertNotEqual(room.clients[2]?.matchID, firstMatch)
        XCTAssertNil(room.clients[2]?.snapshot?.result)
        XCTAssertEqual(room.events[2]?.filter { $0 == .matchStarted }.count, 2)
        room.link()
        room.advance(8)
        room.shoot(1, at: PlayerID(2), id: 1)
        XCTAssertEqual(room.clients[2]?.me?.health, 15, "Shot IDs restart with a new match")
    }

    func testReplayedEnvelopeIsIgnored() throws {
        var room = LoopbackRoom()
        try room.startTwoPlayerMatch()
        let shot = ShotReport(shotID: 1, weapon: .raptor, firedAt: room.now, claim: HitClaim(target: PlayerID(2), zone: .torso, identityConfidence: 1, snapshotAge: 0))
        let envelope = room.clients[1]!.outgoing(.shot(shot))
        room.transmit(1, envelope)
        room.transmit(1, envelope)
        XCTAssertEqual(room.host.engine?.player(PlayerID(2))?.health, 15)
        XCTAssertEqual(room.host.engine?.player(PlayerID(1))?.stats.shotsFired, 1)
    }

    func testReconnectKeepsSlotAndState() throws {
        var room = LoopbackRoom()
        try room.startTwoPlayerMatch()
        room.shoot(1, at: PlayerID(2), id: 1)
        room.dropped.insert(2)
        room.route(room.host.peerDisconnected(PeerID(2), now: room.now))
        XCTAssertEqual(room.clients[1]?.snapshot?.player(PlayerID(2))?.isConnected, false)
        room.advance(5)

        var client = room.clients[2]!
        client.prepareForReconnect(now: room.now - room.skew)
        let request = JoinRequest(nickname: "Player", accent: .blue, loadout: Loadout(), roomCode: "ABC234", resumeToken: client.resumeToken)
        room.clients[3] = client
        room.decoders[3] = FrameDecoder()
        room.send(3, .join(request))
        XCTAssertEqual(room.clients[3]?.playerID, PlayerID(2))
        XCTAssertEqual(room.clients[3]?.me?.health, 15)
        XCTAssertEqual(room.clients[3]?.me?.isConnected, true)
    }

    func testLateJoinRefusedDuringMatch() throws {
        var room = LoopbackRoom()
        try room.startTwoPlayerMatch()
        room.join(3)
        XCTAssertEqual(room.events[3], [.rejected(.matchInProgress)])
    }

    func testSilentPeerTimesOut() {
        var room = LoopbackRoom()
        room.join(1); room.join(2)
        room.dropped.insert(2)
        room.advance(7)
        XCTAssertNil(room.host.roster[PlayerID(2)])
        XCTAssertNotNil(room.host.roster[PlayerID(1)])
    }

    func testKickedPlayerCannotResume() {
        var room = LoopbackRoom()
        room.join(1); room.join(2)
        let token = room.clients[2]!.resumeToken
        room.route(room.host.kick(PlayerID(2), now: room.now))
        XCTAssertTrue(room.events[2]!.contains(.rejected(.kicked)))
        room.clients[3] = ClientSession(now: 0)
        room.decoders[3] = FrameDecoder()
        room.send(3, .join(JoinRequest(nickname: "X", accent: .blue, loadout: Loadout(), roomCode: "ABC234", resumeToken: token)))
        XCTAssertEqual(room.events[3], [.rejected(.kicked)])
    }

    func testGameplayFromUnjoinedPeerDisconnects() {
        var room = LoopbackRoom()
        room.clients[9] = ClientSession(now: 0)
        room.decoders[9] = FrameDecoder()
        room.send(9, .setReady(true))
        XCTAssertTrue(room.dropped.contains(9))
    }

    func testLeavingMidMatchForfeits() throws {
        var room = LoopbackRoom()
        try room.startTwoPlayerMatch()
        room.send(2, .leave)
        XCTAssertEqual(room.clients[1]?.snapshot?.result?.outcome, .player(PlayerID(1)))
    }

    func testCountdownWaitsUntilPhonesLocateEachOther() throws {
        var room = LoopbackRoom()
        room.join(1); room.join(2)
        room.send(2, .setReady(true))
        room.route(try room.host.startMatch(now: room.now))
        room.advance(10)
        XCTAssertEqual(room.clients[2]?.snapshot?.phase, .linking([]))
        room.send(2, .linked([PlayerID(1)]))
        XCTAssertEqual(room.clients[1]?.snapshot?.phase, .linking([PlayerID(2)]))
        room.send(1, .linked([PlayerID(2)]))
        guard case .countdown = room.clients[2]?.snapshot?.phase else { return XCTFail("Everyone is linked") }

        room.route(room.host.endMatch(now: room.now))
        room.route(try room.host.startMatch(now: room.now))
        XCTAssertEqual(room.clients[2]?.snapshot?.phase, .linking([]), "A rematch links again")
        room.route(room.host.skipLinking(now: room.now))
        guard case .countdown = room.clients[2]?.snapshot?.phase else { return XCTFail("The host may start anyway") }
    }

    func testSpaceDataReachesOnlyItsOwnSpace() throws {
        var room = LoopbackRoom()
        let space = UUID()
        room.join(1); room.join(2)
        room.send(2, .setSpace(space))
        XCTAssertNil(room.host.roster[PlayerID(2)]?.space)
        room.send(2, .setReady(true))
        room.route(try room.host.startMatch(now: room.now))
        room.send(2, .setSpace(space))
        XCTAssertEqual(room.clients[1]?.lobby?.roster.last?.space, space)

        let chunk = SpaceChunk.split(Data([1]), generation: room.host.spaceGeneration, origin: PlayerID(1), transfer: 1, isCritical: true)[0]
        let relayed = try XCTUnwrap(room.host.relay(chunk, from: PeerID(2)))
        XCTAssertEqual(relayed.chunk.origin, PlayerID(2), "The origin comes from the connection")
        XCTAssertEqual(relayed.peers, [PeerID(1)])
        XCTAssertNil(room.host.relay(chunk, from: PeerID(9)))
        var old = chunk
        old.generation -= 1
        XCTAssertNil(room.host.relay(old, from: PeerID(2)))
    }

    func testRematchKeepsTheSpaceUntilSomeoneNewJoins() throws {
        var room = LoopbackRoom()
        let spaces = [UUID(), UUID()]
        room.join(1); room.join(2)
        room.send(2, .setReady(true))
        room.route(try room.host.startMatch(now: room.now))
        XCTAssertEqual(room.clients[2]?.lobby?.spaceGeneration, 1)
        room.send(1, .setSpace(spaces[0])); room.send(2, .setSpace(spaces[1]))
        room.route(room.host.endMatch(now: room.now))
        let chunk = SpaceChunk.split(Data([1]), generation: 1, origin: PlayerID(1), transfer: 1, isCritical: true)[0]
        XCTAssertEqual(room.host.relay(chunk, from: PeerID(1))?.peers, [PeerID(2)], "The map keeps growing between matches")

        room.route(try room.host.startMatch(now: room.now))
        XCTAssertEqual(room.clients[2]?.lobby?.spaceGeneration, 1, "A rematch needs no new scan")
        XCTAssertEqual(room.clients[2]?.lobby?.roster.map(\.space), spaces)

        room.route(room.host.rescan(now: room.now))
        XCTAssertEqual(room.clients[2]?.lobby?.spaceGeneration, 2)
        XCTAssertEqual(room.clients[2]?.lobby?.roster.map(\.space), [nil, nil])
        XCTAssertEqual(room.clients[2]?.snapshot?.phase, .linking([]))
        XCTAssertNil(room.host.relay(chunk, from: PeerID(1)), "Data from the old space is dropped")

        room.send(1, .setSpace(spaces[0])); room.send(2, .setSpace(spaces[1]))
        room.route(room.host.endMatch(now: room.now))
        room.route(room.host.returnToLobby(now: room.now))
        room.join(3)
        var current = chunk
        current.generation = 2
        XCTAssertEqual(room.host.relay(current, from: PeerID(1))?.peers, [PeerID(2)], "The newcomer has no space yet")
        room.send(2, .setReady(true)); room.send(3, .setReady(true))
        room.route(try room.host.startMatch(now: room.now))
        XCTAssertEqual(room.clients[3]?.lobby?.spaceGeneration, 3)
    }

    func testSpaceDataSurvivesTheWireInterleaved() throws {
        let a = Data((0..<100_000).map { UInt8(truncatingIfNeeded: $0) }), b = Data(repeating: 7, count: 40_000)
        let first = SpaceChunk.split(a, generation: 9, origin: PlayerID(1), transfer: 3, isCritical: true)
        let second = SpaceChunk.split(b, generation: 9, origin: PlayerID(2), transfer: 3, isCritical: false)
        XCTAssertEqual(first.count, 7)
        XCTAssertTrue(SpaceChunk.split(Data(), generation: 9, origin: PlayerID(1), transfer: 1, isCritical: true).isEmpty)
        var stream = Data()
        for i in first.indices {
            stream += try FrameCodec.encode(first[i])
            if i < second.count { stream += try FrameCodec.encode(second[i]) }
        }
        var decoder = FrameDecoder(), assembler = SpaceAssembler(), received: [Data] = []
        for case .space(let chunk) in try decoder.append(stream) { if let data = assembler.add(chunk) { received.append(data) } }
        XCTAssertEqual(received, [b, a])
        XCTAssertNil(assembler.add(first[2]), "A missing piece discards the update")
    }

    func testBusyConnectionSkipsWholeOptionalUpdates() {
        func update(_ transfer: UInt32, critical: Bool) -> [SpaceChunk] {
            SpaceChunk.split(Data(count: 150_000), generation: 1, origin: PlayerID(1), transfer: transfer, isCritical: critical)
        }
        var queue = SpaceQueue()
        for chunk in update(1, critical: true) + update(2, critical: false) + update(3, critical: true) { queue.enqueue(chunk) }
        var sent: [UInt32: Int] = [:]
        while let chunk = queue.next() { sent[chunk.transfer, default: 0] += 1 }
        XCTAssertEqual(sent, [1: 10, 3: 10])
        update(4, critical: false).forEach { queue.enqueue($0) }
        XCTAssertNotNil(queue.next(), "Optional updates flow again once the queue is empty")
    }
}
