import Foundation

/// What a mission asks for, worked out for the room it takes place in.
///
/// Every place is chosen from where the player can actually walk to, so a plan can always be completed.
public struct MissionPlan: Equatable, Sendable {
    public struct Stage: Equatable, Sendable {
        public var kind: MissionKind
        public var title: String
        public var detail: String
        public var objectives: [Objective]
        public var guards: [Guard]
        /// Seconds from the start of the stage.
        public var limit: TimeInterval?
        /// Where the hostage waits.
        public var hostage: Vec3?
    }

    public struct Guard: Equatable, Sendable {
        public var kind: FoeKind
        public var route: [Vec3]
        public var isCommander = false
    }

    public var stages: [Stage]
    public var extraction: Vec3

    /// Smallest scanned floor, in square metres, that a mission makes sense on.
    public static let minimumArea = 4.0

    public init(kind: MissionKind, difficulty: RaidDifficulty, layout: SpaceLayout, start: Vec3, teamSize: Int = 1, using generator: inout SeededGenerator) {
        var planner = Planner(layout: layout, start: start, difficulty: difficulty, teamSize: teamSize, generator: generator)
        extraction = planner.extraction()
        let kinds: [MissionKind]
        if kind == .campaign {
            let first: [MissionKind] = [.stealth, .intel, .salvage], second: [MissionKind] = [.defend, .eliminate], third: [MissionKind] = [.rescue, .evacuate]
            kinds = [first, second, third].compactMap { $0.randomElement(using: &planner.generator) }
        } else {
            kinds = [kind]
        }
        stages = kinds.enumerated().map { planner.stage($1, number: $0) }
        if !kinds.contains(.evacuate) || kinds.last != .evacuate {
            stages.append(Stage(kind: .evacuate, title: "GET OUT", detail: kinds.last == .rescue ? "Bring the hostage to the extraction point." : "Reach the extraction point.",
                                objectives: [planner.objective(.extraction, at: extraction)], guards: [], limit: nil, hostage: nil))
        }
        generator = planner.generator
    }
}

private struct Planner {
    let layout: SpaceLayout
    let start: Vec3
    let difficulty: RaidDifficulty
    let teamSize: Int
    var generator: SeededGenerator
    /// Places people can walk to from the start, with the distance.
    private let places: [(position: Vec3, distance: Double)]
    private var used: [Vec3] = []
    private var nextID = 1

    init(layout: SpaceLayout, start: Vec3, difficulty: RaidDifficulty, teamSize: Int, generator: SeededGenerator) {
        self.layout = layout
        self.start = layout.nearestWalkable(to: start, within: 3) ?? Vec3(start.x, layout.map.floor, start.z)
        self.difficulty = difficulty
        self.teamSize = max(1, teamSize)
        self.generator = generator
        let field = layout.field(to: [self.start])
        var places: [(Vec3, Double)] = []
        layout.map.forEachKnown { cell, ground, _ in
            guard ground == .free, cell.x.isMultiple(of: 3), cell.z.isMultiple(of: 3) else { return }
            let p = layout.map.center(of: cell)
            if layout.isWalkable(p), let d = field.distance(from: p) { places.append((p, d)) }
        }
        self.places = places.isEmpty ? [(self.start, 0)] : places
    }

    var reach: Double { places.map(\.distance).max() ?? 0 }

    mutating func objective(_ kind: Objective.Kind, at position: Vec3?, radius: Double = 1) -> Objective {
        defer { nextID += 1 }
        return Objective(id: nextID, kind: kind, position: position, radius: radius)
    }

    /// Far from the start and from everything already chosen, with some luck in it.
    mutating func place(farFromStart weight: Double = 1, in room: Int? = nil) -> Vec3 {
        var best: (Vec3, Double)?
        for candidate in places.shuffled(using: &generator).prefix(80) {
            if let room, layout.roomID(at: candidate.position) != room { continue }
            let gap = used.map { ($0 - candidate.position).length }.min() ?? 3
            let score = min(6, candidate.distance) * weight + min(3, gap) * 1.6 + Double.random(in: 0...1.5, using: &generator)
            if score > best?.1 ?? -.infinity { best = (candidate.position, score) }
        }
        let chosen = best?.0 ?? places[0].position
        used.append(chosen)
        return chosen
    }

    /// A door the player can reach, or simply where they stand now.
    mutating func extraction() -> Vec3 {
        let doors = layout.entries.filter { $0.kind != .window }.compactMap { e in layout.nearestWalkable(to: e.position + e.facing * 0.5) }
            .filter { door in places.contains { ($0.position - door).length < 0.5 } }
        let spot = doors.min { ($0 - start).length < ($1 - start).length } ?? start
        used.append(spot)
        return spot
    }

