import XCTest
@testable import StrikeCore

final class ProgressTests: XCTestCase {
    private let a = PlayerID(1), b = PlayerID(2), c = PlayerID(3)

    private func announcer(_ mode: GameMode = .freeForAll) -> Announcer {
        let players = [a, b, c].map {
            PlayerState(entry: RosterEntry(id: $0, nickname: "N", accent: .amber, team: .alpha, loadout: Loadout()), health: 100)
        }
        return Announcer(me: a, mode: mode, players: players)
    }

    private func eliminate(_ announcer: inout Announcer, _ shooter: PlayerID, _ target: PlayerID, at now: TimeInterval) -> [Announcement] {
        announcer.elimination(shooter: shooter, target: target, isTeamKill: false, now: now)
    }

    func testOwnEliminations() {
        var x = announcer()
        XCTAssertEqual(eliminate(&x, a, b, at: 0), [.firstElimination])
        XCTAssertEqual(eliminate(&x, a, c, at: 3), [.multi(2)])
        XCTAssertEqual(eliminate(&x, a, b, at: 20), [.streak(3)])
        XCTAssertEqual(eliminate(&x, b, a, at: 25), [.ownStreakEnded(3)])
        XCTAssertEqual(eliminate(&x, a, b, at: 40), [.revenge])
    }

    func testLeadAndOtherPlayers() {
        var x = announcer()
        XCTAssertEqual(eliminate(&x, b, c, at: 0), [])
        XCTAssertEqual(eliminate(&x, a, c, at: 10), [], "Level is not a lead")
        XCTAssertEqual(eliminate(&x, a, c, at: 30), [.tookLead])
        XCTAssertEqual(eliminate(&x, a, c, at: 50), [.streak(3)], "Already leading")
        _ = eliminate(&x, b, c, at: 60)
        XCTAssertEqual(eliminate(&x, b, c, at: 70), [.enemyStreak(b, 3)])
        XCTAssertEqual(x.elimination(shooter: a, target: b, isTeamKill: true, now: 90), [])
    }

    func testGunGameNamesTheNextWeapon() {
        var x = announcer(.gunGame)
        XCTAssertEqual(eliminate(&x, a, b, at: 0).first, .nextWeapon(GameMode.ladder[1], step: 2))
        XCTAssertEqual(Announcement.nextWeapon(.vx4, step: 2).text(names: [:]), "VX-4 · 2/10")
    }

    func testLastMinuteIsCalledOnce() {
        var x = announcer()
        XCTAssertEqual([61, 60.2, 59.9, 59, 0].map { x.tick(remaining: $0) }, [nil, nil, .minuteLeft, nil, nil])
        var short = announcer()
        XCTAssertNil(short.tick(remaining: 50))
    }

    func testLevels() {
        XCTAssertEqual(CareerLevel(experience: 0).level, 1)
        XCTAssertEqual(CareerLevel(experience: 499).level, 1)
        XCTAssertEqual(CareerLevel(experience: 500).level, 2)
        XCTAssertEqual(CareerLevel(experience: 1000).progress, 0.5, accuracy: 1e-9)
        XCTAssertEqual(CareerLevel(experience: 1000).toNextLevel, 500)
        XCTAssertEqual(CareerLevel(experience: 1500).title, "SCOUT")
        XCTAssertEqual(CareerLevel.experience(eliminations: 3, assists: 1, hits: 10, isVictory: true), 750)
    }

    func testShotLogExplainsMisses() {
        var log = ShotLog()
        for r: ShotResolution in [.miss, .headArea, .headArea, .unidentifiedTarget] { log.add(r) }
        XCTAssertEqual(log.fired, 4)
        XCTAssertEqual(log.reasons.first?.title, "HEAD")
        XCTAssertEqual(log.reasons.map(\.count), [2, 1, 1])
    }

    func testBotsFinishAGunGameStep() throws {
        var now = 0.0
        var host = HostCoordinator(roomName: "Bots", roomCode: "ABC234", config: MatchConfig(mode: .gunGame, duration: 120))
        var bots: [Int: BotClient] = [:]
        var rejections: Set<ShotRejection> = []
        func deliver(_ outputs: [HostOutput]) {
            for case .send(let peer, let envelope) in outputs {
                if case .events(let events) = envelope.message { for case .shotRejected(_, _, let reason) in events { rejections.insert(reason) } }
                bots[peer.rawValue]?.receive(envelope, now: now)
            }
        }
        for i in 1...3 {
            bots[i] = BotClient(seed: UInt64(i), skill: 0.8, now: now)
            deliver(host.receive(bots[i]!.join(roomCode: "ABC234", nickname: "BOT \(i)"), from: PeerID(i), now: now))
        }
        while now < 140, host.engine?.phase != .ended {
            now += 0.05
            for i in 1...3 { for envelope in bots[i]!.update(now: now) { deliver(host.receive(envelope, from: PeerID(i), now: now)) } }
            if host.startProblem() == nil { deliver(try host.startMatch(now: now)) }
            deliver(host.tick(now: now))
        }
        let players = try XCTUnwrap(host.engine?.players)
        XCTAssertGreaterThan(players.map(\.stats.eliminations).max() ?? 0, 1)
        for p in players { XCTAssertEqual(p.loadout.primary, GameMode.ladder[min(9, p.stats.eliminations)]) }
        XCTAssertTrue(rejections.isSubset(of: [.targetProtected, .targetEliminated]), "\(rejections)")
    }
}
