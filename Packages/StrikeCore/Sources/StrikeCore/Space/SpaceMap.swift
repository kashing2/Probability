import Foundation

/// What a real surface belongs to, as far as the phone can tell.
public enum SurfaceKind: UInt8, Codable, CaseIterable, Sendable {
    case other, floor, wall, ceiling, table, seat, door, window
}

/// A square of the floor plan.
public struct Cell: Hashable, Codable, Sendable {
    public var x: Int
    public var z: Int

    public init(_ x: Int, _ z: Int) {
        self.x = x
        self.z = z
    }

    public static func + (a: Cell, b: Cell) -> Cell { Cell(a.x + b.x, a.z + b.z) }

    /// The eight squares around one, straight ones first.
    static let around = [Cell(1, 0), Cell(-1, 0), Cell(0, 1), Cell(0, -1), Cell(1, 1), Cell(1, -1), Cell(-1, 1), Cell(-1, -1)]
}

/// The real room as a floor plan: where the floor is free and how high the things standing on it are.
///
/// World coordinates are those of the phone that scanned it. Everything in a game that depends on the room
/// (paths, cover, sight, the minimap) reads this one map.
public struct SpaceMap: Equatable, Sendable {
    public enum Ground: Equatable, Sendable {
        case unknown
        case free
        /// Something stands here, up to this many metres above the floor.
        case blocked(height: Double)
    }

    /// Metres per square.
    public static let cellSize = 0.1
    /// Anything lower can be stepped over.
    static let stepHeight = 0.2
    /// Blocks the view of someone standing.
    public static let wallHeight = 1.45
    static let maximumSide = 640

    static let unknown: UInt8 = 255
    /// Height in 2 cm steps; 0 is free floor, 255 unknown.
    private static let step = 0.02

    /// The square in the first corner.
    public private(set) var origin = Cell(0, 0)
    public private(set) var width = 0
    public private(set) var depth = 0
    /// Height of the floor in the world.
    public var floor: Double
    private(set) var heights: [UInt8] = []
    private(set) var kinds: [UInt8] = []

    public init(floor: Double = 0) { self.floor = floor }

    /// A plan with nothing in it that covers these squares.
    init(floor: Double, from low: Cell, to high: Cell) {
        self.floor = floor
        origin = low
        width = min(Self.maximumSide, max(0, high.x - low.x + 1))
        depth = min(Self.maximumSide, max(0, high.z - low.z + 1))
        heights = Array(repeating: Self.unknown, count: width * depth)
        kinds = Array(repeating: 0, count: width * depth)
    }

    public var isEmpty: Bool { heights.isEmpty }
    var count: Int { heights.count }

    // MARK: Squares

    public static func cell(at p: Vec3) -> Cell {
        // Positions can be anything while tracking is lost.
        func index(_ v: Double) -> Int { v.isFinite ? Int((min(1e6, max(-1e6, v)) / cellSize).rounded(.down)) : 0 }
        return Cell(index(p.x), index(p.z))
    }

    /// Middle of a square, on the floor.
    public func center(of c: Cell) -> Vec3 { Vec3((Double(c.x) + 0.5) * Self.cellSize, floor, (Double(c.z) + 0.5) * Self.cellSize) }

    func index(_ c: Cell) -> Int? {
        let x = c.x - origin.x, z = c.z - origin.z
        guard x >= 0, z >= 0, x < width, z < depth else { return nil }
        return z * width + x
    }

    func cell(_ index: Int) -> Cell { Cell(origin.x + index % width, origin.z + index / width) }

    public func ground(_ c: Cell) -> Ground {
        guard let i = index(c), heights[i] != Self.unknown else { return .unknown }
        return heights[i] == 0 ? .free : .blocked(height: Double(heights[i]) * Self.step)
    }

    public func kind(_ c: Cell) -> SurfaceKind { index(c).flatMap { SurfaceKind(rawValue: kinds[$0]) } ?? .other }

    func isFree(_ i: Int) -> Bool { heights[i] == 0 }
    /// Height of what stands there, 0 on free or unknown ground.
    func height(_ i: Int) -> Double { heights[i] == Self.unknown ? 0 : Double(heights[i]) * Self.step }

    mutating func set(_ c: Cell, _ ground: Ground, _ kind: SurfaceKind = .other) {
        guard let i = index(c) else { return }
        switch ground {
        case .unknown: heights[i] = Self.unknown
        case .free: heights[i] = 0
        case .blocked(let height): heights[i] = UInt8(min(254, max(1, (height / Self.step).rounded())))
        }
        kinds[i] = kind.rawValue
    }

