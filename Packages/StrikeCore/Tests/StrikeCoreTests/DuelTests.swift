import XCTest
@testable import StrikeCore

final class DuelTests: XCTestCase {
    private let a = PlayerID(1), b = PlayerID(2), c = PlayerID(3)
    private var nextShot: UInt32 = 0

    private func engine(_ ids: [PlayerID], requiresLink: Bool = false, _ change: (inout MatchConfig) -> Void = { _ in }) -> MatchEngine {
        var config = MatchConfig(mode: .duel)
        change(&config)
        let roster = ids.map { RosterEntry(id: $0, nickname: "N\($0.rawValue)", accent: .amber, team: .alpha, loadout: Loadout(primary: .raptor, skill: .heal)) }
        return MatchEngine(config: config, roster: roster, requiresLink: requiresLink, now: 0)
    }

    /// Ends the shopping and the countdown. Returns when the round began.
    private func begin(_ e: inout MatchEngine, _ now: TimeInterval) -> TimeInterval {
        for p in e.players { _ = e.setDoneShopping(true, for: p.id) }
        XCTAssertEqual(e.tick(now: now), [.phaseChanged(.countdown(startsAt: now + DuelRule.countdown))])
        XCTAssertEqual(e.tick(now: now + 4), [.phaseChanged(.active(endsAt: now + 4 + e.config.roundDuration))])
        return now + 4
    }

    /// Shoots until the target is out.
    private func win(_ e: inout MatchEngine, _ shooter: PlayerID, over target: PlayerID, from start: TimeInterval) -> TimeInterval {
        var now = start
        while e.player(target)?.isAlive == true, e.phase.isActive, now < start + 40 {
            now += 0.5
            _ = e.tick(now: now)
            nextShot += 1
            guard let weapon = e.player(shooter)?.loadout.primary else { break }
            _ = e.handleShot(ShotReport(shotID: nextShot, weapon: weapon, firedAt: now, claim: HitClaim(target: target, zone: .torso, identityConfidence: 1, snapshotAge: 0)), from: shooter, now: now)
            if e.ammo(of: shooter, weapon: weapon)?.magazine == 0 {
                e.startReload(shooter, weapon: weapon, at: now, now: now)
                now += 4
            }
        }
        return now
    }

    func testAWholeDuel() throws {
        var e = engine([a, b])
        XCTAssertEqual(e.phase, .shopping(until: 15))
        XCTAssertEqual(e.player(a)?.loadout.weapons, [.p12], "Everyone starts with the same sidearm")
        XCTAssertEqual(e.player(a)?.gadgets, 0)
        var now = 1.0
        for round in 1...3 {
            XCTAssertEqual(e.round, round)
            now = win(&e, a, over: b, from: begin(&e, now))
            XCTAssertEqual(e.player(a)?.roundWins, round)
            guard round < 3 else { break }
            guard case .roundOver(let until, let winner) = e.phase else { return XCTFail("\(e.phase)") }
            XCTAssertEqual(winner, a)
            XCTAssertEqual(e.tick(now: until - 0.1), [])
            XCTAssertEqual(e.tick(now: until), [.phaseChanged(.shopping(until: until + 15))])
            XCTAssertEqual(e.player(b)?.health, 100)
            XCTAssertEqual(e.player(b)?.isAlive, true)
            now = until + 1
        }
        XCTAssertEqual(e.phase, .ended)
        XCTAssertEqual(e.result?.outcome, .player(a))
        XCTAssertEqual(e.result?.ranking.map(\.id), [a, b])
    }

    func testMoneyRewardsWinnersAndHelpsLosersBack() {
        var e = engine([a, b])
        _ = win(&e, a, over: b, from: begin(&e, 1))
        // 100 damage, one elimination and the round.
        XCTAssertEqual(e.player(a)?.cash, 800 + 200 + 200 + 900)
        XCTAssertEqual(e.player(b)?.cash, 800 + 1200)
        let spent = e.player(b)!.cash
        for (losses, pay) in [(2, 1500)] {
            guard case .roundOver(let until, _) = e.phase else { return XCTFail() }
            _ = e.tick(now: until)
            _ = win(&e, a, over: b, from: begin(&e, until + 1))
            XCTAssertEqual(e.player(b)?.cash, spent + pay, "After \(losses) losses in a row")
        }
    }

