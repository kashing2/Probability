import Foundation

/// Scoring regions. There is deliberately no head or face region.
public enum HitZone: String, Codable, CaseIterable, Sendable {
    case torso, arm, leg

    public var damageMultiplier: Double {
        switch self {
        case .torso: 1.0
        case .arm: 0.8
        case .leg: 0.75
        }
    }
}

/// What the shooter's device believes it hit. The host validates rules and freshness, but
/// cannot see the camera, so the claim itself is trusted (see ARCHITECTURE.md, "Trust model").
public struct HitClaim: Codable, Equatable, Sendable {
    public var target: PlayerID
    public var zone: HitZone
    public var identityConfidence: Double
    public var snapshotAge: TimeInterval
    /// Metres, only when a reliable estimate exists.
    public var distance: Double?

    public init(target: PlayerID, zone: HitZone, identityConfidence: Double,
                snapshotAge: TimeInterval, distance: Double? = nil) {
        self.target = target
        self.zone = zone
        self.identityConfidence = identityConfidence
        self.snapshotAge = snapshotAge
        self.distance = distance
    }
}

public struct ShotReport: Codable, Equatable, Sendable {
    public var shotID: UInt32
    public var weapon: WeaponID
    /// Host-clock time as estimated by the shooter.
    public var firedAt: TimeInterval
    public var claim: HitClaim?
    /// Aimed long enough for the weapon's bonus.
    public var isSteady: Bool

    public init(shotID: UInt32, weapon: WeaponID, firedAt: TimeInterval, claim: HitClaim? = nil, isSteady: Bool = false) {
        self.isSteady = isSteady
        self.shotID = shotID
        self.weapon = weapon
        self.firedAt = firedAt
        self.claim = claim
    }
}

public enum ShotRejection: String, Codable, Sendable {
    case duplicate, matchNotActive, unknownShooter, shooterEliminated, badTimestamp
    case weaponNotInLoadout, outOfAmmo, reloading, fireRateExceeded
    case unknownTarget, selfTarget, targetEliminated, targetProtected, friendlyFire
    case staleTracking, lowConfidence
}

public struct AmmoCount: Codable, Equatable, Sendable {
    public var magazine: Int
    public var reserve: Int
    public init(magazine: Int, reserve: Int) {
        self.magazine = magazine
        self.reserve = reserve
    }
}

public enum MatchEvent: Codable, Equatable, Sendable {
    case shotRejected(shooter: PlayerID, shotID: UInt32, reason: ShotRejection)
    case damage(shooter: PlayerID, target: PlayerID, weapon: WeaponID, amount: Int, zone: HitZone, remaining: Int)
    /// A shield took part or all of a hit.
    case shieldHit(shooter: PlayerID, target: PlayerID, absorbed: Int, remaining: Int)
    case skillUsed(PlayerID, SkillID)
    case gadgetThrown(PlayerID, GadgetThrow)
    /// A frag hurt someone, possibly its owner.
    case blast(thrower: PlayerID, target: PlayerID, amount: Int, remaining: Int)
    /// No weapon means a frag did it.
    case elimination(shooter: PlayerID, target: PlayerID, weapon: WeaponID?, assists: [PlayerID])
    case respawn(PlayerID)
    case forfeit(PlayerID)
    case ammoSync(player: PlayerID, weapon: WeaponID, ammo: AmmoCount)
    case phaseChanged(MatchPhase)
}