    /// Square metres of floor that can be walked on.
    public var freeArea: Double { Double(heights.reduce(0) { $0 + ($1 == 0 ? 1 : 0) }) * Self.cellSize * Self.cellSize }

    /// Every known square, for drawing.
    public func forEachKnown(_ body: (Cell, Ground, SurfaceKind) -> Void) {
        for i in heights.indices where heights[i] != Self.unknown {
            body(cell(i), heights[i] == 0 ? .free : .blocked(height: height(i)), SurfaceKind(rawValue: kinds[i]) ?? .other)
        }
    }

    // MARK: Lines through the room

    /// Metres along a ray until a real surface stops it, or nil when nothing does within `limit`.
    public func distance(along ray: Ray, limit: Double) -> Double? {
        guard ray.origin.isFinite, ray.direction.isFinite, limit > 0 else { return nil }
        var best: Double?
        if ray.direction.y < -1e-6 {
            let d = (floor - ray.origin.y) / ray.direction.y
            if d >= 0, d <= limit { best = d }
        }
        guard !isEmpty else { return best }
        let flat = (ray.direction.x * ray.direction.x + ray.direction.z * ray.direction.z).squareRoot()
        guard flat > 1e-6 else { return best }
        // Walks from square to square.
        let size = Self.cellSize, end = min(limit, best ?? limit)
        var c = Self.cell(at: ray.origin)
        let stepX = ray.direction.x > 0 ? 1 : -1, stepZ = ray.direction.z > 0 ? 1 : -1
        func first(_ o: Double, _ d: Double, _ i: Int) -> Double { abs(d) < 1e-9 ? .infinity : ((Double(d > 0 ? i + 1 : i) * size) - o) / d }
        var nextX = first(ray.origin.x, ray.direction.x, c.x), nextZ = first(ray.origin.z, ray.direction.z, c.z)
        let acrossX = abs(ray.direction.x) < 1e-9 ? .infinity : size / abs(ray.direction.x)
        let acrossZ = abs(ray.direction.z) < 1e-9 ? .infinity : size / abs(ray.direction.z)
        var entered = 0.0
        let start = c
        while entered <= end {
            let left = min(nextX, nextZ)
            // The square the ray starts in never blocks: a phone is often held over a table.
            if c != start, let i = index(c), heights[i] != 0, heights[i] != Self.unknown {
                let top = floor + height(i), y0 = ray.origin.y + ray.direction.y * entered, y1 = ray.origin.y + ray.direction.y * min(left, end)
                if min(y0, y1) < top {
                    if y0 < top { return entered }
                    return min(end, (top - ray.origin.y) / ray.direction.y)
                }
            }
            entered = left
            if nextX < nextZ {
                nextX += acrossX
                c.x += stepX
            } else {
                nextZ += acrossZ
                c.z += stepZ
            }
        }
        return best
    }

    /// Whether nothing real stands between two points.
    public func isClear(from a: Vec3, to b: Vec3) -> Bool {
        let way = b - a, length = way.length
        guard length > 0.05 else { return true }
        // The last few centimetres belong to whatever is being looked at.
        guard let d = distance(along: Ray(origin: a, direction: way), limit: length) else { return true }
        return d > length - 0.12
    }
}

// MARK: - Saving and sending

extension SpaceMap: Codable {
    private enum CodingKeys: String, CodingKey { case x, z, w, d, f, h, k }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(origin.x, forKey: .x)
        try c.encode(origin.z, forKey: .z)
        try c.encode(width, forKey: .w)
        try c.encode(depth, forKey: .d)
        try c.encode((floor * 1000).rounded() / 1000, forKey: .f)
        try c.encode(Self.packed(heights), forKey: .h)
        try c.encode(Self.packed(kinds), forKey: .k)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        origin = Cell(try c.decode(Int.self, forKey: .x), try c.decode(Int.self, forKey: .z))
        width = try c.decode(Int.self, forKey: .w)
        depth = try c.decode(Int.self, forKey: .d)
        floor = try c.decode(Double.self, forKey: .f)
        let bad = DecodingError.dataCorruptedError(forKey: .h, in: c, debugDescription: "Not a floor plan")
        guard (0...Self.maximumSide).contains(width), (0...Self.maximumSide).contains(depth), floor.isFinite, abs(origin.x) < 1_000_000, abs(origin.z) < 1_000_000,
              let h = Self.unpacked(try c.decode(Data.self, forKey: .h), count: width * depth),
              let k = Self.unpacked(try c.decode(Data.self, forKey: .k), count: width * depth) else { throw bad }
        heights = h
        kinds = k
    }

    /// Runs of equal values: rooms are mostly large even areas.
    static func packed(_ values: [UInt8]) -> Data {
        var data = Data(), i = 0
        while i < values.count {
            var n = 1
            while n < 255, i + n < values.count, values[i + n] == values[i] { n += 1 }
            data.append(UInt8(n))
            data.append(values[i])
            i += n
        }
        return data
    }

    static func unpacked(_ data: Data, count: Int) -> [UInt8]? {
        guard data.count.isMultiple(of: 2) else { return nil }
        var values: [UInt8] = []
        values.reserveCapacity(count)
        let bytes = [UInt8](data)
        for i in stride(from: 0, to: bytes.count, by: 2) {
            guard values.count + Int(bytes[i]) <= count else { return nil }
            values.append(contentsOf: repeatElement(bytes[i + 1], count: Int(bytes[i])))
        }
        return values.count == count ? values : nil
    }
}