    func testShopSwapsReturnsAndRefuses() {
        var e = engine([a, b])
        XCTAssertFalse(e.buy(.weapon(.vx4), for: a), "Too expensive")
        XCTAssertTrue(e.buy(.weapon(.magnus), for: a))
        XCTAssertEqual(e.player(a)?.cash, 300)
        XCTAssertFalse(e.buy(.armor, for: a), "Not enough left")
        XCTAssertTrue(e.buy(.gadget(.frag), for: a))
        XCTAssertEqual(e.player(a)?.cash, 0)
        XCTAssertTrue(e.buy(.gadget(.flash), for: a), "Replaces the other one")
        XCTAssertEqual(e.player(a)?.cash, 100)
        XCTAssertEqual(e.player(a)?.gadgets, 2)
        XCTAssertEqual(e.player(a)?.loadout.gadget, .flash)
        XCTAssertTrue(e.buy(.weapon(.magnus), for: a), "Gives it back")
        XCTAssertEqual(e.player(a)?.cash, 600)
        XCTAssertEqual(e.player(a)?.loadout.weapons, [.p12])
        XCTAssertFalse(e.buy(.weapon(.p12), for: a), "Owned already")
        XCTAssertTrue(e.buy(.skill(.radar), for: a))
        XCTAssertEqual(e.player(a)?.loadout.skill, .radar)
        XCTAssertTrue(e.buy(.skill(.heal), for: a), "Back to the own skill")
        XCTAssertEqual(e.player(a)?.loadout.skill, .heal)
        XCTAssertTrue(e.buy(.armor, for: a))
        _ = begin(&e, 1)
        XCTAssertFalse(e.buy(.skill(.radar), for: a), "Closed")
        XCTAssertEqual(e.player(a)?.armor, 50)
        XCTAssertEqual(e.player(a)?.purchases, [])
        var off = engine([a, b]) { $0.allowsGadgets = false }
        XCTAssertFalse(off.buy(.gadget(.smoke), for: a))
    }

    func testSurvivorsKeepTheirGearAndArmourTakesDamageFirst() {
        var e = engine([a, b])
        XCTAssertTrue(e.buy(.armor, for: a))
        XCTAssertTrue(e.buy(.gadget(.smoke), for: a))
        XCTAssertTrue(e.buy(.armor, for: b))
        let start = begin(&e, 1)
        nextShot += 1
        let events = e.handleShot(ShotReport(shotID: nextShot, weapon: .p12, firedAt: start + 1, claim: HitClaim(target: a, zone: .torso, identityConfidence: 1, snapshotAge: 0)), from: b, now: start + 1)
        let damage = WeaponCatalog.standard[.p12].damage
        XCTAssertEqual(events, [.shieldHit(shooter: b, target: a, absorbed: damage, remaining: 50 - damage)])
        XCTAssertEqual(e.player(a)?.health, 100)
        _ = win(&e, a, over: b, from: start + 1)
        guard case .roundOver(let until, _) = e.phase else { return XCTFail() }
        _ = e.tick(now: until)
        XCTAssertEqual(e.player(a)?.armor, 50 - damage)
        XCTAssertEqual(e.player(a)?.gadgets, 1)
        XCTAssertEqual(e.player(b)?.armor, 0)
        XCTAssertTrue(e.buy(.armor, for: a), "Worn armour can be replaced")
        XCTAssertEqual(e.player(a)?.armor, 50)
    }

