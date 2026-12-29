import Foundation

/// Which parts of the plan the team has already looked at.
public struct FogOfWar: Equatable, Sendable {
    /// Coarser than the plan, so walking around does not redraw it for every step.
    public static let cellSize = 0.4
    public private(set) var seen: Set<Cell> = []
    /// Grows with every newly seen place.
    public var revision: Int { seen.count }

    public init() {}

    static func cell(at p: Vec3) -> Cell { Cell(Int((p.x / cellSize).rounded(.down)), Int((p.z / cellSize).rounded(.down))) }

    public func isSeen(_ p: Vec3) -> Bool { seen.contains(Self.cell(at: p)) }

    /// Looks around from a phone: far in the direction of view, near by all around.
    public mutating func reveal(from view: Viewpoint, in map: SpaceMap, reach: Double = 7) {
        for i in 0..<72 {
            let turn = Double(i) / 72 * 2 * .pi, isAhead = abs(remainder(turn, 2 * .pi)) < 0.75
            let direction = Vec3(heading: view.yaw + turn), limit = isAhead ? reach : 1.6
            let ray = Ray(origin: view.position, direction: direction)
            // A little further, so the wall itself is seen as well.
            let end = min(limit, (map.distance(along: ray, limit: limit) ?? limit) + 0.25)
            var d = 0.0
            while d <= end {
                seen.insert(Self.cell(at: view.position + direction * d))
                d += Self.cellSize * 0.7
            }
        }
    }
}

/// One thing on the radar, in the player's own room coordinates.
public struct RadarBlip: Equatable, Identifiable, Sendable {
    public enum Kind: String, Sendable {
        case teammate, foe, special, boss, opponent, supply, medical, objective, extraction, mark, danger, entry, hostage, target
    }

    public var id: String
    public var kind: Kind
    public var position: Vec3
    /// Which way it looks, when that is known.
    public var heading: Double?
    /// 1 when just seen, fading to 0.
    public var strength: Double
    public var name: String?

    public init(id: String, kind: Kind, position: Vec3, heading: Double? = nil, strength: Double = 1, name: String? = nil) {
        self.id = id
        self.kind = kind
        self.position = position
        self.heading = heading
        self.strength = strength
        self.name = name
    }

    /// Shown at the rim while out of range, because it tells where to go.
    public var staysOnRim: Bool {
        switch kind {
        case .teammate, .objective, .extraction, .boss, .mark, .hostage: true
        default: false
        }
    }
}

/// What the device knows and how it finds out. Every mode has its own way.
public enum RadarStyle: Equatable, Sendable {
    /// Survival: a pulse runs outwards and shows what moves.
    case motion
    /// Missions: only what the team has seen, plus the plan of the mission.
    case tactical
    /// Raids: a turning beam that finds every enemy.
    case sweep
    /// Matches against people: teammates, and opponents who give themselves away.
    case versus

    public var name: String {
        switch self {
        case .motion: "MOTION TRACKER"
        case .tactical: "TACTICAL MAP"
        case .sweep: "SWEEP RADAR"
        case .versus: "TEAM RADAR"
        }
    }
}

public struct Radar: Sendable {
    /// Something that could be shown.
    public struct Contact: Equatable, Sendable {
        public var blip: RadarBlip
        public var isMoving: Bool
        /// Always shown: teammates, objectives and the like.
        public var isKnown: Bool

        public init(_ blip: RadarBlip, isMoving: Bool = true, isKnown: Bool = false) {
            self.blip = blip
            self.isMoving = isMoving
            self.isKnown = isKnown
        }
    }

    /// Metres from the middle to the rim.
    public static let ranges: [Double] = [4, 6, 9, 14]

    public var style: RadarStyle
    public var range = 6.0
    /// 0...1: how far the pulse has come, or how far round the beam is.
    public private(set) var phase = 0.0
    public private(set) var blips: [RadarBlip] = []
    /// Distance of the nearest moving foe, for the alarm.
    public private(set) var nearest: Double?
    private var memory: [String: (blip: RadarBlip, at: TimeInterval)] = [:]
    private var lastUpdate: TimeInterval?
    private var lastBeep: TimeInterval = -9

    public init(style: RadarStyle) {
        self.style = style
        if style == .motion { range = 6 }
    }

    /// One pulse or one turn of the beam.
    var period: TimeInterval { style == .motion ? 1.8 : 2.4 }
    private var fade: TimeInterval { style == .motion ? 2.2 : 2.6 }

    public mutating func zoom() {
        range = Self.ranges.first { $0 > range + 0.1 } ?? Self.ranges[0]
    }