extension SpaceMap {
    /// An empty round floor, for playing without a scan.
    public static func openField(around p: Vec3, floor: Double, radius: Double = 4.5) -> SpaceMap {
        let middle = cell(at: p), r = Int((radius / cellSize).rounded())
        var map = SpaceMap(floor: floor, from: Cell(middle.x - r, middle.z - r), to: Cell(middle.x + r, middle.z + r))
        for x in -r...r {
            for z in -r...r where x * x + z * z <= r * r { map.set(Cell(middle.x + x, middle.z + z), .free, .floor) }
        }
        return map
    }
}

extension SpaceMap {
    /// Something solid, as an upright box on the floor.
    public struct Block: Equatable, Sendable {
        /// In the middle of its bottom.
        public var position: Vec3
        public var size: Vec3
        public var kind: SurfaceKind
    }

    /// Everything that stands in the room as few boxes, to hide virtual things behind.
    public func blocks(atLeast height: Double = 0.3) -> [Block] {
        // Same band of height and same kind may be joined.
        func band(_ i: Int) -> Int? {
            guard heights[i] != Self.unknown, heights[i] > 0 else { return nil }
            let h = self.height(i)
            return h < height ? nil : Int((h / 0.2).rounded(.down)) * 16 + Int(kinds[i])
        }
        var used = [Bool](repeating: false, count: heights.count), list: [Block] = []
        for i in heights.indices where !used[i] {
            guard let own = band(i) else { continue }
            let x = i % width, z = i / width
            var w = 1, d = 1
            while x + w < width, !used[i + w], band(i + w) == own { w += 1 }
            grow: while z + d < depth {
                for k in 0..<w where used[i + d * width + k] || band(i + d * width + k) != own { break grow }
                d += 1
            }
            var top = Double.infinity
            for row in 0..<d {
                for k in 0..<w {
                    used[i + row * width + k] = true
                    top = min(top, self.height(i + row * width + k))
                }
            }
            let corner = cell(i), size = Self.cellSize
            list.append(Block(position: Vec3((Double(corner.x) + Double(w) / 2) * size, floor, (Double(corner.z) + Double(d) / 2) * size),
                              size: Vec3(Double(w) * size, top, Double(d) * size), kind: SurfaceKind(rawValue: kinds[i]) ?? .other))
        }
        return list
    }

    /// A made-up flat for the Simulator, which has no camera: two rooms, furniture, a door and a window.
    public static let practice: SpaceMap = {
        let rows = ["###############WWW#######",
                    "#...........#...........#",
                    "#...........#...........#",
                    "#...........#......tt...#",
                    "#..tt.......#......tt...#",
                    "#..tt...................#",
                    "#.......................#",
                    "#...........#...........#",
                    "#...........#...........D",
                    "#........s..#...........D",
                    "#........s..#..ss.......#",
                    "#...........#..ss.......#",
                    "#...........#...........#",
                    "######DD#################"]
        let square = 4, left = -24, ahead = -34
        var map = SpaceMap(floor: 0, from: Cell(left, ahead), to: Cell(left + 25 * square - 1, ahead + rows.count * square - 1))
        for (z, row) in rows.enumerated() {
            for (x, letter) in row.enumerated() {
                for i in 0..<(square * square) {
                    let c = Cell(left + x * square + i % square, ahead + z * square + i / square)
                    switch letter {
                    case "#": map.set(c, .blocked(height: 2.4), .wall)
                    case "D": map.set(c, .blocked(height: 2.1), .door)
                    case "W": map.set(c, .blocked(height: 2.2), .window)
                    case "t": map.set(c, .blocked(height: 0.76), .table)
                    case "s": map.set(c, .blocked(height: 0.88), .seat)
                    default: map.set(c, .free, .floor)
                    }
                }
            }
        }
        return map
    }()
}
