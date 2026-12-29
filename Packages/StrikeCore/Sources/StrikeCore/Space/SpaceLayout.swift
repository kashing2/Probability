import Foundation

/// Something in the room that a game can use.
public struct SpaceFeature: Equatable, Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        /// Opening between two rooms, or one the phone recognised as a door.
        case door
        case window
        /// The scan ends here although nothing is in the way.
        case opening
    }

    public var kind: Kind
    /// On the floor for doors and openings, in the middle of the glass for windows.
    public var position: Vec3
    /// Into the known room.
    public var facing: Vec3
    public var width: Double

    public var id: String { "\(kind.rawValue) \(Int(position.x * 10)) \(Int(position.z * 10))" }

    public init(kind: Kind, position: Vec3, facing: Vec3, width: Double) {
        self.kind = kind
        self.position = position
        self.facing = facing
        self.width = width
    }
}

public struct Room: Equatable, Identifiable, Sendable {
    public let id: Int
    /// The place in it that is farthest from everything.
    public let center: Vec3
    /// Square metres.
    public let area: Double
}

/// A place to hide behind.
public struct CoverSpot: Equatable, Sendable {
    public var position: Vec3
    /// Towards the thing that gives cover.
    public var towards: Vec3
    public var height: Double
    /// Low enough to shoot over.
    public var isLow: Bool { height < SpaceMap.wallHeight }
}

/// The floor plan understood: rooms, ways in, cover, and where a body fits through.
public struct SpaceLayout: Sendable {
    public let map: SpaceMap
    public let rooms: [Room]
    /// Doors, windows and openings.
    public let entries: [SpaceFeature]
    public let cover: [CoverSpot]
    /// Per square: the room it belongs to, or -1.
    private let roomOf: [Int16]
    /// Per square: distance to the nearest thing in the way, in tenths of a square.
    let clearance: [Int32]

    /// Half the width of someone walking.
    static let bodyRadius = 0.22
    private static let straight: Int32 = 10
    private static let diagonal: Int32 = 14
    static let tight = Int32(bodyRadius / SpaceMap.cellSize * 10)

    public static let empty = SpaceLayout(map: SpaceMap())

    public init(map: SpaceMap, marks: [SpaceFeature] = []) {
        self.map = map
        let blocked = map.heights.indices.filter { !map.isFree($0) }
        clearance = Self.distances(on: map, from: blocked.map { ($0, 0) }, limit: .max) { _ in true }
        (rooms, roomOf) = Self.findRooms(map, clearance)
        cover = Self.findCover(map, clearance)
        entries = Self.findEntries(map, clearance, roomOf, marks)
    }

    // MARK: Reading

    /// Whether someone can stand there.
    public func isWalkable(_ p: Vec3) -> Bool { map.index(SpaceMap.cell(at: p)).map(isWalkable) ?? false }
    func isWalkable(_ i: Int) -> Bool { map.isFree(i) && clearance[i] >= Self.tight }

    /// Metres to the nearest obstacle or unknown ground.
    public func room(for p: Vec3) -> Double { map.index(SpaceMap.cell(at: p)).map { map.isFree($0) ? Double(clearance[$0]) * SpaceMap.cellSize / 10 : 0 } ?? 0 }

    public func roomID(at p: Vec3) -> Int? {
        guard let i = map.index(SpaceMap.cell(at: p)), roomOf[i] >= 0 else { return nil }
        return Int(roomOf[i])
    }

    /// The closest place to `p` where someone can stand.
    public func nearestWalkable(to p: Vec3, within reach: Double = 1.5) -> Vec3? {
        let c = SpaceMap.cell(at: p)
        if let i = map.index(c), isWalkable(i) { return Vec3(p.x, map.floor, p.z) }
        let r = Int(reach / SpaceMap.cellSize)
        var best: (Cell, Int)?
        for x in -r...r {
            for z in -r...r {
                let d = x * x + z * z
                guard d <= r * r, d < best?.1 ?? .max, let i = map.index(Cell(c.x + x, c.z + z)), isWalkable(i) else { continue }
                best = (Cell(c.x + x, c.z + z), d)
            }
        }
        return best.map { map.center(of: $0.0) }
    }

    // MARK: Paths

