import Foundation

public enum WeaponState: Equatable, Sendable {
    case idle
    case equipping(until: TimeInterval)
    case firing(until: TimeInterval)
    /// For weapons loaded round by round, the times are those of the current round.
    case reloading(started: TimeInterval, until: TimeInterval)
    case overheated(started: TimeInterval, until: TimeInterval)
    case empty
    case switching(to: WeaponID, until: TimeInterval)
    case disabled
    case eliminated
}

public enum WeaponEvent: Equatable, Sendable {
    case fired(WeaponID, remaining: Int)
    case dryFire(WeaponID)
    case reloadStarted(WeaponID, duration: TimeInterval)
    /// One round of a weapon that is loaded round by round.
    case roundLoaded(WeaponID)
    case reloadCancelled(WeaponID)
    case reloadCompleted(WeaponID)
    /// A second press at the right moment finished the reload at once.
    case reloadPerfected(WeaponID)
    /// A second press at the wrong moment set it back.
    case reloadJammed(WeaponID)
    case overheated(WeaponID)
    case cooledDown(WeaponID)
    case switchStarted(from: WeaponID, to: WeaponID)
    case equipped(WeaponID)
}

/// Client-side weapon handling. Time is always passed in, which keeps it deterministic.
public struct WeaponStateMachine: Sendable {
    /// Fire intervals are multiplied by this while overcharged, and rounds are free.
    public static let overchargeFactor = 0.65

    /// Where the moment for the second press begins, as a share of the whole reload.
    static let quickReloadStart = 0.45
    static let jamPenalty: TimeInterval = 0.7
    /// A nervous double tap is not an attempt.
    static let quickReloadDelay: TimeInterval = 0.3

    public private(set) var state: WeaponState
    public private(set) var current: WeaponID
    public private(set) var ammo: [WeaponID: AmmoCount]
    public private(set) var loadout: Loadout
    /// Rounds that follow from the last trigger pull.
    private var burstLeft = 0
    /// One attempt per reload.
    private var quick: (from: TimeInterval, moment: ClosedRange<TimeInterval>, shown: ClosedRange<Double>)?
    private var overchargedUntil: TimeInterval = -.infinity
    /// How far the weapon has spun up, its heat and its spread, 0...1, as of the last shot.
    private var spin = 0.0
    private var heat = 0.0
    private var spread = 0.0
    private var lastShot: TimeInterval = -.infinity
    private var lastInterval: TimeInterval = 0
    private var aimingSince: TimeInterval?
    /// Whether the latest shot was aimed long enough for the weapon's bonus.
    public private(set) var wasSteady = false
    private let catalog: WeaponCatalog
    private var definitions: [WeaponID: WeaponDefinition]

    public init(loadout: Loadout, catalog: WeaponCatalog = .standard, now: TimeInterval) {
        self.loadout = loadout
        self.catalog = catalog
        definitions = loadout.definitions(in: catalog)
        current = loadout.primary
        ammo = definitions.mapValues(\.fullAmmo)
        state = .idle
        state = .equipping(until: now + definition.equipDuration)
    }

    public var definition: WeaponDefinition { definitions[current] ?? catalog[current] }
    public var currentAmmo: AmmoCount { ammo[current] ?? AmmoCount(magazine: 0, reserve: 0) }

    public var canReload: Bool {
        currentAmmo.magazine < definition.magazineSize
            && (definition.infiniteReserve || currentAmmo.reserve > 0)
    }

    public func reloadProgress(now: TimeInterval) -> Double? {
        guard case .reloading(let started, let until) = state, until > started else { return nil }
        let part = min(1, max(0, (now - started) / (until - started)))
        guard definition.loadsSingly == true else { return part }
        return (Double(currentAmmo.magazine) + part) / Double(definition.magazineSize)
    }

    /// Where the moment for the second press lies on the scale of `reloadProgress`. Nil once it was used.
    public var quickReloadRange: ClosedRange<Double>? {
        guard case .reloading = state else { return nil }
        return quick?.shown
    }