    func testTimeUpGoesToTheHealthierOneAndDrawsEnd() {
        var e = engine([a, b]) { $0.roundsToWin = 2 }
        var now = 1.0
        // Nobody shoots: no winner, and it cannot go on forever.
        for _ in 0..<20 where e.phase != .ended {
            now = begin(&e, now) + 90
            _ = e.tick(now: now)
            if case .roundOver(let until, let winner) = e.phase {
                XCTAssertNil(winner)
                _ = e.tick(now: until)
                now = until + 1
            }
        }
        XCTAssertEqual(e.phase, .ended)
        XCTAssertEqual(e.result?.outcome, .draw)

        var f = engine([a, b])
        let start = begin(&f, 1)
        nextShot += 1
        _ = f.handleShot(ShotReport(shotID: nextShot, weapon: .p12, firedAt: start + 1, claim: HitClaim(target: b, zone: .torso, identityConfidence: 1, snapshotAge: 0)), from: a, now: start + 1)
        _ = f.tick(now: start + 90)
        XCTAssertEqual(f.player(a)?.roundWins, 1)
    }

    func testPauseAndLeavingBetweenRounds() {
        var e = engine([a, b, c])
        XCTAssertEqual(e.pause(now: 5), [.phaseChanged(.paused(remaining: 10))])
        XCTAssertEqual(e.tick(now: 60), [])
        XCTAssertEqual(e.resume(now: 60), [.phaseChanged(.shopping(until: 70))])
        XCTAssertEqual(e.tick(now: 71), [.phaseChanged(.countdown(startsAt: 75))])
        XCTAssertEqual(e.pause(now: 72).count, 1)
        XCTAssertEqual(e.resume(now: 80), [.phaseChanged(.countdown(startsAt: 85))])
        _ = e.tick(now: 85)
        _ = win(&e, a, over: b, from: 85)
        XCTAssertTrue(e.phase.isActive, "Two are left")
        XCTAssertEqual(e.forfeit(c).first, .forfeit(c))
        XCTAssertEqual(e.player(a)?.roundWins, 1)
        guard case .roundOver(let until, _) = e.phase else { return XCTFail() }
        _ = e.tick(now: until)
        XCTAssertEqual(e.player(c)?.isAlive, false, "Gone for good")
        XCTAssertTrue(e.forfeit(b).contains(.phaseChanged(.ended)))
        XCTAssertEqual(e.result?.outcome, .player(a))
    }

    func testLinkingLeadsToTheShop() {
        var e = engine([a, b], requiresLink: true)
        XCTAssertEqual(e.skipLinking(now: 3), [.phaseChanged(.shopping(until: 18))])
        XCTAssertEqual(e.round, 1)
    }

    func testBotsPlayADuelToTheEnd() throws {
        var now = 0.0
        var host = HostCoordinator(roomName: "Bots", roomCode: "ABC234", config: MatchConfig(mode: .duel))
        var bots: [Int: BotClient] = [:], rejections: Set<ShotRejection> = [], throwsSeen = 0
        func deliver(_ outputs: [HostOutput]) {
            for case .send(let peer, let envelope) in outputs {
                if case .events(let events) = envelope.message {
                    for event in events {
                        if case .shotRejected(_, _, let reason) = event { rejections.insert(reason) }
                        if case .gadgetThrown = event { throwsSeen += 1 }
                    }
                }
                bots[peer.rawValue]?.receive(envelope, now: now)
            }
        }
        for i in 1...2 {
            bots[i] = BotClient(seed: UInt64(i), skill: 0.8, now: now)
            deliver(host.receive(bots[i]!.join(roomCode: "ABC234", nickname: "BOT \(i)"), from: PeerID(i), now: now))
        }
        while now < 900, host.engine?.phase != .ended {
            now += 0.05
            for i in 1...2 { for envelope in bots[i]!.update(now: now) { deliver(host.receive(envelope, from: PeerID(i), now: now)) } }
            if host.engine == nil, host.startProblem() == nil { deliver(try host.startMatch(now: now)) }
            deliver(host.tick(now: now))
        }
        let result = try XCTUnwrap(host.engine?.result)
        XCTAssertEqual(result.ranking.first?.roundWins, 3)
        XCTAssertTrue(result.ranking.contains { $0.loadout.primary != .p12 }, "Bots must have bought something")
        XCTAssertGreaterThan(throwsSeen, 0)
        XCTAssertTrue(rejections.isSubset(of: [.targetEliminated, .matchNotActive]), "\(rejections)")
    }
}

final class GadgetTests: XCTestCase {
    private let a = PlayerID(1), b = PlayerID(2), c = PlayerID(3)