    /// How far every place is from the nearest of some points, walking.
    public func field(to goals: [Vec3], limit: Double = 60) -> FlowField {
        let starts = goals.compactMap { nearestWalkable(to: $0) }.compactMap { map.index(SpaceMap.cell(at: $0)) }
        let end = Int32(min(1e6, limit / SpaceMap.cellSize * 10))
        return FlowField(map: map, distance: Self.distances(on: map, from: starts.map { ($0, 0) }, limit: end, cost: { clearance[$0] < Self.tight * 2 ? 6 : 0 }) { isWalkable($0) })
    }

    /// Corner points of a walk from one place to another, or nil when there is no way.
    public func path(from a: Vec3, to b: Vec3) -> [Vec3]? {
        guard let start = nearestWalkable(to: a), let goal = nearestWalkable(to: b) else { return nil }
        let field = field(to: [goal])
        guard var here = map.index(SpaceMap.cell(at: start)), field.distance[here] != .max else { return nil }
        var cells = [here]
        while field.distance[here] > 0, let next = field.next(from: here) {
            here = next
            cells.append(here)
        }
        let points = cells.map { map.center(of: map.cell($0)) }
        // Straightens the staircase the squares make.
        var path = [start], i = 0
        while i < points.count - 1 {
            var j = points.count - 1
            while j > i + 1, !canWalkStraight(from: path.last ?? start, to: points[j]) { j -= max(1, (j - i) / 4) }
            path.append(points[j])
            i = j
        }
        return path.count > 1 ? path : [start, goal]
    }

    public func canWalkStraight(from a: Vec3, to b: Vec3) -> Bool {
        let way = (b - a).flat, n = Int((way.length / (SpaceMap.cellSize * 0.6)).rounded(.up))
        guard n > 0 else { return true }
        return (0...n).allSatisfy { isWalkable(a + way * (Double($0) / Double(n))) }
    }

    /// Dijkstra with whole-number steps, so a ring of buckets does for a queue.
    private static func distances(on map: SpaceMap, from starts: [(Int, Int32)], limit: Int32, cost: (Int) -> Int32 = { _ in 0 }, where isOpen: (Int) -> Bool) -> [Int32] {
        var result = [Int32](repeating: .max, count: map.count)
        guard !starts.isEmpty else {
            // Nothing in the way anywhere.
            return result
        }
        let ring = 32
        var buckets = [[Int32]](repeating: [], count: ring)
        for (i, d) in starts {
            result[i] = d
            buckets[0].append(Int32(i))
        }
        let w = map.width, h = map.depth
        var waiting = starts.count, now: Int32 = 0
        while waiting > 0, now <= limit {
            let slot = Int(now) % ring
            while let next = buckets[slot].popLast() {
                waiting -= 1
                let i = Int(next)
                guard result[i] == now else { continue }
                let x = i % w, z = i / w
                for (k, n) in Cell.around.enumerated() {
                    let nx = x + n.x, nz = z + n.z
                    guard nx >= 0, nz >= 0, nx < w, nz < h else { continue }
                    let j = nz * w + nx
                    guard isOpen(j) else { continue }
                    // No squeezing between two corners.
                    if k >= 4, !isOpen(z * w + nx) || !isOpen(nz * w + x) { continue }
                    let d = now + (k < 4 ? straight : diagonal) + cost(j)
                    if d < result[j] {
                        result[j] = d
                        buckets[Int(d) % ring].append(Int32(j))
                        waiting += 1
                    }
                }
            }
            now += 1
        }
        return result
    }

    // MARK: Rooms

    /// Rooms are what remains of the floor when everything as narrow as a doorway is taken away.
    private static func findRooms(_ map: SpaceMap, _ clearance: [Int32]) -> ([Room], [Int16]) {
        var labels = [Int16](repeating: -1, count: map.count)
        let core = Int32(0.52 / SpaceMap.cellSize * 10)
        var seeds: [[Int]] = [], seen = [Bool](repeating: false, count: map.count)
        for start in map.heights.indices where map.isFree(start) && clearance[start] >= core && !seen[start] {
            var stack = [start], members: [Int] = []
            seen[start] = true
            while let i = stack.popLast() {
                members.append(i)
                let c = map.cell(i)
                for n in Cell.around.prefix(4) {
                    guard let j = map.index(c + n), !seen[j], map.isFree(j), clearance[j] >= core else { continue }
                    seen[j] = true
                    stack.append(j)
                }
            }
            // About one square metre around the middle.
            if members.count >= 24 { seeds.append(members) }
        }
        if seeds.isEmpty, map.heights.contains(0) { seeds = [map.heights.indices.filter { map.isFree($0) }] }
        seeds.sort { $0.count > $1.count }
        seeds = Array(seeds.prefix(24))
        // Grow them back until they meet.
        var frontier: [Int] = []
        for (id, members) in seeds.enumerated() {
            for i in members { labels[i] = Int16(id) }
            frontier += members
        }
        while !frontier.isEmpty {
            var next: [Int] = []
            for i in frontier {
                let c = map.cell(i)
                for n in Cell.around.prefix(4) {
                    guard let j = map.index(c + n), labels[j] < 0, map.isFree(j) else { continue }
                    labels[j] = labels[i]
                    next.append(j)
                }
            }
            frontier = next
        }
        var sizes = [Int](repeating: 0, count: seeds.count)
        for l in labels where l >= 0 { sizes[Int(l)] += 1 }
        let rooms = seeds.enumerated().compactMap { id, members -> Room? in
            guard let middle = members.max(by: { clearance[$0] < clearance[$1] }) else { return nil }
            return Room(id: id, center: map.center(of: map.cell(middle)), area: Double(sizes[id]) * SpaceMap.cellSize * SpaceMap.cellSize)
        }
        return (rooms, labels)
    }

