import Foundation

public enum WeaponState: Equatable, Sendable {
    case idle
    case equipping(until: TimeInterval)
    case firing(until: TimeInterval)
    case reloading(started: TimeInterval, until: TimeInterval)
    case empty
    case switching(to: WeaponID, until: TimeInterval)
    case disabled
    case eliminated
}

public enum WeaponEvent: Equatable, Sendable {
    case fired(WeaponID, remaining: Int)
    case dryFire(WeaponID)
    case reloadStarted(WeaponID, duration: TimeInterval)
    case reloadCancelled(WeaponID)
    case reloadCompleted(WeaponID)
    case switchStarted(from: WeaponID, to: WeaponID)
    case equipped(WeaponID)
}

/// Client-side weapon handling. Time is always passed in, which keeps it deterministic.
public struct WeaponStateMachine: Sendable {
    public private(set) var state: WeaponState
    public private(set) var current: WeaponID
    public private(set) var ammo: [WeaponID: AmmoCount]
    public private(set) var loadout: Loadout
    /// Rounds that follow from the last trigger pull.
    private var burstLeft = 0
    private let catalog: WeaponCatalog

    public init(loadout: Loadout, catalog: WeaponCatalog = .standard, now: TimeInterval) {
        self.loadout = loadout
        self.catalog = catalog
        current = loadout.primary
        ammo = Dictionary(uniqueKeysWithValues: loadout.weapons.map { ($0, catalog[$0].fullAmmo) })
        state = .equipping(until: now + catalog[loadout.primary].equipDuration)
    }

    public var definition: WeaponDefinition { catalog[current] }
    public var currentAmmo: AmmoCount { ammo[current] ?? AmmoCount(magazine: 0, reserve: 0) }

    public var canReload: Bool {
        currentAmmo.magazine < definition.magazineSize
            && (definition.infiniteReserve || currentAmmo.reserve > 0)
    }

    public func reloadProgress(now: TimeInterval) -> Double? {
        guard case .reloading(let started, let until) = state, until > started else { return nil }
        return min(1, max(0, (now - started) / (until - started)))
    }

    /// Advances timed states. Call every frame and before any action.
    @discardableResult
    public mutating func update(now: TimeInterval) -> [WeaponEvent] {
        switch state {
        case .equipping(let until) where now >= until:
            settle()
            return [.equipped(current)]
        case .firing(let until) where now >= until:
            settle()
            guard burstLeft > 0, state == .idle else {
                burstLeft = 0
                return []
            }
            burstLeft -= 1
            return [shoot(now: now, isLast: burstLeft == 0)]
        case .reloading(_, let until) where now >= until:
            finishReload()
            settle()
            return [.reloadCompleted(current)]
        case .switching(let target, let until) where now >= until:
            current = target
            state = .equipping(until: until + definition.equipDuration)
            return update(now: now)
        default:
            return []
        }
    }

    /// Pulls the trigger. Firing with rounds left cancels a reload in progress.
    public mutating func fire(now: TimeInterval) -> [WeaponEvent] {
        var events = update(now: now)
        switch state {
        case .idle:
            break
        case .reloading where currentAmmo.magazine > 0:
            events.append(.reloadCancelled(current))
        case .empty:
            events.append(.dryFire(current))
            return events
        default:
            return events
        }
        burstLeft = (definition.burst?.count ?? 1) - 1
        events.append(shoot(now: now, isLast: burstLeft == 0))
        return events
    }

    private mutating func shoot(now: TimeInterval, isLast: Bool) -> WeaponEvent {
        ammo[current, default: AmmoCount(magazine: 0, reserve: 0)].magazine -= 1
        let rest = isLast ? definition.burst?.pause ?? definition.fireInterval : definition.fireInterval
        state = .firing(until: now + rest)
        return .fired(current, remaining: currentAmmo.magazine)
    }

    public mutating func reload(now: TimeInterval) -> [WeaponEvent] {
        var events = update(now: now)
        guard canReload else { return events }
        switch state {
        case .idle, .empty, .firing: break
        default: return events
        }
        burstLeft = 0
        state = .reloading(started: now, until: now + definition.reloadDuration)
        events.append(.reloadStarted(current, duration: definition.reloadDuration))
        return events
    }

    public mutating func cancelReload() -> [WeaponEvent] {
        guard case .reloading = state else { return [] }
        settle()
        return [.reloadCancelled(current)]
    }

    public mutating func switchWeapon(to target: WeaponID, now: TimeInterval) -> [WeaponEvent] {
        var events = update(now: now)
        guard target != current, loadout.weapons.contains(target) else { return events }
        switch state {
        case .disabled, .eliminated, .switching: return events
        case .reloading: events.append(.reloadCancelled(current))
        default: break
        }
        burstLeft = 0
        state = .switching(to: target, until: now + 0.22)
        events.append(.switchStarted(from: current, to: target))
        return events
    }

    /// Pausing or losing tracking lowers the weapon. Has no effect once eliminated.
    public mutating func setDisabled(_ disabled: Bool) {
        if disabled, state != .eliminated {
            burstLeft = 0
            state = .disabled
        } else if !disabled, state == .disabled {
            settle()
        }
    }

    public mutating func eliminate() {
        burstLeft = 0
        state = .eliminated
    }

    /// Starts over with full magazines, optionally with other weapons.
    public mutating func respawn(with new: Loadout? = nil, now: TimeInterval) {
        burstLeft = 0
        if let new { loadout = new }
        ammo = Dictionary(uniqueKeysWithValues: loadout.weapons.map { ($0, catalog[$0].fullAmmo) })
        current = loadout.primary
        state = .equipping(until: now + definition.equipDuration)
    }

    /// Applies an authoritative ammo correction from the host.
    public mutating func applySync(weapon: WeaponID, ammo corrected: AmmoCount) {
        guard ammo[weapon] != nil else { return }
        ammo[weapon] = corrected
        if weapon == current, state == .idle || state == .empty { settle() }
    }

    private mutating func settle() { state = currentAmmo.magazine > 0 ? .idle : .empty }

    private mutating func finishReload() {
        ammo[current] = Self.reloaded(currentAmmo, definition: definition)
    }

    static func reloaded(_ ammo: AmmoCount, definition: WeaponDefinition) -> AmmoCount {
        let needed = definition.magazineSize - ammo.magazine
        if definition.infiniteReserve {
            return AmmoCount(magazine: definition.magazineSize, reserve: ammo.reserve)
        }
        let moved = min(needed, ammo.reserve)
        return AmmoCount(magazine: ammo.magazine + moved, reserve: ammo.reserve - moved)
    }
}
