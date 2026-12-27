import XCTest
@testable import StrikeCore

final class WeaponTests: XCTestCase {
    private func readyWeapon(_ loadout: Loadout = Loadout()) -> WeaponStateMachine {
        var weapon = WeaponStateMachine(loadout: loadout, now: 0)
        XCTAssertEqual(weapon.update(now: 5), [.equipped(loadout.primary)])
        XCTAssertEqual(weapon.state, .idle)
        return weapon
    }

    func testCatalogMatchesDesignValues() throws {
        let catalog = try WeaponCatalog.bundled()
        let expected: [(WeaponID, Int, Int)] = [(.vx4, 24, 30), (.k9, 17, 35), (.raptor, 85, 5), (.p12, 28, 12), (.triad, 27, 24), (.breach, 80, 6),
                                               (.atlas, 19, 75), (.lynx, 45, 10), (.magnus, 55, 7), (.wasp, 13, 20)]
        XCTAssertEqual(expected.count, WeaponID.allCases.count)
        for (id, damage, magazine) in expected {
            XCTAssertEqual(catalog[id].damage, damage)
            XCTAssertEqual(catalog[id].magazineSize, magazine)
        }
    }

    func testCatalogRejectsMissingWeapon() {
        XCTAssertThrowsError(try WeaponCatalog(json: Data("[]".utf8)))
    }

    func testCannotFireWhileEquipping() {
        var weapon = WeaponStateMachine(loadout: Loadout(), now: 0)
        XCTAssertEqual(weapon.fire(now: 0.1), [])
        XCTAssertEqual(weapon.currentAmmo.magazine, 30)
    }

    func testFiringConsumesAmmoAndRespectsFireInterval() {
        var weapon = readyWeapon()
        XCTAssertEqual(weapon.fire(now: 10), [.fired(.vx4, remaining: 29)])
        XCTAssertEqual(weapon.fire(now: 10.05), [])
        XCTAssertEqual(weapon.fire(now: 10.12), [.fired(.vx4, remaining: 28)])
    }

    func testEmptyMagazineDryFires() {
        var weapon = readyWeapon()
        for i in 0..<30 { XCTAssertEqual(weapon.fire(now: 10 + Double(i) * 0.2).count, 1) }
        weapon.update(now: 20)
        XCTAssertEqual(weapon.state, .empty)
        XCTAssertEqual(weapon.fire(now: 20), [.dryFire(.vx4)])
        XCTAssertEqual(weapon.currentAmmo.magazine, 0)
    }

    func testReloadMovesReserveIntoMagazine() {
        var weapon = readyWeapon()
        _ = weapon.fire(now: 10)
        XCTAssertEqual(weapon.reload(now: 11), [.reloadStarted(.vx4, duration: 2.1)])
        XCTAssertEqual(weapon.reloadProgress(now: 12.05) ?? 0, 0.5, accuracy: 0.001)
        XCTAssertEqual(weapon.update(now: 13.2), [.reloadCompleted(.vx4)])
        XCTAssertEqual(weapon.currentAmmo, AmmoCount(magazine: 30, reserve: 119))
    }

    func testReloadIgnoredWithFullMagazine() {
        var weapon = readyWeapon()
        XCTAssertEqual(weapon.reload(now: 10), [])
    }

    func testFiringCancelsReload() {
        var weapon = readyWeapon()
        _ = weapon.fire(now: 10)
        _ = weapon.reload(now: 11)
        XCTAssertEqual(weapon.fire(now: 11.5), [.reloadCancelled(.vx4), .fired(.vx4, remaining: 28)])
        XCTAssertEqual(weapon.update(now: 20), [])
        XCTAssertEqual(weapon.currentAmmo, AmmoCount(magazine: 28, reserve: 120))
    }

    func testSwitchingCancelsReloadAndEquips() {
        var weapon = readyWeapon()
        _ = weapon.fire(now: 10)
        _ = weapon.reload(now: 11)
        XCTAssertEqual(weapon.switchWeapon(to: .p12, now: 11.2),
                       [.reloadCancelled(.vx4), .switchStarted(from: .vx4, to: .p12)])
        XCTAssertEqual(weapon.fire(now: 11.3), [])
        XCTAssertEqual(weapon.update(now: 12), [.equipped(.p12)])
        XCTAssertEqual(weapon.current, .p12)
        XCTAssertEqual(weapon.switchWeapon(to: .raptor, now: 13), [])
    }

