import ARKit
import StrikeCore

/// What the phone has understood of the room so far.
struct SpaceScan: Sendable {
    var layout: SpaceLayout
    /// Doors and windows pointed out by the player.
    var marks: [SpaceFeature]
    var revision: Int

    var area: Double { layout.map.freeArea }
}

/// Turns what ARKit finds into a floor plan: the LiDAR mesh where there is one, flat surfaces everywhere else.
///
/// Works on a queue of its own. A mesh grows to hundreds of thousands of triangles, which must not hold up
/// the camera or the picture. Only the floor plan is kept, never camera images.
final class SpaceScanner: @unchecked Sendable {
    private let queue = DispatchQueue(label: "strikear.scan", qos: .utility)
    private let lock = NSLock()
    /// Newest version of every piece that has not been looked at yet. Guarded by `lock`.
    private var waiting: [UUID: ARAnchor?] = [:]
    private var isScheduled = false
    /// The rest is touched on `queue` only.
    private var survey = SpaceSurvey()
    private var builtRevision = -1
    private var lastBuild: TimeInterval = 0
    private let onScan: @Sendable (SpaceScan) -> Void
    /// Pieces handled at once, so new positions get in between.
    private static let batch = 10
    private static let pause: TimeInterval = 0.35
    private static let buildInterval: TimeInterval = 1.4

    init(onScan: @escaping @Sendable (SpaceScan) -> Void) { self.onScan = onScan }

    // MARK: Input

    func receive(_ anchors: [ARAnchor]) {
        let useful = anchors.filter { $0 is ARMeshAnchor || $0 is ARPlaneAnchor }
        guard !useful.isEmpty else { return }
        lock.lock()
        for anchor in useful { waiting[anchor.identifier] = .some(anchor) }
        lock.unlock()
        schedule()
    }

    func remove(_ anchors: [ARAnchor]) {
        lock.lock()
        for anchor in anchors where anchor is ARMeshAnchor || anchor is ARPlaneAnchor { waiting[anchor.identifier] = .some(nil) }
        lock.unlock()
        schedule()
    }

    /// Where the player is, now and then: nobody can stand inside furniture.
    func note(position: Vec3, floor: Double?) {
        change { survey in
            if let floor { survey.setFloor(floor) }
            survey.walk(at: position)
        }
    }

    func setFloor(_ height: Double) { change { $0.setFloor(height, isFixed: true) } }

    func mark(_ kind: SpaceFeature.Kind, at point: Vec3, facing: Vec3) { change { $0.mark(kind, at: point, facing: facing) } }

    func restore(_ map: SpaceMap, marks: [SpaceFeature]) {
        change {
            $0 = SpaceSurvey()
            $0.restore(map, marks: marks)
        }
    }

    func reset() {
        lock.lock()
        waiting = [:]
        lock.unlock()
        change { $0 = SpaceSurvey() }
        queue.async { self.builtRevision = -1 }
    }

    private func change(_ body: @escaping @Sendable (inout SpaceSurvey) -> Void) {
        queue.async {
            body(&self.survey)
            if self.survey.revision != self.builtRevision { self.schedule() }
        }
    }

    // MARK: Work

    private func schedule() {
        lock.lock()
        let isNew = !isScheduled
        isScheduled = true
        lock.unlock()
        if isNew { queue.asyncAfter(deadline: .now() + Self.pause) { self.work() } }
    }

    private func work() {
        lock.lock()
        let pieces = waiting.prefix(Self.batch).map { ($0.key, $0.value) }
        for (id, _) in pieces { waiting[id] = nil }
        lock.unlock()
        for (id, anchor) in pieces {
            switch anchor {
            case let mesh as ARMeshAnchor: survey.set(Self.patch(mesh), for: id)
            case let plane as ARPlaneAnchor: survey.set(Self.patch(plane, floor: survey.floor), for: id)
            default: survey.remove(id)
            }
        }
        let now = GameClock.now
        if survey.revision != builtRevision, survey.floor != nil, now - lastBuild > Self.buildInterval {
            builtRevision = survey.revision
            lastBuild = now
            onScan(SpaceScan(layout: SpaceLayout(map: survey.map(), marks: survey.markedEntries), marks: survey.markedEntries, revision: survey.revision))
        }
        lock.lock()
        isScheduled = false
        let isBusy = !waiting.isEmpty
        lock.unlock()
        if isBusy || survey.revision != builtRevision && survey.floor != nil { schedule() }
    }

    // MARK: ARKit

    private static func patch(_ anchor: ARMeshAnchor) -> SpaceSurvey.Patch {
        var patch = SpaceSurvey.Patch()
        let geometry = anchor.geometry, transform = anchor.transform
        let vertices = geometry.vertices, faces = geometry.faces
        guard faces.indexCountPerPrimitive == 3, faces.bytesPerIndex == 4, vertices.stride >= 12 else { return patch }
        let points = vertices.buffer.contents().advanced(by: vertices.offset)
        let indices = faces.buffer.contents()
        let world: [Vec3] = (0..<vertices.count).map { i in
            let p = points.advanced(by: i * vertices.stride)
            let local = SIMD4<Float>(p.load(as: Float.self), p.load(fromByteOffset: 4, as: Float.self), p.load(fromByteOffset: 8, as: Float.self), 1)
            let at = transform * local
            return Vec3(Double(at.x), Double(at.y), Double(at.z))
        }
        let kinds = geometry.classification
        for face in 0..<faces.count {
            var corner = [0, 0, 0]
            for k in 0..<3 { corner[k] = Int(indices.load(fromByteOffset: (face * 3 + k) * 4, as: UInt32.self)) }
            guard corner.allSatisfy({ $0 < world.count }) else { continue }
            let kind: SurfaceKind = kinds.map { surface(ARMeshClassification(rawValue: Int($0.buffer.contents().load(fromByteOffset: $0.offset + face * $0.stride, as: UInt8.self)))) } ?? .other
            patch.add(world[corner[0]], world[corner[1]], world[corner[2]], kind: kind)
        }
        return patch
    }

    private static func surface(_ kind: ARMeshClassification?) -> SurfaceKind {
        switch kind {
        case .wall: .wall
        case .floor: .floor
        case .ceiling: .ceiling
        case .table: .table
        case .seat: .seat
        case .window: .window
        case .door: .door
        default: .other
        }
    }

    private static func patch(_ anchor: ARPlaneAnchor, floor: Double?) -> SpaceSurvey.Patch {
        var patch = SpaceSurvey.Patch()
        let outline: [Vec3] = anchor.geometry.boundaryVertices.map { p in
            let at = anchor.transform * SIMD4<Float>(p.x, p.y, p.z, 1)
            return Vec3(Double(at.x), Double(at.y), Double(at.z))
        }
        let kind: SurfaceKind = switch anchor.classification {
        case .wall: .wall
        case .floor: .floor
        case .ceiling: .ceiling
        case .table: .table
        case .seat: .seat
        case .window: .window
        case .door: .door
        default: anchor.alignment == .vertical ? .wall : .other
        }
        if anchor.alignment == .vertical { patch.addVertical(outline, kind: kind, floor: floor) } else { patch.addHorizontal(outline, kind: kind) }
        return patch
    }
}
