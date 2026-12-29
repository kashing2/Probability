import Foundation

/// What can be had between the rounds of a duel.
public enum ShopItem: Codable, Hashable, Sendable {
    case weapon(WeaponID)
    case armor
    case gadget(GadgetID)
    /// Free, but only one at a time.
    case skill(SkillID)

    enum Slot { case primary, sidearm, armor, gadget, skill }

    var slot: Slot {
        switch self {
        case .weapon(let id): DuelRule.isSidearm(id) ? .sidearm : .primary
        case .armor: .armor
        case .gadget: .gadget
        case .skill: .skill
        }
    }

    /// Whether buying `other` gives this one back.
    public func replaces(_ other: ShopItem) -> Bool { slot == other.slot }

    public var price: Int {
        switch self {
        case .weapon(let id):
            switch id {
            case .p12: 0
            case .magnus: 500
            case .wasp: 600
            case .k9: 900
            case .breach: 1000
            case .triad: 1300
            case .vx4: 1400
            case .lynx: 1500
            case .atlas: 1700
            case .raptor: 2000
            }
        case .armor: 400
        case .gadget(.frag): 300
        case .gadget: 200
        case .skill: 0
        }
    }
}

/// The money of a duel. It has nothing to do with the player's coins and is gone after the match.
public enum DuelRule {
    public static let armor = 50
    public static let maximumCash = 6000
    static let start = 800
    static let win = 900
    /// Losing several in a row pays more each time, so nobody is out of it for good.
    static let losses = [1200, 1500, 1800]
    static let elimination = 200
    static let perDamage = 2
    /// Time to look at the result of a round.
    static let pause: TimeInterval = 4
    /// Time to spread out after shopping.
    static let countdown: TimeInterval = 4

    public static func isSidearm(_ id: WeaponID) -> Bool { [.p12, .magnus, .wasp].contains(id) }
}

/// What one player takes into a round.
struct DuelKit: Equatable, Sendable {
    var cash: Int
    var primary: WeaponID?
    var sidearm = WeaponID.p12
    var armor = 0
    var gadget: GadgetID
    var gadgets = 0
    var skill: SkillID

    /// The kit with these bought, or nil when the money does not reach.
    func with(_ items: [ShopItem]) -> DuelKit? {
        var kit = self
        for item in items {
            kit.cash -= item.price
            switch item {
            case .weapon(let id): if DuelRule.isSidearm(id) { kit.sidearm = id } else { kit.primary = id }
            case .armor: kit.armor = DuelRule.armor
            case .gadget(let id):
                kit.gadget = id
                kit.gadgets = id.count
            case .skill(let id): kit.skill = id
            }
        }
        return kit.cash >= 0 ? kit : nil
    }

    /// Whether the player has it already, so there is nothing to buy.
    func has(_ item: ShopItem) -> Bool {
        switch item {
        case .weapon(let id): id == primary || id == sidearm
        case .armor: armor >= DuelRule.armor
        case .gadget(let id): gadget == id && gadgets >= id.count
        case .skill(let id): skill == id
        }
    }
}