    // MARK: What firing does to the weapon

    /// 0 = closed, 1 = as wide as it gets.
    public func spreadLevel(now: TimeInterval) -> Double {
        guard let profile = definition.spread else { return 0 }
        return max(0, spread - max(0, now - lastShot - definition.fireInterval) * profile.recoveryPerSecond)
    }

    /// 0 = cold, 1 = at the limit. Falls to 0 while an overheated weapon recovers.
    public func heatLevel(now: TimeInterval) -> Double {
        if case .overheated(let started, let until) = state { return max(0, 1 - (now - started) / max(0.01, until - started)) }
        guard let profile = definition.heat else { return 0 }
        return max(0, heat - max(0, now - lastShot - 0.35) * profile.coolingPerSecond)
    }

    public mutating func setAiming(_ isAiming: Bool, now: TimeInterval) {
        if !isAiming { aimingSince = nil } else if aimingSince == nil { aimingSince = now }
    }

    /// 0...1 towards the bonus for holding the aim. Nil for weapons without one and while not aiming.
    public func steadiness(now: TimeInterval) -> Double? {
        guard let profile = definition.steady, let aimingSince else { return nil }
        let start = max(aimingSince + definition.aimDuration, lastShot + definition.fireInterval)
        return min(1, max(0, (now - start) / profile.after))
    }

    public func isOvercharged(now: TimeInterval) -> Bool { now < overchargedUntil }

    /// Rounds are free and come faster until then. Also fills the magazines.
    public mutating func overcharge(until: TimeInterval) {
        overchargedUntil = until
        for (id, definition) in definitions { ammo[id]?.magazine = definition.magazineSize }
        switch state {
        case .reloading, .empty, .overheated: settle()
        default: break
        }
        heat = 0
    }

