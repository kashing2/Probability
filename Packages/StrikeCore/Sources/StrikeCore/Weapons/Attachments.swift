import Foundation

public enum AttachmentSlot: String, Codable, CaseIterable, Sendable {
    case muzzle, sight, magazine, grip, action

    public var displayName: String { rawValue.uppercased() }
}

/// Parts that change how a weapon handles. Each one gives something up for what it adds, so a
/// player without any is not at a disadvantage.
public enum AttachmentID: String, Codable, CaseIterable, Sendable {
    case compensator, longBarrel, suppressor
    case quickSight, scope
    case extendedMagazine, fastMagazine
    case steadyGrip, lightGrip
    case rapidAction, heavyAction

    public var slot: AttachmentSlot {
        switch self {
        case .compensator, .longBarrel, .suppressor: .muzzle
        case .quickSight, .scope: .sight
        case .extendedMagazine, .fastMagazine: .magazine
        case .steadyGrip, .lightGrip: .grip
        case .rapidAction, .heavyAction: .action
        }
    }

    public var name: String {
        switch self {
        case .compensator: "COMPENSATOR"
        case .longBarrel: "LONG BARREL"
        case .suppressor: "SUPPRESSOR"
        case .quickSight: "QUICK SIGHT"
        case .scope: "SCOPE"
        case .extendedMagazine: "BIG MAGAZINE"
        case .fastMagazine: "FAST MAGAZINE"
        case .steadyGrip: "STEADY GRIP"
        case .lightGrip: "LIGHT GRIP"
        case .rapidAction: "RAPID ACTION"
        case .heavyAction: "HEAVY ACTION"
        }
    }

    /// Coins. Bought once, then fits every weapon.
    public var price: Int {
        switch self {
        case .fastMagazine, .quickSight, .lightGrip: 300
        case .compensator, .steadyGrip: 450
        case .extendedMagazine, .scope, .longBarrel: 600
        case .suppressor: 800
        case .rapidAction, .heavyAction: 1000
        }
    }

    public var effect: AttachmentEffect {
        switch self {
        case .compensator: .init(range: 0.85, spread: 0.7, recoil: 0.6)
        case .longBarrel: .init(equip: 1.2, aim: 1.15, range: 1.4)
        case .suppressor: .init(range: 0.8, recoil: 0.8, isSilent: true)
        case .quickSight: .init(aim: 0.6, recoil: 1.12, sight: "OPEN SIGHT, OR LESS ZOOM")
        case .scope: .init(aim: 1.35, sight: "2.5X SCOPE, OR MORE ZOOM")
        case .extendedMagazine: .init(reload: 1.2, equip: 1.08, magazine: 1.35)
        case .fastMagazine: .init(reload: 0.72, magazine: 0.85)
        case .steadyGrip: .init(aim: 1.15, spread: 0.6, recoil: 0.75)
        case .lightGrip: .init(equip: 0.65, aim: 0.85, spread: 1.25, recoil: 1.25)
        case .rapidAction: .init(damage: 0.92, fireInterval: 0.87, heat: 1.15)
        case .heavyAction: .init(damage: 1.13, fireInterval: 1.15, recoil: 1.2)
        }
    }
}

/// Factors on a weapon's values. 1 leaves a value alone.
public struct AttachmentEffect: Equatable, Sendable {
    public var damage = 1.0
    public var fireInterval = 1.0
    public var reload = 1.0
    public var equip = 1.0
    public var aim = 1.0
    public var range = 1.0
    public var magazine = 1.0
    public var spread = 1.0
    public var recoil = 1.0
    public var heat = 1.0
    /// What it does to the view while aiming.
    public var sight: String?
    /// Players who are hit are not told where the shot came from.
    public var isSilent = false

    /// What gets better and what gets worse, for the armory.
    public var changes: [(text: String, isGood: Bool)] {
        func change(_ factor: Double, _ name: String, lessIsBetter: Bool = false) -> (text: String, isGood: Bool)? {
            let percent = Int(((factor - 1) * 100).rounded())
            guard percent != 0 else { return nil }
            return ("\(percent > 0 ? "+" : "")\(percent)% \(name)", (percent < 0) == lessIsBetter)
        }
        let all = [change(damage, "DAMAGE"), change(1 / fireInterval, "FIRE RATE"), change(magazine, "ROUNDS"),
                   change(reload, "RELOAD TIME", lessIsBetter: true), change(range, "RANGE"),
                   change(aim, "AIM TIME", lessIsBetter: true), sight.map { ($0, true) },
                   change(equip, "DRAW TIME", lessIsBetter: true), change(spread, "SPREAD", lessIsBetter: true),
                   change(recoil, "RECOIL", lessIsBetter: true), change(heat, "HEAT", lessIsBetter: true),
                   isSilent ? ("HIDES YOUR DIRECTION", true) : nil].compactMap { $0 }
        return all.filter(\.isGood) + all.filter { !$0.isGood }
    }
}

/// The parts on one weapon, at most one per slot.
public struct Fitting: Codable, Equatable, Sendable {
    public private(set) var attachments: [AttachmentID] = []

    public init(_ attachments: [AttachmentID] = []) { attachments.forEach { self[$0.slot] = $0 } }

    public init(from decoder: Decoder) throws {
        // Parts this version does not know are dropped.
        let names = try decoder.singleValueContainer().decode([String].self)
        self.init(names.compactMap(AttachmentID.init(rawValue:)))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(attachments.map(\.rawValue))
    }

    public subscript(slot: AttachmentSlot) -> AttachmentID? {
        get { attachments.first { $0.slot == slot } }
        set {
            attachments.removeAll { $0.slot == slot }
            if let newValue, newValue.slot == slot { attachments.append(newValue) }
            attachments.sort { $0.rawValue < $1.rawValue }
        }
    }
}

extension WeaponDefinition {
    public func fitted(with fitting: Fitting?) -> WeaponDefinition {
        guard let fitting, !fitting.attachments.isEmpty else { return self }
        var w = self
        for e in fitting.attachments.map(\.effect) {
            w.damage = max(1, Int((Double(w.damage) * e.damage).rounded()))
            w.fireInterval *= e.fireInterval
            w.burst?.pause *= e.fireInterval
            w.reloadDuration *= e.reload
            w.equipDuration *= e.equip
            w.aimDuration *= e.aim
            w.effectiveRange *= e.range
            w.magazineSize = max(1, Int((Double(w.magazineSize) * e.magazine).rounded()))
            w.recoil.kickBack *= e.recoil
            w.recoil.kickUp *= e.recoil
            w.recoil.pitch *= e.recoil
            w.recoil.yawJitter *= e.recoil
            w.spread?.perShot *= e.spread
            w.heat?.perShot *= e.heat
        }
        switch fitting[.sight] {
        case .scope:
            w.aimZoom = sight == .scope ? min(6, aimZoom * 1.5) : 2.5
            w.sight = .scope
            w.mountedSight = .scope
        case .quickSight:
            if sight == .scope { w.aimZoom = max(1.5, aimZoom * 0.6) } else { w.sight = .reflex }
            w.mountedSight = .quickSight
        default: break
        }
        return w
    }
}

/// Look of the player's own weapons. Never affects the game.
public enum WeaponFinish: String, Codable, CaseIterable, Sendable {
    case standard, arctic, crimson, midnight, gold

    public var name: String { self == .standard ? "FACTORY" : rawValue.uppercased() }

    public var price: Int {
        switch self {
        case .standard: 0
        case .arctic, .crimson: 400
        case .midnight: 700
        case .gold: 2000
        }
    }
}
