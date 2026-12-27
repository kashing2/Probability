import Foundation

/// One per player, chosen before the match and charged by time and by hits.
/// None of them aims, fires or makes anyone move faster.
public enum SkillID: String, Codable, CaseIterable, Sendable {
    case shield, heal, overcharge, radar, jammer, cloak

    public static let shieldStrength = 50
    public static let healAmount = 60
    /// Damage that fills the charge without waiting.
    public static let damageForFullCharge = 300.0

    public var name: String { self == .heal ? "NANO HEAL" : rawValue.uppercased() }

    public var summary: String {
        switch self {
        case .shield: "Absorbs the next \(Self.shieldStrength) damage for \(Int(duration)) seconds."
        case .heal: "Restores \(Self.healAmount) health over \(Int(duration)) seconds."
        case .overcharge: "Fires faster and uses no ammunition for \(Int(duration)) seconds."
        case .radar: "Shows where every opponent is for \(Int(duration)) seconds."
        case .jammer: "Opponents lose their markers and radar for \(Int(duration)) seconds."
        case .cloak: "Markers and radar do not show you for \(Int(duration)) seconds."
        }
    }

    /// What it does against machines, where there is nobody to hide from.
    public var raidSummary: String {
        switch self {
        case .radar: "Marks every enemy for \(Int(raidDuration)) seconds. Marked enemies take 40% more damage."
        case .jammer: "Freezes every enemy and projectile for \(Int(raidDuration)) seconds."
        case .cloak: "Enemies stop attacking you for \(Int(raidDuration)) seconds."
        default: summary
        }
    }

    public var duration: TimeInterval {
        switch self {
        case .shield, .cloak: 8
        case .heal: 4
        case .overcharge: 5
        case .radar: 3
        case .jammer: 4
        }
    }

    public var raidDuration: TimeInterval {
        switch self {
        case .radar: 6
        case .jammer: 3
        default: duration
        }
    }

    /// Seconds to a full charge without hitting anything.
    public var chargeTime: TimeInterval {
        switch self {
        case .radar: 30
        case .shield, .cloak: 40
        case .heal, .overcharge, .jammer: 45
        }
    }
}
