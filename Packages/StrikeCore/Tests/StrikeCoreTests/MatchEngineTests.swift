import XCTest
@testable import StrikeCore

final class MatchEngineTests: XCTestCase {
    private let a = PlayerID(1), b = PlayerID(2), c = PlayerID(3)
    private var nextShot: UInt32 = 0

    private func entry(_ id: PlayerID, _ team: Team = .alpha, _ loadout: Loadout = Loadout(primary: .raptor)) -> RosterEntry {
        RosterEntry(id: id, nickname: "N\(id.rawValue)", accent: .amber, team: team, loadout: loadout)
    }

    /// Active from t=5; spawn protection ends at t=7.
    private func engine(_ config: MatchConfig = MatchConfig(), players: [RosterEntry]? = nil) -> MatchEngine {
        var engine = MatchEngine(config: config, roster: players ?? [entry(a), entry(b), entry(c)], now: 0)
        XCTAssertEqual(engine.tick(now: 5), [.phaseChanged(.active(endsAt: 5 + config.duration))])
        return engine
    }

    private func shot(_ target: PlayerID?, at time: TimeInterval, weapon: WeaponID = .raptor, zone: HitZone = .torso,
                      confidence: Double = 0.9, age: TimeInterval = 0.05) -> ShotReport {
        nextShot += 1
        let claim = target.map { HitClaim(target: $0, zone: zone, identityConfidence: confidence, snapshotAge: age) }
        return ShotReport(shotID: nextShot, weapon: weapon, firedAt: time, claim: claim)
    }

    private func rejection(_ events: [MatchEvent]) -> ShotRejection? {
        for case .shotRejected(_, _, let reason) in events { return reason }
        return nil
    }