    private func engine(_ mode: GameMode = .freeForAll, _ change: (inout MatchConfig) -> Void = { _ in }) -> MatchEngine {
        var config = MatchConfig(mode: mode)
        change(&config)
        let roster = [(a, Team.alpha), (b, .bravo), (c, .alpha)].map { RosterEntry(id: $0.0, nickname: "N", accent: .amber, team: $0.1, loadout: Loadout()) }
        var e = MatchEngine(config: config, roster: roster, now: 0)
        _ = e.tick(now: 5)
        return e
    }

    private func frag(_ id: UInt32 = 1, at time: TimeInterval, _ gadget: GadgetID = .frag) -> GadgetThrow {
        GadgetThrow(id: id, gadget: gadget, at: time, origin: Vec3(0, 1.3, 0), velocity: Vec3(0, 2, -4), floor: 0, thrower: Vec3(0, 1.4, 0),
                    others: [.init(player: b, position: Vec3(0, 1.4, -4))])
    }

    func testAFragHurtsByDistanceAndOnlyOnce() {
        var e = engine()
        let thrown = frag(at: 10)
        XCTAssertEqual(e.throwGadget(thrown, from: a, now: 10), [.gadgetThrown(a, thrown)])
        XCTAssertEqual(e.player(a)?.gadgets, 0)
        XCTAssertEqual(e.throwGadget(frag(2, at: 10.5), from: a, now: 10.5), [], "None left")
        let reaches = [BlastReach(player: b, distance: 0.3), BlastReach(player: b, distance: 0.3), BlastReach(player: c, distance: 1.9),
                       BlastReach(player: a, distance: 5)]
        XCTAssertEqual(e.blast(1, reaches: reaches, from: a, now: 10.5), [], "Too early")
        XCTAssertEqual(e.blast(1, reaches: reaches, from: b, now: 12.3), [], "Not the owner")
        let events = e.blast(1, reaches: reaches, from: a, now: 12.3)
        XCTAssertEqual(events.first, .blast(thrower: a, target: b, amount: 90, remaining: 10))
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(e.player(a)?.health, 100)
        XCTAssertEqual(e.blast(1, reaches: reaches, from: a, now: 12.4), [], "Went off already")
    }

    func testOwnFragEarnsNothing() {
        var e = engine { $0.maxHealth = 50 }
        _ = e.throwGadget(frag(at: 10), from: a, now: 10)
        let events = e.blast(1, reaches: [BlastReach(player: a, distance: 0)], from: a, now: 12.3)
        XCTAssertEqual(events.last, .elimination(shooter: a, target: a, weapon: nil, assists: []))
        XCTAssertEqual(e.player(a)?.stats.eliminations, 0)
        XCTAssertEqual(e.player(a)?.stats.damageDealt, 0)
        XCTAssertEqual(e.player(a)?.stats.deaths, 1)
        XCTAssertEqual(e.tick(now: 17.4), [.respawn(a)])
        XCTAssertEqual(e.player(a)?.gadgets, 1, "A new life brings a new one")
    }

    func testTeammatesAreSafeAndBothCanFall() {
        var e = engine(.teamDeathmatch)
        _ = e.throwGadget(frag(at: 10), from: a, now: 10)
        XCTAssertEqual(e.blast(1, reaches: [BlastReach(player: c, distance: 0)], from: a, now: 12.3), [])

        var last = engine(.lastPlayerStanding) { $0.maxHealth = 50 }
        _ = last.throwGadget(frag(at: 10), from: a, now: 10)
        let events = last.blast(1, reaches: [a, b, c].map { BlastReach(player: $0, distance: 0.2) }, from: a, now: 12.3)
        XCTAssertEqual(events.last, .phaseChanged(.ended))
        XCTAssertEqual(last.result?.outcome, .draw, "One blast took everyone out")
    }