    func testDisabledAndEliminatedBlockEverything() {
        var weapon = readyWeapon()
        weapon.setDisabled(true)
        XCTAssertEqual(weapon.fire(now: 10), [])
        XCTAssertEqual(weapon.reload(now: 10), [])
        weapon.setDisabled(false)
        XCTAssertEqual(weapon.state, .idle)
        weapon.eliminate()
        weapon.setDisabled(true)
        XCTAssertEqual(weapon.state, .eliminated)
        weapon.setDisabled(false)
        XCTAssertEqual(weapon.fire(now: 11), [])
        XCTAssertEqual(weapon.switchWeapon(to: .p12, now: 11), [])
        weapon.respawn(now: 12)
        weapon.update(now: 13)
        XCTAssertEqual(weapon.state, .idle)
        XCTAssertEqual(weapon.currentAmmo.magazine, 30)
    }

    func testSidearmNeverRunsOutOfReserve() {
        var weapon = readyWeapon(Loadout(primary: .p12, secondary: .p12))
        for round in 0..<3 {
            let base = 100.0 * Double(round + 1)
            for i in 0..<12 { _ = weapon.fire(now: base + Double(i)) }
            _ = weapon.reload(now: base + 20)
            weapon.update(now: base + 30)
            XCTAssertEqual(weapon.currentAmmo.magazine, 12)
        }
    }

    func testBurstFiresThreeRoundsPerPull() {
        var weapon = readyWeapon(Loadout(primary: .triad))
        var fired: [TimeInterval] = []
        func run(from start: TimeInterval, to end: TimeInterval) {
            for i in 0...Int((end - start) * 100) {
                let now = start + Double(i) / 100
                for case .fired in weapon.update(now: now) { fired.append(now) }
            }
        }
        XCTAssertEqual(weapon.fire(now: 10), [.fired(.triad, remaining: 23)])
        run(from: 10, to: 11)
        XCTAssertEqual(fired.count, 2, "The rest follows without holding the trigger, and then it stops")
        XCTAssertEqual(weapon.currentAmmo.magazine, 21)
        _ = weapon.fire(now: 12)
        run(from: 12, to: 12.2)
        XCTAssertEqual(weapon.fire(now: 12.25), [], "Rests between bursts")
        XCTAssertEqual(weapon.fire(now: 12.6).count, 1)
        XCTAssertEqual(weapon.switchWeapon(to: .p12, now: 12.62), [.switchStarted(from: .triad, to: .p12)])
        fired = []
        run(from: 12.63, to: 14)
        XCTAssertEqual(fired, [], "Switching ends the burst")
        XCTAssertEqual(weapon.current, .p12)
    }

    func testBurstEndsWithTheMagazine() {
        var weapon = readyWeapon(Loadout(primary: .triad))
        weapon.applySync(weapon: .triad, ammo: AmmoCount(magazine: 2, reserve: 0))
        XCTAssertEqual(weapon.fire(now: 10), [.fired(.triad, remaining: 1)])
        XCTAssertEqual(weapon.update(now: 10.1), [.fired(.triad, remaining: 0)])
        XCTAssertEqual(weapon.update(now: 10.2), [])
        XCTAssertEqual(weapon.state, .empty)
        XCTAssertEqual(weapon.update(now: 12), [])
    }

    func testRespawnCanHandOutOtherWeapons() {
        var weapon = readyWeapon()
        weapon.respawn(with: Loadout(primary: .lynx, secondary: .lynx), now: 10)
        weapon.update(now: 12)
        XCTAssertEqual(weapon.current, .lynx)
        XCTAssertEqual(weapon.currentAmmo, WeaponCatalog.standard[.lynx].fullAmmo)
        XCTAssertEqual(weapon.switchWeapon(to: .vx4, now: 13), [])
    }

    func testWeaponsAreBalancedAroundEachOther() {
        for w in WeaponCatalog.standard.all {
            // Seconds to eliminate a player with full health at close range, hitting every time.
            let shots = (100.0 / Double(w.damage)).rounded(.up)
            let time = (shots - 1) * w.sustainedInterval
            XCTAssertTrue((0.3...1.3).contains(time), "\(w.name) needs \(time) s")
        }
        let breach = WeaponCatalog.standard[.breach]
        XCTAssertLessThan(breach.damage(zone: .torso, distance: 8), 20, "A shotgun is weak across the room")
    }

