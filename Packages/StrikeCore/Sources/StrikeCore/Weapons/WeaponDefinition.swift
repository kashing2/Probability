import Foundation

public enum WeaponID: String, Codable, CaseIterable, Sendable {
    case vx4, triad, k9, breach, atlas, lynx, raptor, p12, magnus, wasp
}

public enum WeaponClass: String, Codable, CaseIterable, Sendable {
    case assault, smg, shotgun, support, precision, sidearm

    public var displayName: String {
        switch self {
        case .assault: "ASSAULT"
        case .smg: "SMG"
        case .shotgun: "SHOTGUN"
        case .support: "SUPPORT"
        case .precision: "PRECISION"
        case .sidearm: "SIDEARM"
        }
    }
}

public enum ReticleStyle: String, Codable, CaseIterable, Sendable {
    case cross, circleDot, chevron, dot
}

/// What the player looks over or through while aiming.
public enum SightKind: String, Codable, Sendable {
    /// Notch and post. They are lined up with the middle of the screen; nothing is drawn over them.
    case iron
    /// Open frame with a light dot.
    case reflex
    /// Magnifies, but only inside its lens.
    case scope
}

/// Cosmetic view-model motion. Units: metres and degrees.
public struct RecoilProfile: Codable, Equatable, Sendable {
    public var kickBack: Double
    public var kickUp: Double
    public var pitch: Double
    public var yawJitter: Double
    public var stiffness: Double
    public var damping: Double
}

/// Rounds fired by one trigger pull.
public struct BurstProfile: Codable, Equatable, Sendable {
    public var count: Int
    /// Rest after the last round before the trigger works again.
    public var pause: TimeInterval
}

/// Starts slowly and gets faster while firing.
public struct SpinUpProfile: Codable, Equatable, Sendable {
    /// Seconds of firing until full speed.
    public var duration: TimeInterval
    /// Time between the first rounds, as a multiple of `fireInterval`.
    public var slowest: Double
}

/// Long bursts overheat the weapon, which then has to cool down.
public struct HeatProfile: Codable, Equatable, Sendable {
    /// Share of the limit each round adds.
    public var perShot: Double
    public var coolingPerSecond: Double
    /// How long an overheated weapon does not fire.
    public var recovery: TimeInterval
}

/// The reticle opens while firing. Shots at a body always count; what shrinks is the margin beside it.
public struct SpreadProfile: Codable, Equatable, Sendable {
    public var perShot: Double
    public var recoveryPerSecond: Double
}

/// Extra damage for aiming without firing for a moment.
public struct SteadyProfile: Codable, Equatable, Sendable {
    public var after: TimeInterval
    public var multiplier: Double
}

/// Fictional game-balance parameters, edited in `Weapons.json`.
public struct WeaponDefinition: Codable, Equatable, Identifiable, Sendable {
    public var id: WeaponID
    public var name: String
    public var weaponClass: WeaponClass
    public var summary: String
    public var damage: Int
    public var magazineSize: Int
    public var reserveAmmo: Int
    public var infiniteReserve: Bool
    public var isAutomatic: Bool
    public var burst: BurstProfile?
    public var fireInterval: TimeInterval
    public var reloadDuration: TimeInterval
    public var equipDuration: TimeInterval
    public var aimDuration: TimeInterval
    public var sight: SightKind
    /// Magnification inside the lens of a scope, 1 for every other sight.
    public var aimZoom: Double
    /// Set when a bought sight replaces the one the weapon came with.
    public var mountedSight: AttachmentID?
    /// Damage is full up to this distance (metres) when distance is known.
    public var effectiveRange: Double
    /// Multiplier at twice the effective range and beyond.
    public var minimumRangeMultiplier: Double
    /// How far beside a body a shot still counts, in torso lengths. Wide for shot patterns.
    public var aimTolerance: Double
    public var reticle: ReticleStyle
    public var recoil: RecoilProfile
    public var spinUp: SpinUpProfile?
    public var heat: HeatProfile?
    public var spread: SpreadProfile?
    public var steady: SteadyProfile?
    /// Loads round by round. `reloadDuration` is then the time for one, and firing keeps what is loaded.
    public var loadsSingly: Bool?
    /// The bolt or pump is worked by hand after every shot.
    public var isManuallyCycled: Bool?
    /// Goes through everything in its path. Raids only.
    public var pierces: Bool?

    /// Linear falloff from `effectiveRange` to double that distance.
    public func rangeMultiplier(distance: Double?) -> Double {
        guard let distance, distance > effectiveRange, effectiveRange > 0 else { return 1 }
        let t = min(1, (distance - effectiveRange) / effectiveRange)
        return 1 - (1 - minimumRangeMultiplier) * t
    }