    /// - Returns: whether the pulse has just started again.
    @discardableResult
    public mutating func update(_ contacts: [Contact], view: Viewpoint, now: TimeInterval) -> Bool {
        let last = lastUpdate ?? now
        lastUpdate = now
        let old = (last / period).truncatingRemainder(dividingBy: 1)
        phase = (now / period).truncatingRemainder(dividingBy: 1)
        var shown: [RadarBlip] = []
        nearest = nil
        for contact in contacts {
            let flat = (contact.blip.position - view.position).flat, distance = flat.length
            if contact.isMoving, !contact.isKnown, Self.isFoe(contact.blip.kind) { nearest = min(nearest ?? .infinity, distance) }
            if contact.isKnown {
                shown.append(contact.blip)
                continue
            }
            let isPassed: Bool = switch style {
            case .motion: contact.isMoving && distance <= range && passes(distance / range, from: old, to: phase)
            case .sweep: passes((DamageDirections.clockwiseAngle(from: view.position, yaw: view.yaw, to: contact.blip.position) / (2 * .pi) + 1).truncatingRemainder(dividingBy: 1), from: old, to: phase)
            // These are decided by whoever reports the contact.
            case .tactical, .versus: true
            }
            if isPassed { memory[contact.blip.id] = (contact.blip, now) }
        }
        let present = Set(contacts.map(\.blip.id)), fade = fade
        memory = memory.filter { present.contains($0.key) && now - $0.value.at < fade }
        for entry in memory.values {
            var blip = entry.blip
            blip.strength = max(0, 1 - (now - entry.at) / fade)
            shown.append(blip)
        }
        blips = shown.sorted { $0.id < $1.id }
        return phase < old
    }

    static func isFoe(_ kind: RadarBlip.Kind) -> Bool { [.foe, .special, .boss, .opponent].contains(kind) }

    private func passes(_ x: Double, from: Double, to: Double) -> Bool { to >= from ? x > from && x <= to : x > from || x <= to }

    /// Beeps faster the closer something is. Nil while there is nothing to warn about.
    /// - Returns: 0...1, how close it is.
    public mutating func alarm(now: TimeInterval) -> Double? {
        guard style == .motion, let nearest, nearest < 5 else { return nil }
        let closeness = min(1, max(0, 1 - (nearest - 0.8) / 4.2))
        guard now - lastBeep >= 1.5 - 1.25 * closeness else { return nil }
        lastBeep = now
        return closeness
    }

    // MARK: Contacts

    /// Everything an operation knows about, for one player.
    public static func contacts(_ s: OperationState, for me: PlayerID, layout: SpaceLayout) -> [Contact] {
        var list: [Contact] = []
        for o in s.operatives where o.id != me && o.condition != .out {
            list.append(Contact(RadarBlip(id: "o\(o.id.rawValue)", kind: o.condition == .down ? .danger : .teammate, position: o.position, heading: o.yaw, name: o.name), isKnown: true))
        }
        let isSurvival = s.config.mode.isSurvival, sees = s.operative(me).map { $0.skill == .radar && s.time < $0.skillUntil } ?? false
        for f in s.foes where f.isPresent {
            let kind: RadarBlip.Kind = f.kind.isBoss ? .boss : [.sprinter, .bloater, .screamer, .riot, .vanguard, .marksman].contains(f.kind) || f.isElite ? .special : .foe
            let blip = RadarBlip(id: "f\(f.id)", kind: kind, position: f.position, heading: isSurvival ? nil : f.yaw)
            let isMoving = f.pace > 0.08 || f.activity == .windingUp || f.activity == .striking || f.activity == .charging
            if isSurvival {
                list.append(Contact(blip, isMoving: isMoving, isKnown: sees || kind == .boss))
            } else if sees || s.time < f.spottedUntil {
                list.append(Contact(blip, isMoving: isMoving, isKnown: true))
            }
        }
        for supply in s.supplies { list.append(Contact(RadarBlip(id: "s\(supply.id)", kind: supply.kind == .medkit || supply.kind == .armor ? .medical : .supply, position: supply.position, name: supply.kind.name), isKnown: true)) }
        for mark in s.marks { list.append(Contact(RadarBlip(id: "m\(mark.id)", kind: mark.isDanger ? .danger : .mark, position: mark.position, name: s.operative(mark.by)?.name), isKnown: true)) }
        if let mission = s.mission {
            for objective in mission.objectives where !objective.isDone {
                guard let position = objective.position, objective.kind != .hostage || mission.hostage?.isFree != true else { continue }
                list.append(Contact(RadarBlip(id: "t\(objective.id)", kind: objective.kind == .extraction ? .extraction : .objective, position: position), isKnown: true))
            }
            if let hostage = mission.hostage, hostage.isFree, hostage.isAlive { list.append(Contact(RadarBlip(id: "h", kind: .hostage, position: hostage.position), isKnown: true)) }
        }
        if isSurvival {
            for entry in layout.entries where entry.kind != .opening { list.append(Contact(RadarBlip(id: "e\(entry.id)", kind: .entry, position: entry.position, heading: entry.facing.heading), isKnown: true)) }
        }
        return list
    }

    /// Where a blip is drawn: metres to the right and ahead of the player, pulled in to the rim when it is further away.
    public func place(_ p: Vec3, from view: Viewpoint, turnsWithPlayer: Bool = true) -> (right: Double, ahead: Double, isOutside: Bool) {
        let d = p - view.position, yaw = turnsWithPlayer ? view.yaw : 0
        let right = d.x * cos(yaw) - d.z * sin(yaw), ahead = -d.x * sin(yaw) - d.z * cos(yaw)
        let distance = (right * right + ahead * ahead).squareRoot()
        guard distance > range else { return (right, ahead, false) }
        return (right / distance * range, ahead / distance * range, true)
    }
}
