import XCTest
@testable import StrikeCore

final class SkillTests: XCTestCase {
    private let a = PlayerID(1), b = PlayerID(2)

    private func engine(_ skillA: SkillID, _ skillB: SkillID = .radar, mode: GameMode = .freeForAll) -> MatchEngine {
        var config = MatchConfig(mode: mode)
        config.countdown = 0
        config.spawnProtection = 0
        var engine = MatchEngine(config: config, roster: [
            RosterEntry(id: a, nickname: "A", accent: .amber, team: .alpha, loadout: Loadout(primary: .vx4, skill: skillA)),
            RosterEntry(id: b, nickname: "B", accent: .blue, team: .bravo, loadout: Loadout(primary: .vx4, skill: skillB))
        ], now: 0)
        _ = engine.tick(now: 0)
        return engine
    }

    private func run(_ engine: inout MatchEngine, from start: TimeInterval, to end: TimeInterval) {
        var now = start
        while now < end {
            now += 0.05
            _ = engine.tick(now: now)
        }
    }

    private var shotID: UInt32 = 0
    private func shoot(_ engine: inout MatchEngine, from shooter: PlayerID, at target: PlayerID, now: TimeInterval, weapon: WeaponID = .vx4) -> [MatchEvent] {
        shotID += 1
        let claim = HitClaim(target: target, zone: .torso, identityConfidence: 1, snapshotAge: 0, distance: 3)
        return engine.handleShot(ShotReport(shotID: shotID, weapon: weapon, firedAt: now, claim: claim), from: shooter, now: now)
    }

    func testSkillsChargeWithTimeAndCannotBeUsedEarly() {
        var e = engine(.shield)
        XCTAssertEqual(e.useSkill(a, now: 0.1), [])
        run(&e, from: 0, to: 20)
        XCTAssertEqual(e.player(a)?.skillCharge ?? 0, 0.5, accuracy: 0.02)
        run(&e, from: 20, to: 41)
        XCTAssertEqual(e.useSkill(a, now: 41), [.skillUsed(a, .shield)])
        XCTAssertEqual(e.player(a)?.skillCharge, 0)
        XCTAssertEqual(e.useSkill(a, now: 41.1), [])
    }

    func testHitsChargeFaster() {
        var e = engine(.shield)
        for i in 0..<4 { _ = shoot(&e, from: a, at: b, now: 1 + Double(i) * 0.2) }
        XCTAssertGreaterThan(e.player(a)?.skillCharge ?? 0, 0.3)
        XCTAssertLessThan(e.player(b)?.skillCharge ?? 1, 0.1)
    }

    func testShieldTakesTheHitsAndRunsOut() {
        var e = engine(.shield)
        run(&e, from: 0, to: 41)
        _ = e.useSkill(a, now: 41)
        XCTAssertEqual(shoot(&e, from: b, at: a, now: 41.2), [.shieldHit(shooter: b, target: a, absorbed: 24, remaining: 26)])
        XCTAssertEqual(e.player(a)?.health, 100)
        _ = shoot(&e, from: b, at: a, now: 41.4)
        XCTAssertEqual(shoot(&e, from: b, at: a, now: 41.6), [.shieldHit(shooter: b, target: a, absorbed: 2, remaining: 0),
                                                              .damage(shooter: b, target: a, weapon: .vx4, amount: 22, zone: .torso, remaining: 78)])
        run(&e, from: 41.6, to: 90)
        _ = e.useSkill(a, now: 90)
        run(&e, from: 90, to: 98.2)
        XCTAssertEqual(e.player(a)?.shield, 0, "An unused shield ends as well")
    }

    func testHealRestoresHealthOverTime() {
        var e = engine(.heal)
        run(&e, from: 0, to: 46)
        for i in 0..<3 { _ = shoot(&e, from: b, at: a, now: 46 + Double(i) * 0.2) }
        XCTAssertEqual(e.player(a)?.health, 28)
        run(&e, from: 46.4, to: 47)
        _ = e.useSkill(a, now: 47)
        run(&e, from: 47, to: 49)
        XCTAssertEqual(Double(e.player(a)?.health ?? 0), 58, accuracy: 12)
        run(&e, from: 49, to: 52)
        XCTAssertEqual(Double(e.player(a)?.health ?? 0), 88, accuracy: 2)
    }

