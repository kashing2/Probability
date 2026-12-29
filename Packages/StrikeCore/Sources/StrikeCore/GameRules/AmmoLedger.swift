import Foundation

/// Host-side ammunition and fire-rate bookkeeping for one player.
/// Times are the shooter's estimates of host time, so checks carry a small tolerance.
/// A weapon that spins up is only held to its full speed, and heat is left to the shooter's phone.
struct AmmoLedger: Sendable {
    private struct Slot {
        var ammo: AmmoCount
        var lastShot: TimeInterval = -.infinity
        var reloadStartedAt: TimeInterval?
        /// From when a well-timed second press can finish the reload.
        var quickFrom: TimeInterval?
    }

    private static let timingTolerance = 0.85
    /// The shooter's phone learns a little later that an overcharge began, and so ends it later.
    private static let overchargeGrace: TimeInterval = 0.5
    private let definitions: [WeaponID: WeaponDefinition]
    private var slots: [WeaponID: Slot]
    private var overchargedUntil: TimeInterval = -.infinity

    init(loadout: Loadout, catalog: WeaponCatalog) {
        definitions = loadout.definitions(in: catalog)
        slots = definitions.mapValues { Slot(ammo: $0.fullAmmo) }
    }

    func definition(of weapon: WeaponID) -> WeaponDefinition? { definitions[weapon] }

    func ammo(for weapon: WeaponID) -> AmmoCount? { slots[weapon]?.ammo }

    mutating func overcharge(until: TimeInterval) {
        overchargedUntil = until + Self.overchargeGrace
        for (id, definition) in definitions {
            slots[id]?.ammo.magazine = definition.magazineSize
            slots[id]?.reloadStartedAt = nil
        }
    }

    /// The match was paused for this long.
    mutating func shift(by gap: TimeInterval) { overchargedUntil += gap }

    mutating func startReload(_ weapon: WeaponID, at time: TimeInterval) {
        guard var slot = slots[weapon], let definition = definitions[weapon], slot.reloadStartedAt == nil,
              slot.ammo.magazine < definition.magazineSize, definition.infiniteReserve || slot.ammo.reserve > 0 else { return }
        slot.reloadStartedAt = time
        let rounds = definition.loadsSingly == true ? definition.magazineSize - slot.ammo.magazine : 1
        slot.quickFrom = time + definition.reloadDuration * Double(rounds) * WeaponStateMachine.quickReloadStart * Self.timingTolerance
        slots[weapon] = slot
    }

    mutating func cancelReload(_ weapon: WeaponID, at time: TimeInterval) {
        settle(weapon, at: time)
        slots[weapon]?.reloadStartedAt = nil
    }

    /// The player timed the second press well.
    mutating func finishReload(_ weapon: WeaponID, at time: TimeInterval) {
        guard let definition = definitions[weapon], let slot = slots[weapon], slot.reloadStartedAt != nil,
              let from = slot.quickFrom, time >= from else { return }
        slots[weapon]?.ammo = WeaponStateMachine.filled(slot.ammo, definition: definition)
        slots[weapon]?.reloadStartedAt = nil
    }

    /// Consumes a round, or explains why the shot is impossible.
    mutating func consume(_ weapon: WeaponID, at time: TimeInterval) -> ShotRejection? {
        guard slots[weapon] != nil, let definition = definitions[weapon] else { return .weaponNotInLoadout }
        // Firing one weapon means any reload on another was abandoned.
        for other in slots.keys where other != weapon { cancelReload(other, at: time) }
        settle(weapon, at: time)
        guard var slot = slots[weapon] else { return .weaponNotInLoadout }
        let isFree = time < overchargedUntil
        guard isFree || slot.ammo.magazine > 0 else { return slot.reloadStartedAt == nil ? .outOfAmmo : .reloading }
        let interval = definition.fireInterval * (isFree ? WeaponStateMachine.overchargeFactor : 1)
        guard time - slot.lastShot >= interval * Self.timingTolerance else { return .fireRateExceeded }
        slot.reloadStartedAt = nil
        if !isFree { slot.ammo.magazine -= 1 }
        slot.lastShot = time
        slots[weapon] = slot
        return nil
    }

    private mutating func settle(_ weapon: WeaponID, at time: TimeInterval) {
        guard let definition = definitions[weapon], let started = slots[weapon]?.reloadStartedAt else { return }
        let step = definition.reloadDuration * Self.timingTolerance
        let rounds = definition.loadsSingly == true ? definition.magazineSize : 1
        let done = min(rounds, max(0, Int(min(1000, (time - started) / step))))
        guard done > 0 else { return }
        for _ in 0..<done { slots[weapon].map { slots[weapon]?.ammo = WeaponStateMachine.reloaded($0.ammo, definition: definition) } }
        slots[weapon]?.reloadStartedAt = done == rounds ? nil : started + Double(done) * step
    }
}