    func testBadThrowsAreRefused() {
        var e = engine()
        var fast = frag(at: 10)
        fast.velocity = Vec3(0, 0, -50)
        XCTAssertEqual(e.throwGadget(fast, from: a, now: 10), [])
        var broken = frag(at: 10)
        broken.origin.x = .nan
        XCTAssertEqual(e.throwGadget(broken, from: a, now: 10), [])
        XCTAssertEqual(e.throwGadget(frag(at: 10, .smoke), from: a, now: 10), [], "Carries frags")
        _ = e.throwGadget(frag(at: 10), from: a, now: 10)
        XCTAssertEqual(e.blast(1, reaches: [BlastReach(player: b, distance: .nan), BlastReach(player: c, distance: -1)], from: a, now: 12.3), [])
        var off = engine { $0.allowsGadgets = false }
        XCTAssertEqual(off.throwGadget(frag(at: 10), from: a, now: 10), [])
    }

    func testFlightLandsAFewMetresAwayAndStaysAboveTheFloor() {
        for gadget in GadgetID.allCases {
            let flight = GadgetFlight(origin: Vec3(0, 1.3, 0), velocity: GadgetFlight.velocity(along: Vec3(0, 0, -1)), floor: 0, duration: gadget.fuse)
            XCTAssertTrue(flight.path.allSatisfy { $0.y >= 0.03 })
            XCTAssertTrue((-7 ... -3.5).contains(flight.end.z), "\(flight.end)")
            XCTAssertEqual(flight.position(after: 0), Vec3(0, 1.3, 0))
            XCTAssertEqual(flight.position(after: 99), flight.end)
        }
    }

    func testAThrowLandsAtTheSamePlaceForBothPhones() throws {
        // The second phone's coordinates are turned by 70 degrees and moved.
        let turn = 70.0 * .pi / 180
        func other(_ p: Vec3) -> Vec3 { Vec3(p.x * cos(turn) + p.z * sin(turn) + 3, p.y - 0.4, p.z * cos(turn) - p.x * sin(turn) - 1) }
        let thrown = frag(at: 0)
        let seen = try XCTUnwrap(thrown.seen(by: b, at: other(Vec3(0, 1.4, -4)), thrower: other(thrown.thrower)))
        for t in stride(from: 0, through: 2.2, by: 0.2) {
            XCTAssertLessThan((seen.flight.position(after: t) - other(thrown.flight.position(after: t))).length, 0.02, "\(t)")
        }
        XCTAssertNil(thrown.seen(by: c, at: .zero, thrower: Vec3(0, 0, -4)), "Never located")
        XCTAssertNil(thrown.seen(by: b, at: Vec3(0, 1, -9), thrower: .zero), "The phones disagree")
        XCTAssertNil(thrown.seen(by: b, at: Vec3(0, 1, -0.1), thrower: .zero), "Too close to tell a direction")
    }

    func testSmokeHidesOnlyWhatIsBehindIt() {
        let cloud = SmokeCloud(center: Vec3(0, 0.8, -3), startedAt: 10), eye = Vec3(0, 1.5, 0)
        XCTAssertTrue(cloud.hides(Vec3(0, 1.3, -5), from: eye, now: 12))
        XCTAssertFalse(cloud.hides(Vec3(3, 1.3, -3), from: eye, now: 12))
        XCTAssertFalse(cloud.hides(Vec3(0, 1.4, -1), from: eye, now: 12), "In front of the smoke")
        XCTAssertFalse(cloud.hides(Vec3(0, 1.3, -5), from: eye, now: 10.1))
        XCTAssertFalse(cloud.hides(Vec3(0, 1.3, -5), from: eye, now: 20))
    }

    func testBlastAndFlashFadeWithDistance() {
        XCTAssertEqual(GadgetID.blastDamage(at: 0), 90)
        XCTAssertEqual(GadgetID.blastDamage(at: 1.99), 14)
        XCTAssertNil(GadgetID.blastDamage(at: 2))
        XCTAssertNil(GadgetID.blastDamage(at: .nan))
        XCTAssertEqual(GadgetID.flashStrength(distance: 3, angle: 0), 1)
        XCTAssertEqual(GadgetID.flashStrength(distance: 3, angle: .pi), 0.15, accuracy: 0.001)
        XCTAssertEqual(GadgetID.flashStrength(distance: 10, angle: 0), 0)
    }