    func testOverchargeIsAcceptedByTheHost() {
        var e = engine(.overcharge)
        run(&e, from: 0, to: 46)
        func rapid(_ start: TimeInterval) -> Int {
            (0..<40).filter { i in
                shotID += 1
                let now = start + Double(i) * 0.075
                return e.handleShot(ShotReport(shotID: shotID, weapon: .vx4, firedAt: now), from: a, now: now).isEmpty
            }.count
        }
        _ = e.useSkill(a, now: 46)
        XCTAssertEqual(rapid(46), 40, "Faster, and more rounds than a magazine holds")
        run(&e, from: 49, to: 60)
        XCTAssertLessThan(rapid(60), 30)
    }

    func testJammerHitsOpponentsOnly() {
        var e = engine(.jammer)
        run(&e, from: 0, to: 46)
        _ = e.useSkill(a, now: 46)
        XCTAssertEqual(e.player(b)?.jammedUntil, 50)
        XCTAssertEqual(e.player(a)?.jammedUntil, 0)
    }

    func testPauseDoesNotEatTheSkill() {
        var e = engine(.cloak)
        run(&e, from: 0, to: 41)
        _ = e.useSkill(a, now: 41)
        _ = e.pause(now: 42)
        _ = e.resume(now: 102)
        XCTAssertEqual(e.player(a)?.isUsing(.cloak, at: 108), true)
        XCTAssertEqual(e.player(a)?.isUsing(.cloak, at: 110), false)
    }

    func testEliminationEndsTheSkill() {
        var e = engine(.cloak)
        run(&e, from: 0, to: 41)
        _ = e.useSkill(a, now: 41)
        for i in 0..<5 { _ = shoot(&e, from: b, at: a, now: 41.2 + Double(i) * 0.2) }
        XCTAssertEqual(e.player(a)?.isAlive, false)
        XCTAssertEqual(e.player(a)?.isUsing(.cloak, at: 42.5), false)
    }

    func testAttachmentsCountOnTheHost() {
        var loadout = Loadout(primary: .vx4)
        loadout[fitting: .vx4] = Fitting([.heavyAction, .fastMagazine])
        var config = MatchConfig()
        config.countdown = 0
        config.spawnProtection = 0
        var e = MatchEngine(config: config, roster: [RosterEntry(id: a, nickname: "A", accent: .amber, team: .alpha, loadout: loadout),
                                                     RosterEntry(id: b, nickname: "B", accent: .blue, team: .bravo, loadout: Loadout())], now: 0)
        _ = e.tick(now: 0)
        XCTAssertEqual(e.ammo(of: a, weapon: .vx4)?.magazine, 26)
        XCTAssertEqual(shoot(&e, from: a, at: b, now: 1), [.damage(shooter: a, target: b, weapon: .vx4, amount: 27, zone: .torso, remaining: 73)])
        e.startReload(a, weapon: .vx4, at: 1.2, now: 1.2)
        _ = shoot(&e, from: a, at: b, now: 2.9)
        XCTAssertEqual(e.ammo(of: a, weapon: .vx4)?.magazine, 25, "The quicker reload is done in time")
    }

    func testHostFollowsShellByShellReloads() {
        var ledger = AmmoLedger(loadout: Loadout(primary: .breach), catalog: .standard)
        for i in 0..<6 { XCTAssertNil(ledger.consume(.breach, at: Double(i))) }
        ledger.startReload(.breach, at: 6)
        XCTAssertEqual(ledger.consume(.breach, at: 6.2), .reloading)
        ledger.cancelReload(.breach, at: 7.1)
        XCTAssertEqual(ledger.ammo(for: .breach), AmmoCount(magazine: 2, reserve: 22))
        XCTAssertNil(ledger.consume(.breach, at: 7.1))
        ledger.startReload(.breach, at: 8)
        XCTAssertNil(ledger.consume(.breach, at: 20))
        XCTAssertEqual(ledger.ammo(for: .breach), AmmoCount(magazine: 5, reserve: 17))
    }

    func testBotsUseTheirSkills() {
        XCTAssertEqual(Set((0..<12).map { BotClient(seed: $0, now: 0).choice }).count, SkillID.allCases.count)
    }
}
