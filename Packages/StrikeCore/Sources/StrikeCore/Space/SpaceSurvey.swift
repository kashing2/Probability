import Foundation

/// Collects what the phone sees of the room and turns it into a `SpaceMap`.
///
/// Every piece of the scan (a block of the LiDAR mesh, one detected plane) is kept on its own, because the
/// phone keeps correcting and removing pieces while it learns more.
public struct SpaceSurvey: Sendable {
    /// One piece of the scan, reduced to squares.
    public struct Patch: Equatable, Sendable {
        /// Per square: which heights hold a surface, in 10 cm layers from `lowest` upwards, and what it is.
        var layers: [Cell: UInt64] = [:]
        var kinds: [Cell: SurfaceKind] = [:]

        public init() {}
        public var isEmpty: Bool { layers.isEmpty }
    }

    /// The origin of a session is where the phone started, about chest height, so this reaches from two metres
    /// below any floor up to its ceiling.
    static let lowest = -3.6
    static let layerHeight = 0.1

    private var patches: [UUID: Patch] = [:]
    /// Squares the player has stood on. Nothing can be in the way there, whatever the scan says.
    private var walked: Set<Cell> = []
    private var marks: [SpaceFeature] = []
    /// Set by hand, or found by the phone.
    public private(set) var floor: Double?
    private var isFloorFixed = false
    public private(set) var revision = 0

    public init() {}

    public var isEmpty: Bool { patches.isEmpty && walked.isEmpty }
    public var markedEntries: [SpaceFeature] { marks }

    // MARK: Adding

    public mutating func set(_ patch: Patch, for id: UUID) {
        guard patches[id] != patch else { return }
        patches[id] = patch.isEmpty ? nil : patch
        revision += 1
    }

    public mutating func remove(_ id: UUID) {
        if patches.removeValue(forKey: id) != nil { revision += 1 }
    }

    public mutating func setFloor(_ height: Double, isFixed: Bool = false) {
        guard height.isFinite, isFixed || !isFloorFixed else { return }
        if isFixed { isFloorFixed = true }
        if let floor, abs(floor - height) < 0.015 { return }
        floor = height
        revision += 1
    }

    /// Call with every position of the phone.
    public mutating func walk(at p: Vec3) {
        guard p.isFinite, walked.insert(SpaceMap.cell(at: p)).inserted else { return }
        revision += 1
    }

    /// A door or window pointed out by the player.
    public mutating func mark(_ kind: SpaceFeature.Kind, at p: Vec3, facing: Vec3) {
        marks.removeAll { ($0.position - p).length < 0.6 }
        marks.append(SpaceFeature(kind: kind, position: p, facing: Vec3(facing.x, 0, facing.z).normalized, width: 0.9))
        revision += 1
    }

    /// Takes the scan of an earlier visit as a starting point.
    public mutating func restore(_ map: SpaceMap, marks: [SpaceFeature]) {
        var patch = Patch()
        map.forEachKnown { cell, ground, kind in
            let low = Self.layer(map.floor) ?? 0
            var bits = UInt64(1) << low
            if case .blocked(let height) = ground {
                let top = min(63, low + max(2, Int((height / Self.layerHeight).rounded(.down))))
                for i in (low + 2)...max(low + 2, top) where i < 64 { bits |= 1 << UInt64(i) }
            }
            patch.layers[cell] = bits
            patch.kinds[cell] = kind
        }
        set(patch, for: UUID())
        setFloor(map.floor, isFixed: true)
        self.marks = marks
    }

    static func layer(_ y: Double) -> Int? {
        guard y.isFinite else { return nil }
        let i = Int(((min(100, max(-100, y)) - lowest) / layerHeight).rounded(.down))
        return (0..<64).contains(i) ? i : nil
    }

    // MARK: Reading

    /// The floor plan from everything known so far.
    public func map() -> SpaceMap {
        guard let floor, let ground = Self.layer(floor) else { return SpaceMap() }
        var layers: [Cell: UInt64] = [:], kinds: [Cell: SurfaceKind] = [:]
        for patch in patches.values {
            for (cell, bits) in patch.layers { layers[cell, default: 0] |= bits }
            // Doors and windows are rarer than walls and usually seen by one piece only.
            for (cell, kind) in patch.kinds where kinds[cell].map({ Self.weight(kind) > Self.weight($0) }) ?? true { kinds[cell] = kind }
        }
        let reach = 2
        var low = Cell(.max, .max), high = Cell(.min, .min)
        for c in Array(layers.keys) + Array(walked) {
            low = Cell(min(low.x, c.x - reach), min(low.z, c.z - reach))
            high = Cell(max(high.x, c.x + reach), max(high.z, c.z + reach))
        }
        guard low.x <= high.x else { return SpaceMap(floor: floor) }
        var map = SpaceMap(floor: floor, from: low, to: high)

        let floorBits = Self.range(ground - 1, ground + 1)
        // Up to head height; what hangs higher is not in the way.
        let bodyBits = Self.range(ground + 2, ground + 19)
        for (cell, bits) in layers {
            let body = bits & bodyBits
            if body != 0 {
                let top = 63 - body.leadingZeroBitCount
                map.set(cell, .blocked(height: max(SpaceMap.stepHeight, Self.lowest + Double(top + 1) * Self.layerHeight - floor)), kinds[cell] ?? .other)
            } else if bits & floorBits != 0 {
                map.set(cell, .free, .floor)
            }
        }
        map.removeSpecks()
        map.closeGaps()
        for c in walked {
            for x in -reach...reach {
                for z in -reach...reach where x * x + z * z <= reach * reach + 1 { map.set(Cell(c.x + x, c.z + z), .free, .floor) }
            }
        }
        return map
    }