    /// Several points to walk between, near a centre.
    mutating func route(around center: Vec3? = nil) -> [Vec3] {
        let far = places.filter { $0.distance > min(2.4, reach * 0.5) }
        let near = center.map { c in far.filter { ($0.position - c).length < 2.2 } } ?? far
        let pool = near.count >= 2 ? near : far.count >= 2 ? far : places
        var points: [Vec3] = []
        for _ in 0..<Int.random(in: 2...4, using: &generator) {
            let pick = (0..<6).compactMap { _ in pool.randomElement(using: &generator)?.position }
                .max { a, b in (points.map { ($0 - a).length }.min() ?? 0) < (points.map { ($0 - b).length }.min() ?? 0) }
            if let pick { points.append(pick) }
        }
        return points
    }

    /// Fewer in a small flat: people have to have a chance to stay unseen.
    var guardCount: Int {
        let area = layout.map.freeArea
        return max(2, min(7, Int(((2 + area / 9) * difficulty.count * (0.75 + 0.25 * Double(teamSize))).rounded())))
    }

    mutating func guards(_ count: Int, near targets: [Vec3] = []) -> [MissionPlan.Guard] {
        (0..<max(1, count)).map { i in
            let kind: FoeKind = i > 0 && i % 4 == 3 ? .vanguard : i % 3 == 2 ? .marksman : .vanta
            return MissionPlan.Guard(kind: kind, route: route(around: targets.isEmpty ? nil : targets[i % targets.count]))
        }
    }

    /// Seconds that leave time for walking slowly between real furniture.
    func time(for stops: [Vec3], work: TimeInterval) -> TimeInterval {
        var here = start, metres = 0.0
        for stop in stops {
            metres += layout.field(to: [stop]).distance(from: here) ?? (stop - here).length
            here = stop
        }
        let easy = difficulty == .normal ? 1.5 : difficulty == .hard ? 1.2 : 1
        return ((metres / 0.45 + work) * easy + 25).rounded()
    }

    mutating func stage(_ kind: MissionKind, number: Int) -> MissionPlan.Stage {
        let title = kind.name
        switch kind {
        case .rescue:
            let spot = place()
            return .init(kind: kind, title: title, detail: "Find the hostage and hold FREE HOSTAGE.", objectives: [objective(.hostage, at: spot)],
                         guards: guards(guardCount, near: [spot]), limit: nil, hostage: spot)
        case .eliminate:
            var guards = guards(guardCount + 1)
            guards[0] = .init(kind: .vanguard, route: route(), isCommander: true)
            return .init(kind: kind, title: title, detail: "Take out every hostile. The commander wears heavy armour.",
                         objectives: [objective(.commander, at: nil), objective(.hostiles, at: nil)], guards: guards, limit: nil, hostage: nil)
        case .intel:
            let spots = (0..<3).map { _ in place(farFromStart: 0.5) }
            return .init(kind: kind, title: title, detail: "Three sets of files are hidden here.", objectives: spots.map { objective(.files, at: $0) },
                         guards: guards(guardCount, near: spots), limit: nil, hostage: nil)
        case .evacuate:
            let spots = (0..<2).map { _ in place(farFromStart: 0.6) }
            return .init(kind: kind, title: title, detail: "Shut down both beacons and reach the extraction point.",
                         objectives: spots.map { objective(.beacon, at: $0) } + [objective(.extraction, at: used[0])],
                         guards: guards(max(2, guardCount - 1), near: spots), limit: time(for: spots + [used[0]], work: 20), hostage: nil)
        case .stealth:
            let spots = (0..<2).map { _ in place() }
            return .init(kind: kind, title: title, detail: "Copy the data unseen. Walk behind them, use quiet weapons.", objectives: spots.map { objective(.terminal, at: $0) },
                         guards: guards(max(2, guardCount - 1), near: spots), limit: nil, hostage: nil)
        case .defend:
            // Somewhere with room around it.
            let open = places.max { min(1.2, layout.room(for: $0.position)) + min(3, $0.distance) * 0.1 < min(1.2, layout.room(for: $1.position)) + min(3, $1.distance) * 0.1 }?.position ?? start
            used.append(open)
            return .init(kind: kind, title: title, detail: "Start the uplink, then stay in the circle.", objectives: [objective(.uplink, at: open, radius: 1.5)], guards: [], limit: nil, hostage: nil)
        case .salvage:
            let spots = (0..<4).map { _ in place(farFromStart: 0.35) }
            return .init(kind: kind, title: title, detail: "Four crates are marked on your map.", objectives: spots.map { objective(.crate, at: $0) },
                         guards: guards(max(2, guardCount - 1)), limit: nil, hostage: nil)
        case .campaign:
            return stage(.intel, number: number)
        }
    }
}