    // MARK: Ways in

    private static func findEntries(_ map: SpaceMap, _ clearance: [Int32], _ rooms: [Int16], _ marks: [SpaceFeature]) -> [SpaceFeature] {
        var found = marks
        func add(_ f: SpaceFeature) {
            if !found.contains(where: { ($0.position - f.position).flat.length < 0.9 }) { found.append(f) }
        }
        // Doors and windows the phone has recognised, then doorways between rooms, then places where the scan just ends.
        for kind in [SurfaceKind.door, .window] {
            for group in groups(in: map, where: { map.kinds[$0] == kind.rawValue && !map.isFree($0) }) where group.count >= 4 {
                let middle = mean(group, map)
                guard let facing = inwards(from: middle, map) else { continue }
                add(SpaceFeature(kind: kind == .door ? .door : .window, position: kind == .door ? middle : middle + Vec3(0, 1.35, 0), facing: facing, width: min(2, extent(group, map))))
            }
        }
        let borders = groups(in: map) { i in
            guard rooms[i] >= 0 else { return false }
            let c = map.cell(i)
            return Cell.around.prefix(4).contains { map.index(c + $0).map { rooms[$0] > rooms[i] } ?? false }
        }
        for group in borders where group.count >= 4 {
            let middle = mean(group, map)
            guard let i = map.index(SpaceMap.cell(at: middle)) ?? group.first else { continue }
            let c = map.cell(i)
            var way = Vec3.zero
            for n in Cell.around.prefix(4) { if let j = map.index(c + n), rooms[j] != rooms[i], rooms[j] >= 0 { way = way + Vec3(Double(n.x), 0, Double(n.z)) } }
            add(SpaceFeature(kind: .door, position: middle, facing: way.length > 0 ? way.normalized : Vec3(0, 0, 1), width: extent(group, map)))
        }
        let edges = groups(in: map) { i in
            guard map.isFree(i) else { return false }
            let c = map.cell(i)
            return Cell.around.prefix(4).contains { map.index(c + $0).map { map.heights[$0] == SpaceMap.unknown } ?? true }
        }
        for group in edges.sorted(by: { $0.count > $1.count }) where group.count >= 7 {
            // A long edge gives several places.
            let ordered = group.sorted { map.cell($0).x == map.cell($1).x ? map.cell($0).z < map.cell($1).z : map.cell($0).x < map.cell($1).x }
            for start in stride(from: 0, to: ordered.count, by: 18) {
                let part = Array(ordered[start..<min(ordered.count, start + 18)])
                guard part.count >= 7 else { continue }
                let middle = mean(part, map)
                let nearest = part.min { (map.center(of: map.cell($0)) - middle).length < (map.center(of: map.cell($1)) - middle).length } ?? part[0]
                let place = map.center(of: map.cell(nearest))
                guard let facing = inwards(from: place, map) else { continue }
                add(SpaceFeature(kind: .opening, position: place, facing: facing, width: min(1.8, extent(part, map))))
            }
        }
        return Array(found.prefix(40))
    }