    public func damage(zone: HitZone, distance: Double?, isSteady: Bool = false) -> Int {
        let bonus = isSteady ? steady?.multiplier ?? 1 : 1
        return max(1, Int((Double(damage) * bonus * zone.damageMultiplier * rangeMultiplier(distance: distance)).rounded()))
    }

    /// Metres between the eye and the point on the sight line that the model is built around, while aiming.
    /// Chosen per sight, so frames and lenses all appear about the same size.
    public var eyeDistance: Double {
        // Pistols are held at arm's length.
        let isPistol = id == .p12 || id == .magnus
        switch mountedSight {
        case .scope where !Self.hasOwnScope(id): return isPistol ? 0.115 : 0.082
        case .quickSight where !Self.hasOwnScope(id): return isPistol ? 0.140 : 0.064
        default: break
        }
        return switch id {
        case .p12: 0.17
        case .magnus: 0.175
        case .k9, .wasp: 0.125
        case .triad, .breach: 0.115
        case .atlas: 0.105
        case .vx4: 0.095
        case .lynx: 0.141
        case .raptor: 0.183
        }
    }

    /// Centre and radius of the lens, on the same scale. Nil without a scope.
    public var lens: (offset: Double, radius: Double)? {
        guard sight == .scope else { return nil }
        return switch id {
        case .raptor: (0.106, 0.0172)
        case .lynx: (0.075, 0.0147)
        default: (-0.008, 0.0200)
        }
    }

    /// Weapons that come with a scope keep it: a bought sight only changes its magnification.
    public static func hasOwnScope(_ id: WeaponID) -> Bool { id == .lynx || id == .raptor }

    /// Seconds from an empty magazine to a full one.
    public var fullReloadDuration: TimeInterval { loadsSingly == true ? reloadDuration * Double(magazineSize) : reloadDuration }

    /// Whether each shot should feel like a heavy one.
    public var isHeavy: Bool { damage >= 50 }

    /// Average seconds between rounds while firing as fast as possible.
    public var sustainedInterval: TimeInterval {
        guard let burst else { return fireInterval }
        return (fireInterval * Double(burst.count - 1) + burst.pause) / Double(burst.count)
    }

    public var fullAmmo: AmmoCount { AmmoCount(magazine: magazineSize, reserve: reserveAmmo) }
}

public struct WeaponCatalog: Sendable {
    public enum LoadError: Error, Equatable {
        case missingResource
        case missingWeapon(WeaponID)
        case invalidValue(WeaponID, String)
    }

    private let byID: [WeaponID: WeaponDefinition]
    public let all: [WeaponDefinition]

    public init(json: Data) throws {
        let list = try JSONDecoder().decode([WeaponDefinition].self, from: json)
        for w in list {
            if w.damage <= 0 { throw LoadError.invalidValue(w.id, "damage") }
            if w.magazineSize <= 0 { throw LoadError.invalidValue(w.id, "magazineSize") }
            if w.fireInterval <= 0 { throw LoadError.invalidValue(w.id, "fireInterval") }
            if let burst = w.burst, burst.count < 2 || burst.pause < w.fireInterval { throw LoadError.invalidValue(w.id, "burst") }
            if (w.sight == .scope) != (w.aimZoom > 1) { throw LoadError.invalidValue(w.id, "aimZoom") }
            if !(0...0.5).contains(w.aimTolerance) { throw LoadError.invalidValue(w.id, "aimTolerance") }
            if let spin = w.spinUp, spin.duration <= 0 || spin.slowest < 1 { throw LoadError.invalidValue(w.id, "spinUp") }
            if let heat = w.heat, !(0..<1).contains(heat.perShot) || heat.coolingPerSecond <= 0 { throw LoadError.invalidValue(w.id, "heat") }
            if w.reloadDuration <= 0 { throw LoadError.invalidValue(w.id, "reloadDuration") }
        }
        byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        for id in WeaponID.allCases where byID[id] == nil { throw LoadError.missingWeapon(id) }
        all = list
    }

    public static func bundled() throws -> WeaponCatalog {
        guard let url = Bundle.module.url(forResource: "Weapons", withExtension: "json") else {
            throw LoadError.missingResource
        }
        return try WeaponCatalog(json: Data(contentsOf: url))
    }

    /// The catalog shipped inside the package. A broken bundle is a build error, covered by tests.
    public static let standard: WeaponCatalog = {
        do { return try bundled() } catch { fatalError("Weapons.json is invalid: \(error)") }
    }()

    public subscript(id: WeaponID) -> WeaponDefinition {
        guard let definition = byID[id] else { preconditionFailure("Catalog validated at init") }
        return definition
    }
}
