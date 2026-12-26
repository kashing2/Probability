import Foundation

/// Host-side ammunition and fire-rate bookkeeping for one player.
/// Times are the shooter's estimates of host time, so checks carry a small tolerance.
struct AmmoLedger: Sendable {
    private struct Slot {
        var ammo: AmmoCount
        var lastShot: TimeInterval = -.infinity
        var reloadCompletesAt: TimeInterval?
    }

    private static let timingTolerance = 0.85
    private let catalog: WeaponCatalog
    private var slots: [WeaponID: Slot]

    init(loadout: Loadout, catalog: WeaponCatalog) {
        self.catalog = catalog
        slots = Dictionary(uniqueKeysWithValues: loadout.weapons.map { ($0, Slot(ammo: catalog[$0].fullAmmo)) })
    }

    func ammo(for weapon: WeaponID) -> AmmoCount? { slots[weapon]?.ammo }

    mutating func startReload(_ weapon: WeaponID, at time: TimeInterval) {
        guard var slot = slots[weapon], slot.reloadCompletesAt == nil else { return }
        let definition = catalog[weapon]
        guard slot.ammo.magazine < definition.magazineSize,
              definition.infiniteReserve || slot.ammo.reserve > 0 else { return }
        slot.reloadCompletesAt = time + definition.reloadDuration * Self.timingTolerance
        slots[weapon] = slot
    }

    mutating func cancelReload(_ weapon: WeaponID, at time: TimeInterval) {
        settle(weapon, at: time)
        slots[weapon]?.reloadCompletesAt = nil
    }

    /// Consumes a round, or explains why the shot is impossible.
    mutating func consume(_ weapon: WeaponID, at time: TimeInterval) -> ShotRejection? {
        guard slots[weapon] != nil else { return .weaponNotInLoadout }
        // Firing one weapon means any reload on another was abandoned.
        for other in slots.keys where other != weapon { cancelReload(other, at: time) }
        settle(weapon, at: time)
        guard var slot = slots[weapon] else { return .weaponNotInLoadout }
        guard slot.ammo.magazine > 0 else { return slot.reloadCompletesAt == nil ? .outOfAmmo : .reloading }
        guard time - slot.lastShot >= catalog[weapon].fireInterval * Self.timingTolerance else {
            return .fireRateExceeded
        }
        slot.reloadCompletesAt = nil
        slot.ammo.magazine -= 1
        slot.lastShot = time
        slots[weapon] = slot
        return nil
    }

    private mutating func settle(_ weapon: WeaponID, at time: TimeInterval) {
        guard var slot = slots[weapon], let done = slot.reloadCompletesAt, time >= done else { return }
        slot.ammo = WeaponStateMachine.reloaded(slot.ammo, definition: catalog[weapon])
        slot.reloadCompletesAt = nil
        slots[weapon] = slot
    }
}