    func testNewMessagesSurviveTheWire() throws {
        let messages: [Message] = [.throwGadget(frag(at: 3)), .blast(throwID: 4, [BlastReach(player: b, distance: 1)]), .buy(.weapon(.k9)), .buy(.armor),
                                   .buy(.gadget(.smoke)), .buy(.skill(.radar)), .setDoneShopping(true), .reloadPerfected(.k9, at: 2),
                                   .events([.gadgetThrown(a, frag(at: 3)), .elimination(shooter: a, target: b, weapon: nil, assists: []), .phaseChanged(.roundOver(until: 3, winner: nil))])]
        for message in messages {
            var decoder = FrameDecoder()
            let envelope = Envelope(matchID: 1, sender: 1, sequence: 1, message: message)
            XCTAssertEqual(try decoder.append(FrameCodec.encode(envelope)), [.envelope(envelope)])
        }
    }
}

final class QuickReloadTests: XCTestCase {
    private func machine(_ id: WeaponID, shots: Int) -> (WeaponStateMachine, TimeInterval) {
        var m = WeaponStateMachine(loadout: Loadout(primary: id), now: 0), now = 5.0
        for _ in 0..<shots {
            _ = m.fire(now: now)
            now += 1.5
        }
        _ = m.update(now: now)
        return (m, now)
    }

    func testAWellTimedSecondPressFinishesAtOnceOnPhoneAndHost() {
        for id in WeaponID.allCases {
            var (m, now) = machine(id, shots: 2)
            let definition = m.definition, before = m.currentAmmo
            var ledger = AmmoLedger(loadout: Loadout(primary: id), catalog: .standard)
            XCTAssertNil(ledger.consume(id, at: 5))
            _ = m.reload(now: now)
            ledger.startReload(id, at: now)
            let range = m.quickReloadRange
            XCTAssertNotNil(range)
            // Press in the middle of what the ring shows.
            let rounds = definition.loadsSingly == true ? Double(definition.magazineSize - before.magazine) : 1
            let moment = now + definition.reloadDuration * rounds * WeaponStateMachine.quickReloadStart + 0.1
            XCTAssertTrue(range!.contains({ var copy = m; _ = copy.update(now: moment); return copy.reloadProgress(now: moment) ?? -1 }()), "\(id): the ring lies")
            XCTAssertEqual(m.reload(now: moment).last, .reloadPerfected(id))
            XCTAssertEqual(m.currentAmmo.magazine, definition.magazineSize, "\(id)")
            XCTAssertEqual(m.state, .idle)
            ledger.finishReload(id, at: moment)
            XCTAssertEqual(ledger.ammo(for: id)?.magazine, definition.magazineSize, "\(id)")
            now = moment
        }
    }

    func testABadlyTimedPressSetsItBackAndCannotBeRepeated() {
        var (m, now) = machine(.vx4, shots: 3)
        let duration = m.definition.reloadDuration
        _ = m.reload(now: now)
        XCTAssertEqual(m.reload(now: now + 0.1), [], "A double tap is not an attempt")
        XCTAssertEqual(m.reload(now: now + 0.4), [.reloadJammed(.vx4)])
        XCTAssertNil(m.quickReloadRange)
        XCTAssertEqual(m.reload(now: now + 0.4 + duration * 0.5), [], "One attempt only")
        XCTAssertEqual(m.update(now: now + duration), [])
        XCTAssertEqual(m.update(now: now + duration + 0.71), [.reloadCompleted(.vx4)])
        now += 10
    }

    func testTheHostRefusesAnImpossiblyFastReload() {
        var ledger = AmmoLedger(loadout: Loadout(primary: .vx4), catalog: .standard)
        XCTAssertNil(ledger.consume(.vx4, at: 1))
        ledger.finishReload(.vx4, at: 1.1)
        ledger.startReload(.vx4, at: 1.2)
        ledger.finishReload(.vx4, at: 1.3)
        let size = WeaponCatalog.standard[.vx4].magazineSize
        XCTAssertEqual(ledger.ammo(for: .vx4)?.magazine, size - 1)
    }
}