    /// Connected squares, diagonals included.
    private static func groups(in map: SpaceMap, where isPart: (Int) -> Bool) -> [[Int]] {
        var member = [Bool](repeating: false, count: map.count)
        for i in member.indices where isPart(i) { member[i] = true }
        var result: [[Int]] = []
        for start in member.indices where member[start] {
            member[start] = false
            var stack = [start], group: [Int] = []
            while let i = stack.popLast() {
                group.append(i)
                let c = map.cell(i)
                for n in Cell.around {
                    if let j = map.index(c + n), member[j] {
                        member[j] = false
                        stack.append(j)
                    }
                }
            }
            result.append(group)
        }
        return result
    }

    private static func mean(_ group: [Int], _ map: SpaceMap) -> Vec3 {
        group.reduce(Vec3.zero) { $0 + map.center(of: map.cell($1)) } * (1 / Double(max(1, group.count)))
    }

    private static func extent(_ group: [Int], _ map: SpaceMap) -> Double {
        let cells = group.map(map.cell)
        let x = (cells.map(\.x).max() ?? 0) - (cells.map(\.x).min() ?? 0) + 1, z = (cells.map(\.z).max() ?? 0) - (cells.map(\.z).min() ?? 0) + 1
        return Double(x * x + z * z).squareRoot() * SpaceMap.cellSize
    }

    /// From a place at the edge towards the free floor around it.
    private static func inwards(from p: Vec3, _ map: SpaceMap) -> Vec3? {
        let c = SpaceMap.cell(at: p)
        var way = Vec3.zero
        for x in -5...5 {
            for z in -5...5 {
                if let i = map.index(Cell(c.x + x, c.z + z)), map.isFree(i) { way = way + Vec3(Double(x), 0, Double(z)) }
            }
        }
        return way.length > 3 ? way.normalized : nil
    }

    // MARK: Cover

    private static func findCover(_ map: SpaceMap, _ clearance: [Int32]) -> [CoverSpot] {
        var spots: [CoverSpot] = [], taken: Set<Cell> = []
        for i in map.heights.indices where map.isFree(i) && clearance[i] >= tight && clearance[i] <= tight + 14 {
            let c = map.cell(i)
            // One per half metre is plenty.
            let coarse = Cell(Int((Double(c.x) / 5).rounded(.down)), Int((Double(c.z) / 5).rounded(.down)))
            guard !taken.contains(coarse) else { continue }
            for n in Cell.around.prefix(4) {
                var height = 0.0
                for reach in 2...4 { if let j = map.index(Cell(c.x + n.x * reach, c.z + n.z * reach)) { height = max(height, map.height(j)) } }
                if height >= 0.6 {
                    taken.insert(coarse)
                    spots.append(CoverSpot(position: map.center(of: c), towards: Vec3(Double(n.x), 0, Double(n.z)), height: height))
                    break
                }
            }
        }
        return spots
    }
}

/// Walking distances to a goal from everywhere, shared by everyone who heads there.
public struct FlowField: Sendable {
    let map: SpaceMap
    let distance: [Int32]

    /// Metres to walk, or nil when there is no way.
    public func distance(from p: Vec3) -> Double? {
        guard let i = map.index(SpaceMap.cell(at: p)), distance[i] != .max else { return nil }
        return Double(distance[i]) * SpaceMap.cellSize / 10
    }

    func next(from i: Int) -> Int? {
        let c = map.cell(i)
        var best = distance[i], found: Int?
        for (k, n) in Cell.around.enumerated() {
            guard let j = map.index(c + n), distance[j] < best else { continue }
            if k >= 4, map.index(Cell(c.x + n.x, c.z)).map({ distance[$0] == .max }) ?? true || map.index(Cell(c.x, c.z + n.z)).map({ distance[$0] == .max }) ?? true { continue }
            best = distance[j]
            found = j
        }
        return found
    }

    /// Unit vector to walk along, or nil at the goal or without a way.
    public func direction(at p: Vec3) -> Vec3? {
        guard var i = map.index(SpaceMap.cell(at: p)) else { return nil }
        if distance[i] == .max {
            // Pushed off the walkable floor: back to it.
            let c = map.cell(i)
            for r in 1...4 {
                for x in -r...r {
                    for z in -r...r where max(abs(x), abs(z)) == r {
                        if let j = map.index(Cell(c.x + x, c.z + z)), distance[j] != .max { return (map.center(of: map.cell(j)) - p).flat.normalized }
                    }
                }
            }
            return nil
        }
        // A few squares ahead makes a smooth line out of the eight directions.
        for _ in 0..<4 {
            guard let j = next(from: i) else { break }
            i = j
        }
        let way = (map.center(of: map.cell(i)) - p).flat
        return way.length > 0.02 ? way.normalized : nil
    }
}
