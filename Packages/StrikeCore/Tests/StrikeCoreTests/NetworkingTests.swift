import XCTest
@testable import StrikeCore

/// In-memory network connecting real host and client logic through encoded bytes.
struct LoopbackRoom {
    var host = HostCoordinator(roomName: "Test", roomCode: "ABC234", markerSet: MarkerSetID(rawValue: "ABCDE")!)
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
        for decoded in try! decoder.append(try! FrameCodec.encode(envelope)) {
            route(host.receive(decoded, from: PeerID(peer), now: now))
        }
    }

    mutating func route(_ outputs: [HostOutput]) {
        for output in outputs {
            switch output {
            case .send(let peer, let envelope):
                guard !dropped.contains(peer.rawValue) else { continue }
                for decoded in try! decoders[peer.rawValue]!.append(try! FrameCodec.encode(envelope)) {
                    let new = clients[peer.rawValue]!.receive(decoded, now: now - skew)
                    events[peer.rawValue, default: []] += new
                }
            case .disconnect(let peer):
                dropped.insert(peer.rawValue)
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
        advance(8)
    }
}

final class NetworkingTests: XCTestCase {
    func testEveryMessageRoundTrips() throws {
        let lobby = LobbyState(roomName: "R", config: MatchConfig(), roster: [], markerSet: .random(), isMatchOpen: false)
        var engine = MatchEngine(config: MatchConfig(), roster: [], now: 0)
        let messages: [Message] = [
            .join(JoinRequest(nickname: "A", accent: .amber, loadout: Loadout(), roomCode: "ABC234", resumeToken: "t")),
            .setReady(true), .setTeam(.bravo), .setLoadout(Loadout()), .requestPause, .leave, .ping(sentAt: 1),
            .shot(ShotReport(shotID: 1, weapon: .vx4, firedAt: 2, claim: HitClaim(target: PlayerID(2), zone: .arm, identityConfidence: 0.7, snapshotAge: 0.1, distance: 4))),
            .reloadStarted(.k9, at: 1), .reloadCancelled(.k9, at: 2), .pong(sentAt: 1, hostTime: 5),
            .welcome(Welcome(playerID: PlayerID(1), resumeToken: "t", matchID: 9, lobby: lobby, snapshot: engine.snapshot())),
            .rejected(.roomFull), .lobby(lobby), .snapshot(engine.snapshot()), .hostClosing,
            .events([.respawn(PlayerID(1)), .phaseChanged(.active(endsAt: 3)), .elimination(shooter: PlayerID(1), target: PlayerID(2), weapon: .p12, assists: [PlayerID(3)])])
        ]
        var decoder = FrameDecoder()
        for (i, message) in messages.enumerated() {
            let envelope = Envelope(matchID: 7, sender: 1, sequence: UInt32(i + 1), message: message)
            XCTAssertEqual(try decoder.append(try FrameCodec.encode(envelope)), [envelope])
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
        var received: [Envelope] = []
        for byte in bytes { received += try decoder.append(Data([byte])) }
        XCTAssertEqual(received, [a, b])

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
}