    private static func range(_ a: Int, _ b: Int) -> UInt64 {
        let a = max(0, a), b = min(63, b)
        guard a <= b else { return 0 }
        return (b - a == 63 ? .max : (UInt64(1) << UInt64(b - a + 1)) - 1) << UInt64(a)
    }

    private static func weight(_ kind: SurfaceKind) -> Int {
        switch kind {
        case .door, .window: 4
        case .wall: 3
        case .table, .seat: 2
        case .floor: 1
        case .other, .ceiling: 0
        }
    }
}

extension SpaceSurvey.Patch {
    /// Marks everything a triangle covers. Corners in world coordinates.
    public mutating func add(_ a: Vec3, _ b: Vec3, _ c: Vec3, kind: SurfaceKind) {
        guard kind != .ceiling, a.isFinite, b.isFinite, c.isFinite else { return }
        let ab = b - a, ac = c - a
        let longest = max(ab.length, ac.length, (c - b).length)
        guard longest < 6 else { return }
        // Samples closer together than a square, so none is skipped.
        let n = max(1, Int((longest / (SpaceMap.cellSize * 0.7)).rounded(.up)))
        for i in 0...n {
            for j in 0...(n - i) { add(a + ab * (Double(i) / Double(n)) + ac * (Double(j) / Double(n)), kind: kind) }
        }
    }

    public mutating func add(_ p: Vec3, kind: SurfaceKind) {
        guard let layer = SpaceSurvey.layer(p.y) else { return }
        let cell = SpaceMap.cell(at: p)
        layers[cell, default: 0] |= 1 << UInt64(layer)
        if kind != .other || kinds[cell] == nil { kinds[cell] = kind }
    }

    /// A flat piece of floor or table top, given by its outline.
    public mutating func addHorizontal(_ outline: [Vec3], kind: SurfaceKind) {
        guard outline.count >= 3 else { return }
        for i in 1..<(outline.count - 1) { add(outline[0], outline[i], outline[i + 1], kind: kind) }
    }

    /// A flat upright piece from its lowest to its highest corner. Phones without LiDAR rarely see a wall down to the floor.
    public mutating func addVertical(_ outline: [Vec3], kind: SurfaceKind, floor: Double?) {
        guard outline.count >= 3 else { return }
        let along = outline.max { ($0 - outline[0]).flat.length < ($1 - outline[0]).flat.length } ?? outline[0]
        let start = outline.max { ($0 - along).flat.length < ($1 - along).flat.length } ?? outline[0]
        let top = outline.map(\.y).max() ?? 0, bottom = kind == .window ? outline.map(\.y).min() ?? 0 : floor.map { $0 + 0.25 } ?? outline.map(\.y).min() ?? 0
        let way = (along - start).flat, n = max(1, Int((way.length / (SpaceMap.cellSize * 0.7)).rounded(.up)))
        guard n < 400 else { return }
        for i in 0...n {
            let p = start + way * (Double(i) / Double(n))
            var y = bottom
            while y <= max(top, bottom) {
                add(Vec3(p.x, y, p.z), kind: kind)
                y += 0.09
            }
        }
    }
}

extension Vec3 {
    /// Without the height.
    public var flat: Vec3 { Vec3(x, 0, z) }
}

extension SpaceMap {
    /// Single squares that nothing around them agrees with are noise.
    mutating func removeSpecks() {
        let old = self
        for i in old.heights.indices where !old.isFree(i) && old.heights[i] != Self.unknown {
            let c = old.cell(i)
            let friends = Cell.around.filter { n in old.index(c + n).map { !old.isFree($0) && old.heights[$0] != Self.unknown } ?? false }.count
            if friends == 0 { set(c, .free, .floor) }
        }
    }

    /// Unknown squares between known floor are floor the camera has just not looked at closely.
    mutating func closeGaps() {
        for _ in 0..<2 {
            let old = self
            for i in old.heights.indices where old.heights[i] == Self.unknown {
                let c = old.cell(i)
                var free = 0, blocked = 0
                for n in Cell.around {
                    switch old.ground(c + n) {
                    case .free: free += 1
                    case .blocked: blocked += 1
                    case .unknown: break
                    }
                }
                if free >= 5, blocked == 0 { set(c, .free, .floor) }
            }
        }
    }
}