    func testDamageFalloffAndZones() {
        let vx4 = WeaponCatalog.standard[.vx4]
        XCTAssertEqual(vx4.damage(zone: .torso, distance: nil), 24)
        XCTAssertEqual(vx4.damage(zone: .torso, distance: 14), 24)
        XCTAssertEqual(vx4.damage(zone: .torso, distance: 100), 17)
        XCTAssertEqual(vx4.damage(zone: .arm, distance: nil), 19)
        XCTAssertEqual(vx4.damage(zone: .leg, distance: nil), 18)
    }

    // MARK: Character

    func testAtlasSpinsUpWhileFiring() {
        var weapon = readyWeapon(Loadout(primary: .atlas))
        var times: [TimeInterval] = []
        for i in 0..<400 {
            let now = 10 + Double(i) / 200
            if weapon.fire(now: now).contains(where: { if case .fired = $0 { true } else { false } }) { times.append(now) }
        }
        let gaps = zip(times, times.dropFirst()).map { $1 - $0 }
        XCTAssertGreaterThan(gaps[0], 0.13)
        XCTAssertLessThan(gaps.last ?? 1, 0.08)
    }

    func testAtlasOverheatsAndRecovers() {
        var weapon = readyWeapon(Loadout(primary: .atlas))
        var now = 10.0, events: [WeaponEvent] = []
        while !events.contains(.overheated(.atlas)), now < 30 {
            events = weapon.fire(now: now)
            now += 0.01
        }
        XCTAssertLessThan(now, 16)
        XCTAssertGreaterThan(weapon.currentAmmo.magazine, 5, "Heat, not the magazine, ends a long burst")
        XCTAssertEqual(weapon.fire(now: now + 1), [])
        XCTAssertEqual(weapon.heatLevel(now: now + 1.2), 0.5, accuracy: 0.05)
        XCTAssertTrue(weapon.update(now: now + 2.5).contains(.cooledDown(.atlas)))
        XCTAssertEqual(weapon.fire(now: now + 2.5).count, 1)
    }

    func testShortBurstsStayCool() {
        var weapon = readyWeapon(Loadout(primary: .atlas))
        weapon.overcharge(until: 0)
        for burst in 0..<4 {
            for i in 0..<14 { XCTAssertFalse(weapon.fire(now: 10 + Double(burst) * 3 + Double(i) * 0.15).contains(.overheated(.atlas))) }
        }
        XCTAssertLessThan(weapon.heatLevel(now: 30), 0.01)
    }

    func testBreachLoadsShellByShellAndCanBeInterrupted() {
        var weapon = readyWeapon(Loadout(primary: .breach))
        for i in 0..<6 { _ = weapon.fire(now: 10 + Double(i)) }
        weapon.update(now: 16)
        XCTAssertEqual(weapon.state, .empty)
        let shell = WeaponCatalog.standard[.breach].reloadDuration
        XCTAssertEqual(weapon.reload(now: 20), [.reloadStarted(.breach, duration: shell * 6)])
        XCTAssertEqual(weapon.fire(now: 20.1), [], "Nothing is loaded yet")
        XCTAssertEqual(weapon.update(now: 20 + shell * 2.5), [.roundLoaded(.breach), .roundLoaded(.breach)])
        XCTAssertEqual(weapon.reloadProgress(now: 20 + shell * 2.5) ?? 0, 2.5 / 6, accuracy: 0.001)
        XCTAssertEqual(weapon.fire(now: 20 + shell * 2.5), [.reloadCancelled(.breach), .fired(.breach, remaining: 1)])
        _ = weapon.reload(now: 25)
        XCTAssertEqual(weapon.update(now: 25 + shell * 5.01), Array(repeating: .roundLoaded(.breach), count: 5) + [.reloadCompleted(.breach)])
        XCTAssertEqual(weapon.currentAmmo, AmmoCount(magazine: 6, reserve: 24 - 7))
    }