    func testDamageEliminationAndRespawn() {
        var e = engine()
        XCTAssertEqual(e.handleShot(shot(b, at: 10), from: a, now: 10),
                       [.damage(shooter: a, target: b, weapon: .raptor, amount: 85, zone: .torso, remaining: 15)])
        let kill = e.handleShot(shot(b, at: 12), from: a, now: 12)
        XCTAssertEqual(kill.last, .elimination(shooter: a, target: b, weapon: .raptor, assists: []))
        XCTAssertEqual(e.player(b)?.isAlive, false)
        XCTAssertEqual(e.player(b)?.stats.damageReceived, 100, "Overkill is not counted")
        XCTAssertEqual(e.player(a)?.stats.eliminations, 1)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 14), from: a, now: 14)), .targetEliminated)
        XCTAssertEqual(rejection(e.handleShot(shot(a, at: 14), from: b, now: 14)), .shooterEliminated)
        XCTAssertEqual(e.tick(now: 16.9), [])
        XCTAssertEqual(e.tick(now: 17), [.respawn(b)])
        XCTAssertEqual(e.player(b)?.health, 100)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 18), from: a, now: 18)), .targetProtected)
    }

    func testAssistCreditedInsideWindow() {
        var e = engine()
        _ = e.handleShot(shot(b, at: 10), from: a, now: 10)
        let events = e.handleShot(shot(b, at: 12), from: c, now: 12)
        XCTAssertEqual(events.last, .elimination(shooter: c, target: b, weapon: .raptor, assists: [a]))
        XCTAssertEqual(e.player(a)?.stats.assists, 1)
    }

    func testDuplicateShotRejected() {
        var e = engine()
        let report = shot(b, at: 10)
        XCTAssertNil(rejection(e.handleShot(report, from: a, now: 10)))
        XCTAssertEqual(rejection(e.handleShot(report, from: a, now: 10.1)), .duplicate)
        XCTAssertEqual(e.player(b)?.health, 15)
    }

    func testStaleLowConfidenceAndUnknownTargetsRejected() {
        var e = engine()
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 10, age: 0.6), from: a, now: 10)), .staleTracking)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 12, age: -1), from: a, now: 12)), .staleTracking)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 14, confidence: 0.3), from: a, now: 14)), .lowConfidence)
        XCTAssertEqual(rejection(e.handleShot(shot(PlayerID(6), at: 16), from: a, now: 16)), .unknownTarget)
        XCTAssertEqual(rejection(e.handleShot(shot(a, at: 18), from: a, now: 18)), .selfTarget)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 20), from: PlayerID(5), now: 20)), .unknownShooter)
        XCTAssertEqual(e.player(b)?.health, 100)
    }

    func testTimestampAndFireRateValidation() {
        var e = engine()
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 20), from: a, now: 10)), .badTimestamp)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 7), from: a, now: 10)), .badTimestamp)
        XCTAssertNil(rejection(e.handleShot(shot(nil, at: 10), from: a, now: 10)))
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 10.5), from: a, now: 10.5)), .fireRateExceeded)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 12, weapon: .k9), from: a, now: 12)), .weaponNotInLoadout)
    }

    func testHostTracksAmmoAndReload() {
        var e = engine()
        for i in 0..<5 { XCTAssertNil(rejection(e.handleShot(shot(nil, at: 10 + Double(i) * 2), from: a, now: 10 + Double(i) * 2))) }
        let dry = e.handleShot(shot(b, at: 20), from: a, now: 20)
        XCTAssertEqual(rejection(dry), .outOfAmmo)
        XCTAssertEqual(dry.last, .ammoSync(player: a, weapon: .raptor, ammo: AmmoCount(magazine: 0, reserve: 20)))
        e.startReload(a, weapon: .raptor, at: 21, now: 21)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 22), from: a, now: 22)), .reloading)
        XCTAssertNil(rejection(e.handleShot(shot(b, at: 24), from: a, now: 24)))
        XCTAssertEqual(e.ammo(of: a, weapon: .raptor), AmmoCount(magazine: 4, reserve: 15))
    }

    func testCancelledReloadDoesNotRefill() {
        var e = engine()
        for i in 0..<5 { _ = e.handleShot(shot(nil, at: 10 + Double(i) * 2), from: a, now: 10 + Double(i) * 2) }
        e.startReload(a, weapon: .raptor, at: 20, now: 20)
        e.cancelReload(a, weapon: .raptor, at: 20.5, now: 20.5)
        XCTAssertEqual(rejection(e.handleShot(shot(b, at: 26), from: a, now: 26)), .outOfAmmo)
    }

    func testFreeForAllScoreLimit() {
        var e = engine(MatchConfig(scoreLimit: 1))
        _ = e.handleShot(shot(b, at: 10), from: a, now: 10)
        let events = e.handleShot(shot(b, at: 12), from: a, now: 12)
        XCTAssertEqual(events.last, .phaseChanged(.ended))
        XCTAssertEqual(e.result?.outcome, .player(a))
        XCTAssertEqual(e.result?.mvp, a)
        XCTAssertEqual(rejection(e.handleShot(shot(c, at: 14), from: a, now: 14)), .matchNotActive)
    }

    func testTimerEndsMatchInDraw() {
        var e = engine(MatchConfig(duration: 60))
        XCTAssertEqual(e.tick(now: 64.9), [])
        XCTAssertEqual(e.tick(now: 65), [.phaseChanged(.ended)])
        XCTAssertEqual(e.result?.outcome, .draw)
        XCTAssertEqual(e.result?.playedDuration ?? 0, 60, accuracy: 0.001)
        XCTAssertNil(e.result?.mvp)
    }

    func testPauseFreezesTimerAndRespawn() {
        var e = engine(MatchConfig(duration: 60))
        _ = e.handleShot(shot(b, at: 10), from: a, now: 10)
        _ = e.handleShot(shot(b, at: 12), from: a, now: 12)
        XCTAssertEqual(e.pause(now: 13), [.phaseChanged(.paused(remaining: 52))])
        XCTAssertEqual(rejection(e.handleShot(shot(c, at: 14), from: a, now: 14)), .matchNotActive)
        XCTAssertEqual(e.tick(now: 100), [])
        XCTAssertEqual(e.resume(now: 113), [.phaseChanged(.active(endsAt: 165))])
        XCTAssertEqual(e.tick(now: 116.9), [])
        XCTAssertEqual(e.tick(now: 117), [.respawn(b)])
    }

    func testPauseDuringCountdownRestartsIt() {
        var e = MatchEngine(config: MatchConfig(duration: 60), roster: [entry(a), entry(b)], now: 0)
        XCTAssertEqual(e.pause(now: 2), [.phaseChanged(.paused(remaining: 60))])
        XCTAssertEqual(e.tick(now: 50), [])
        XCTAssertEqual(e.resume(now: 50), [.phaseChanged(.countdown(startsAt: 55))])
        XCTAssertEqual(e.tick(now: 55), [.phaseChanged(.active(endsAt: 115))])
    }

    func testTeamRules() {
        let players = [entry(a, .alpha), entry(b, .bravo), entry(c, .alpha)]
        var e = engine(MatchConfig(mode: .teamDeathmatch, scoreLimit: 1), players: players)
        XCTAssertEqual(rejection(e.handleShot(shot(c, at: 10), from: a, now: 10)), .friendlyFire)
        _ = e.handleShot(shot(b, at: 12), from: a, now: 12)
        _ = e.handleShot(shot(b, at: 14), from: c, now: 14)
        XCTAssertEqual(e.alphaScore, 1)
        XCTAssertEqual(e.result?.outcome, .team(.alpha))
        XCTAssertEqual(e.result?.isVictory(for: c), true)
        XCTAssertEqual(e.result?.isVictory(for: b), false)
    }

    func testFriendlyFireDoesNotScore() {
        var config = MatchConfig(mode: .teamDeathmatch, scoreLimit: 5)
        config.friendlyFire = true
        var e = engine(config, players: [entry(a, .alpha), entry(b, .bravo), entry(c, .alpha)])
        _ = e.handleShot(shot(c, at: 10), from: a, now: 10)
        _ = e.handleShot(shot(c, at: 12), from: a, now: 12)
        XCTAssertEqual(e.player(c)?.isAlive, false)
        XCTAssertEqual(e.alphaScore, 0)
        XCTAssertEqual(e.player(a)?.stats.eliminations, 0)
    }

    func testLastPlayerStanding() {
        var e = engine(MatchConfig(mode: .lastPlayerStanding, scoreLimit: 1))
        _ = e.handleShot(shot(b, at: 10), from: a, now: 10)
        _ = e.handleShot(shot(b, at: 12), from: a, now: 12)
        XCTAssertTrue(e.phase.isActive, "Score limit does not apply")
        XCTAssertEqual(e.tick(now: 60), [], "No respawn")
        _ = e.handleShot(shot(c, at: 61), from: a, now: 61)
        _ = e.handleShot(shot(c, at: 63), from: a, now: 63)
        XCTAssertEqual(e.result?.outcome, .player(a))
    }

    func testGunGameHandsOutWeaponsInOrder() {
        var e = engine(MatchConfig(mode: .gunGame, duration: 3000, scoreLimit: 1), players: [entry(a), entry(b)])
        XCTAssertEqual(Set(GameMode.ladder), Set(WeaponID.allCases), "Every weapon appears once")
        XCTAssertEqual(GameMode.ladder.count, WeaponID.allCases.count)
        var now = 10.0
        for (step, weapon) in GameMode.ladder.enumerated() {
            XCTAssertTrue(e.phase.isActive, "The score limit does not apply")
            XCTAssertEqual(e.player(a)?.loadout.weapons, [weapon])
            XCTAssertEqual(rejection(e.handleShot(shot(nil, at: now, weapon: weapon == .p12 ? .vx4 : .p12), from: a, now: now)), .weaponNotInLoadout)
            while e.player(a)?.stats.eliminations == step {
                now += 2
                XCTAssertNil(rejection(e.handleShot(shot(b, at: now, weapon: weapon), from: a, now: now)))
            }
            now += 8
            _ = e.tick(now: now)
            now += 3
        }
        XCTAssertEqual(e.result?.outcome, .player(a))
        XCTAssertEqual(e.player(b)?.loadout.weapons, [GameMode.ladder[0]])
    }

    func testLoadoutChangesAtTheNextRespawn() {
        var e = engine()
        e.setNextLoadout(Loadout(primary: .breach, secondary: .magnus), for: b)
        XCTAssertEqual(e.player(b)?.loadout.primary, .raptor)
        _ = e.handleShot(shot(b, at: 10), from: a, now: 10)
        _ = e.handleShot(shot(b, at: 12), from: a, now: 12)
        _ = e.tick(now: 17)
        XCTAssertEqual(e.player(b)?.loadout.primary, .breach)
        XCTAssertEqual(e.ammo(of: b, weapon: .magnus)?.magazine, 7)
        XCTAssertNil(e.ammo(of: b, weapon: .raptor))
    }

    func testStreaksAndAwards() throws {
        var e = engine()
        for (i, target) in [b, c].enumerated() {
            let at = 10 + Double(i) * 4
            _ = e.handleShot(shot(target, at: at), from: a, now: at)
            _ = e.handleShot(shot(target, at: at + 2), from: a, now: at + 2)
        }
        XCTAssertEqual(e.player(a)?.stats.streak, 2)
        _ = e.tick(now: 25)
        _ = e.handleShot(shot(a, at: 30), from: b, now: 30)
        _ = e.handleShot(shot(a, at: 32), from: b, now: 32)
        XCTAssertEqual(e.player(a)?.stats.streak, 0)
        XCTAssertEqual(e.player(a)?.stats.bestStreak, 2)
        _ = e.endMatch()
        let awards = try XCTUnwrap(e.result).awards
        XCTAssertEqual(awards.first { $0.award == .unstoppable }?.player, a)
        XCTAssertEqual(awards.first { $0.award == .heavyHitter }?.detail, "200 DAMAGE")
        XCTAssertNil(awards.first { $0.award == .survivor }, "All three were out once")
        XCTAssertNil(awards.first { $0.award == .teamPlayer })
    }

    func testDisconnectGraceThenForfeitEndsMatch() {
        var e = engine(players: [entry(a), entry(b)])
        e.setConnected(false, player: b, now: 10)
        XCTAssertEqual(e.tick(now: 30), [])
        e.setConnected(true, player: b, now: 31)
        XCTAssertEqual(e.tick(now: 80), [])
        e.setConnected(false, player: b, now: 80)
        XCTAssertEqual(e.tick(now: 110), [.forfeit(b), .phaseChanged(.ended)])
        XCTAssertEqual(e.result?.outcome, .player(a))
    }
}
