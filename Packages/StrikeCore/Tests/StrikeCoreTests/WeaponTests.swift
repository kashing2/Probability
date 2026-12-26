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
        let expected: [(WeaponID, Int, Int)] = [(.vx4, 24, 30), (.k9, 17, 35), (.raptor, 85, 5), (.p12, 28, 12)]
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

    func testDamageFalloffAndZones() {
        let vx4 = WeaponCatalog.standard[.vx4]
        XCTAssertEqual(vx4.damage(zone: .torso, distance: nil), 24)
        XCTAssertEqual(vx4.damage(zone: .torso, distance: 14), 24)
        XCTAssertEqual(vx4.damage(zone: .torso, distance: 100), 17)
        XCTAssertEqual(vx4.damage(zone: .arm, distance: nil), 19)
        XCTAssertEqual(vx4.damage(zone: .leg, distance: nil), 18)
    }
}