    // MARK: Actions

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
            return shoot(now: now, isLast: burstLeft == 0)
        case .reloading(_, let until) where now >= until:
            ammo[current] = Self.reloaded(currentAmmo, definition: definition)
            guard definition.loadsSingly == true else {
                settle()
                return [.reloadCompleted(current)]
            }
            guard canReload else {
                settle()
                return [.roundLoaded(current), .reloadCompleted(current)]
            }
            state = .reloading(started: until, until: until + definition.reloadDuration)
            return [.roundLoaded(current)] + update(now: now)
        case .overheated(_, let until) where now >= until:
            heat = 0
            settle()
            return [.cooledDown(current)]
        case .switching(let target, let until) where now >= until:
            current = target
            calmDown()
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
        events += shoot(now: now, isLast: burstLeft == 0)
        return events
    }

    private mutating func shoot(now: TimeInterval, isLast: Bool) -> [WeaponEvent] {
        let weapon = definition, isFree = isOvercharged(now: now)
        wasSteady = steadiness(now: now) == 1
        if !isFree { ammo[current, default: AmmoCount(magazine: 0, reserve: 0)].magazine -= 1 }
        var rest = isLast ? weapon.burst?.pause ?? weapon.fireInterval : weapon.fireInterval
        if let profile = weapon.spinUp {
            let idle = now - lastShot - lastInterval
            if idle > 0.1 { spin = max(0, spin - idle / 0.7) }
            rest *= profile.slowest + (1 - profile.slowest) * spin
            spin = min(1, spin + rest / profile.duration)
        }
        if isFree { rest *= Self.overchargeFactor }
        spread = min(1, spreadLevel(now: now) + (weapon.spread?.perShot ?? 0))
        heat = isFree ? 0 : heatLevel(now: now) + (weapon.heat?.perShot ?? 0)
        lastShot = now
        lastInterval = rest
        state = .firing(until: now + rest)
        let fired = WeaponEvent.fired(current, remaining: currentAmmo.magazine)
        guard let profile = weapon.heat, heat >= 1 else { return [fired] }
        burstLeft = 0
        state = .overheated(started: now, until: now + profile.recovery)
        return [fired, .overheated(current)]
    }

    public mutating func reload(now: TimeInterval) -> [WeaponEvent] {
        var events = update(now: now)
        if case .reloading = state { return events + attemptQuickReload(now: now) }
        guard canReload else { return events }
        switch state {
        case .idle, .empty, .firing: break
        default: return events
        }
        burstLeft = 0
        let rounds = definition.loadsSingly == true ? definition.magazineSize - currentAmmo.magazine : 1
        state = .reloading(started: now, until: now + definition.reloadDuration)
        let total = definition.reloadDuration * Double(rounds), from = total * Self.quickReloadStart, to = from + min(0.38, max(0.22, total * 0.17))
        func shown(_ time: TimeInterval) -> Double {
            let part = time / definition.reloadDuration
            return definition.loadsSingly == true ? (Double(currentAmmo.magazine) + part) / Double(definition.magazineSize) : part
        }
        quick = (now, (now + from)...(now + to), shown(from)...min(1, shown(to)))
        events.append(.reloadStarted(current, duration: definition.reloadDuration * Double(rounds)))
        return events
    }

    private mutating func attemptQuickReload(now: TimeInterval) -> [WeaponEvent] {
        guard let attempt = quick, now - attempt.from >= Self.quickReloadDelay, case .reloading(let started, let until) = state else { return [] }
        quick = nil
        guard attempt.moment.contains(now) else {
            state = .reloading(started: started + Self.jamPenalty, until: until + Self.jamPenalty)
            return [.reloadJammed(current)]
        }
        ammo[current] = Self.filled(currentAmmo, definition: definition)
        settle()
        return [.reloadPerfected(current)]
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
        overchargedUntil = -.infinity
        state = .eliminated
    }

    /// Starts over with full magazines, optionally with other weapons.
    public mutating func respawn(with new: Loadout? = nil, now: TimeInterval) {
        burstLeft = 0
        overchargedUntil = -.infinity
        if let new {
            loadout = new
            definitions = new.definitions(in: catalog)
        }
        ammo = definitions.mapValues(\.fullAmmo)
        current = loadout.primary
        calmDown()
        state = .equipping(until: now + definition.equipDuration)
    }

    /// Fills up every weapon without interrupting anything but a reload.
    public mutating func refill() {
        ammo = definitions.mapValues(\.fullAmmo)
        switch state {
        case .reloading, .empty: settle()
        default: break
        }
    }

    /// Applies an authoritative ammo correction from the host.
    public mutating func applySync(weapon: WeaponID, ammo corrected: AmmoCount) {
        guard ammo[weapon] != nil else { return }
        ammo[weapon] = corrected
        if weapon == current, state == .idle || state == .empty { settle() }
    }

    private mutating func settle() { state = currentAmmo.magazine > 0 ? .idle : .empty }

    private mutating func calmDown() {
        spin = 0
        heat = 0
        spread = 0
        lastShot = -.infinity
        aimingSince = nil
    }

    /// The ammunition after everything that can be loaded was loaded.
    static func filled(_ ammo: AmmoCount, definition: WeaponDefinition) -> AmmoCount {
        var ammo = ammo
        for _ in 0..<(definition.loadsSingly == true ? definition.magazineSize : 1) { ammo = reloaded(ammo, definition: definition) }
        return ammo
    }

    /// The ammunition after one reload, or after one round for weapons loaded round by round.
    static func reloaded(_ ammo: AmmoCount, definition: WeaponDefinition) -> AmmoCount {
        let needed = definition.magazineSize - ammo.magazine
        guard needed > 0 else { return ammo }
        let wanted = definition.loadsSingly == true ? 1 : needed
        if definition.infiniteReserve { return AmmoCount(magazine: ammo.magazine + wanted, reserve: ammo.reserve) }
        let moved = min(wanted, ammo.reserve)
        return AmmoCount(magazine: ammo.magazine + moved, reserve: ammo.reserve - moved)
    }
}
