import Foundation

/// What a player does in an operation, in the host's coordinates.
public enum OperatorInput: Codable, Equatable, Sendable {
    /// Many times a second.
    case pose(Vec3, yaw: Double, pitch: Double, isLost: Bool, isHolding: Bool)
    case fire(origin: Vec3, direction: Vec3, WeaponID, spread: Double, isSteady: Bool)
    case useSkill
    case throwGadget(origin: Vec3, velocity: Vec3)
    case choose(Boon)
    case mark(Vec3)
}

/// From the host to everyone: the whole picture, and what happened since the last one.
public struct OperationUpdate: Codable, Equatable, Sendable {
    public struct Score: Codable, Equatable, Sendable {
        public var player: PlayerID
        public var result: OperationResult
    }

    public var state: OperationState
    public var events: [OperationEvent]
    /// Only once it is over.
    public var results: [Score]?

    public init(state: OperationState, events: [OperationEvent], results: [Score]? = nil) {
        self.state = state
        self.events = events
        self.results = results
    }
}

/// The floor plan, cut into pieces that fit into a frame.
public struct LayoutPiece: Codable, Equatable, Sendable {
    static let size = 36 * 1024

    public var revision: Int
    public var index: Int
    public var count: Int
    public var data: Data

    private struct Plan: Codable {
        var map: SpaceMap
        var marks: [SpaceFeature]
    }

    public static func split(_ map: SpaceMap, marks: [SpaceFeature], revision: Int) -> [LayoutPiece] {
        guard let data = try? JSONEncoder().encode(Plan(map: map, marks: marks)) else { return [] }
        let count = max(1, (data.count + size - 1) / size)
        return (0..<count).map { i in
            LayoutPiece(revision: revision, index: i, count: count, data: data.subdata(in: i * size..<min(data.count, (i + 1) * size)))
        }
    }

    /// Puts pieces together. A newer revision replaces an unfinished one.
    public struct Assembler: Sendable {
        private var revision = -1
        private var pieces: [Int: Data] = [:]

        public init() {}

        public mutating func add(_ piece: LayoutPiece) -> (map: SpaceMap, marks: [SpaceFeature])? {
            guard piece.revision >= revision, (1...64).contains(piece.count), (0..<piece.count).contains(piece.index) else { return nil }
            if piece.revision > revision { pieces = [:] }
            revision = piece.revision
            pieces[piece.index] = piece.data
            guard pieces.count == piece.count else { return nil }
            let data = (0..<piece.count).reduce(into: Data()) { $0.append(pieces[$1] ?? Data()) }
            pieces = [:]
            guard let plan = try? JSONDecoder().decode(Plan.self, from: data) else { return nil }
            return (plan.map, plan.marks)
        }
    }
}

extension OperationSession {
    /// Applies what a player did. The weapon comes from the loadout the host knows, not from the message.
    public mutating func receive(_ input: OperatorInput, from id: PlayerID, loadout: Loadout, catalog: WeaponCatalog = .standard) -> (end: ShotEnd, events: [OperationEvent]) {
        switch input {
        case .pose(let position, let yaw, let pitch, let isLost, let isHolding):
            move(id, to: position, yaw: yaw, pitch: pitch, isLost: isLost)
            hold(id, isHolding)
            return (.nothing, [])
        case .fire(let origin, let direction, let weapon, let spread, let isSteady):
            guard loadout.weapons.contains(weapon), direction.isFinite, direction.length > 0.5, spread.isFinite, let me = state.operative(id), (origin - me.position).length < 2 else { return (.nothing, []) }
            let fitting = loadout[fitting: weapon]
            return fire(by: id, ray: Ray(origin: origin, direction: direction.normalized), weapon: catalog[weapon].fitted(with: fitting),
                        spread: min(1, max(0, spread)), isSteady: isSteady, isSilenced: fitting[.muzzle]?.effect.isSilent == true)
        case .useSkill: return (.nothing, useSkill(id))
        case .throwGadget(let origin, let velocity): return (.nothing, throwGadget(loadout.gadget, by: id, origin: origin, velocity: velocity))
        case .choose(let boon):
            _ = choose(boon, by: id)
            return (.nothing, [])
        case .mark(let position): return (.nothing, mark(by: id, at: position))
        }
    }

    public var update: OperationUpdate {
        OperationUpdate(state: state, events: [], results: state.isOver ? state.operatives.map { .init(player: $0.id, result: result(for: $0.id)) } : nil)
    }
}

/// The host's state on another phone: moves on smoothly between two messages.
public struct OperationMirror: Sendable {
    /// Positions are in the host's coordinates.
    public private(set) var state: OperationState
    private var latest: OperationState
    private var isEmpty = true

    public init(config: OperationConfig) {
        state = OperationState(config: config)
        latest = state
    }

    public mutating func receive(_ new: OperationState) {
        let old = state
        latest = new
        state = new
        defer { isEmpty = false }
        guard !isEmpty, new.time >= old.time - 1 else { return }
        // Keeps what is on screen where it is; `advance` closes the gap.
        for i in state.foes.indices {
            guard let before = old.foes.first(where: { $0.id == state.foes[i].id }), before.activity != .vanished, (before.position - state.foes[i].position).length < 1.2 else { continue }
            state.foes[i].position = before.position
            state.foes[i].yaw = before.yaw
            state.foes[i].stride = max(before.stride, new.foes[i].stride)
        }
        for i in state.shots.indices {
            if let before = old.shots.first(where: { $0.id == state.shots[i].id }), (before.position - state.shots[i].position).length < 1 { state.shots[i].position = before.position }
        }
        for i in state.operatives.indices {
            if let before = old.operatives.first(where: { $0.id == state.operatives[i].id }), (before.position - state.operatives[i].position).length < 1.5 { state.operatives[i].position = before.position }
        }
        // The clock never jumps back by the little that messages differ in delay.
        if abs(old.time - new.time) < 0.3 { state.time = max(old.time, new.time) }
    }

    /// - Parameter isRunning: false while the match is paused.
    public mutating func advance(_ dt: Double, isRunning: Bool = true) {
        guard isRunning, !state.isOver, dt > 0, state.phase != .ready else { return }
        // At most half a second ahead of what the host has said.
        guard state.time < latest.time + 0.5 else { return }
        state.time += dt
        let pull = 1 - exp(-12 * dt)
        for i in state.foes.indices where i < latest.foes.count {
            let pace = state.foes[i].isPresent ? state.foes[i].pace : 0
            latest.foes[i].position += latest.foes[i].facing * (pace * dt)
            state.foes[i].stride += pace * dt
            state.foes[i].position += (latest.foes[i].position - state.foes[i].position) * pull
            state.foes[i].yaw += remainder(latest.foes[i].yaw - state.foes[i].yaw, 2 * .pi) * pull
        }
        for i in state.shots.indices where i < latest.shots.count {
            latest.shots[i].velocity.y -= latest.shots[i].gravity * dt
            latest.shots[i].position += latest.shots[i].velocity * dt
            state.shots[i].velocity = latest.shots[i].velocity
            state.shots[i].position += latest.shots[i].velocity * dt + (latest.shots[i].position - state.shots[i].position) * pull
        }
        for i in state.operatives.indices where i < latest.operatives.count {
            state.operatives[i].position += (latest.operatives[i].position - state.operatives[i].position) * pull
        }
    }
}
