import Foundation

public enum WeaponID: String, Codable, CaseIterable, Sendable {
    case vx4, k9, raptor, p12
}

public enum WeaponClass: String, Codable, Sendable {
    case assault, smg, precision, sidearm

    public var displayName: String {
        switch self {
        case .assault: "ASSAULT"
        case .smg: "SMG"
        case .precision: "PRECISION"
        case .sidearm: "SIDEARM"
        }
    }
}

public enum ReticleStyle: String, Codable, CaseIterable, Sendable {
    case cross, circleDot, chevron, dot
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

/// Parameters for the procedural synthesizer; every sound is generated in code.
public struct SoundProfile: Codable, Equatable, Sendable {
    public var bodyFrequency: Double
    public var bodyDecay: Double
    public var noiseDecay: Double
    public var brightness: Double
    public var gain: Double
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
    public var fireInterval: TimeInterval
    public var reloadDuration: TimeInterval
    public var equipDuration: TimeInterval
    public var aimDuration: TimeInterval
    /// Visual magnification of the sight picture while aiming.
    public var aimZoom: Double
    /// Damage is full up to this distance (metres) when distance is known.
    public var effectiveRange: Double
    /// Multiplier at twice the effective range and beyond.
    public var minimumRangeMultiplier: Double
    public var reticle: ReticleStyle
    public var recoil: RecoilProfile
    public var sound: SoundProfile

    /// Linear falloff from `effectiveRange` to double that distance.
    public func rangeMultiplier(distance: Double?) -> Double {
        guard let distance, distance > effectiveRange, effectiveRange > 0 else { return 1 }
        let t = min(1, (distance - effectiveRange) / effectiveRange)
        return 1 - (1 - minimumRangeMultiplier) * t
    }

    public func damage(zone: HitZone, distance: Double?) -> Int {
        max(1, Int((Double(damage) * zone.damageMultiplier * rangeMultiplier(distance: distance)).rounded()))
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