    func testRaptorRewardsASteadyAim() {
        var weapon = readyWeapon(Loadout(primary: .raptor))
        XCTAssertNil(weapon.steadiness(now: 10))
        weapon.setAiming(true, now: 10)
        _ = weapon.fire(now: 10.4)
        XCTAssertFalse(weapon.wasSteady)
        XCTAssertEqual(weapon.steadiness(now: 11.5), 0, "The bolt has to be worked first")
        _ = weapon.fire(now: 12.4)
        XCTAssertTrue(weapon.wasSteady)
        let raptor = WeaponCatalog.standard[.raptor]
        XCTAssertGreaterThanOrEqual(raptor.damage(zone: .torso, distance: 10, isSteady: true), 100)
        XCTAssertEqual(WeaponCatalog.standard[.vx4].damage(zone: .torso, distance: nil, isSteady: true), 24)
    }

    func testSpreadOpensWhileFiringAndClosesAfterwards() {
        var weapon = readyWeapon(Loadout(primary: .k9))
        for i in 0..<20 { _ = weapon.fire(now: 10 + Double(i) * 0.08) }
        XCTAssertGreaterThan(weapon.spreadLevel(now: 11.6), 0.8)
        XCTAssertEqual(weapon.spreadLevel(now: 13), 0)
    }

    func testOverchargeIsFasterAndFree() {
        var weapon = readyWeapon()
        _ = weapon.fire(now: 10)
        weapon.overcharge(until: 12)
        XCTAssertEqual(weapon.currentAmmo.magazine, 30)
        weapon.update(now: 10.5)
        XCTAssertEqual(weapon.fire(now: 10.5), [.fired(.vx4, remaining: 30)])
        XCTAssertEqual(weapon.fire(now: 10.58), [.fired(.vx4, remaining: 30)])
        XCTAssertEqual(weapon.fire(now: 12.1), [.fired(.vx4, remaining: 29)])
    }

    func testRefillKeepsTheWeaponInHand() {
        var weapon = readyWeapon()
        for i in 0..<30 { _ = weapon.fire(now: 10 + Double(i)) }
        weapon.update(now: 50)
        weapon.refill()
        XCTAssertEqual(weapon.state, .idle)
        XCTAssertEqual(weapon.currentAmmo, WeaponCatalog.standard[.vx4].fullAmmo)
    }

    // MARK: Attachments

    func testAttachmentsTradeOneThingForAnother() {
        for part in AttachmentID.allCases {
            let changes = part.effect.changes
            XCTAssertTrue(changes.contains { $0.isGood }, "\(part) has no advantage")
            XCTAssertTrue(changes.contains { !$0.isGood }, "\(part) has no disadvantage")
            XCTAssertTrue((300...1000).contains(part.price))
        }
        for slot in AttachmentSlot.allCases { XCTAssertGreaterThanOrEqual(AttachmentID.allCases.filter { $0.slot == slot }.count, 2) }
    }

    func testFittingHoldsOnePartPerSlot() throws {
        var fitting = Fitting([.compensator, .scope])
        fitting[.muzzle] = .longBarrel
        fitting[.grip] = .scope
        XCTAssertEqual(Set(fitting.attachments), [.longBarrel, .scope])
        fitting[.sight] = nil
        XCTAssertEqual(try JSONDecoder().decode(Fitting.self, from: JSONEncoder().encode(fitting)), fitting)
        XCTAssertEqual(try JSONDecoder().decode(Fitting.self, from: Data(#"["scope","fromTheFuture","quickSight"]"#.utf8)).attachments, [.quickSight])
    }

    func testFittedWeaponsStayBalanced() {
        // Every damage and fire rate combination, on every weapon.
        for weapon in WeaponCatalog.standard.all {
            for parts in [[], [.rapidAction], [.heavyAction]] as [[AttachmentID]] {
                let w = weapon.fitted(with: Fitting(parts))
                let time = ((100.0 / Double(w.damage)).rounded(.up) - 1) * w.sustainedInterval
                XCTAssertTrue((0.25...1.5).contains(time), "\(w.name) with \(parts) needs \(time) s")
            }
        }
        var loadout = Loadout(primary: .vx4)
        loadout[fitting: .vx4] = Fitting([.extendedMagazine])
        let weapon = readyWeapon(loadout)
        XCTAssertEqual(weapon.currentAmmo.magazine, 41)
        XCTAssertGreaterThan(weapon.definition.reloadDuration, 2.4)
        XCTAssertEqual(loadout.definition(of: .p12), WeaponCatalog.standard[.p12])
    }
}
