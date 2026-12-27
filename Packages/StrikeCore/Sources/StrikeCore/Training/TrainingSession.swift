import Foundation

/// SplitMix64. Seedable so drills are reproducible in tests.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

public struct TrainingTarget: Equatable, Identifiable, Sendable {
    public var id: Int
    public var anchor: Vec3
    public var radius: Double
    public var driftAxis: Vec3
    public var driftAmplitude: Double
    public var driftSpeed: Double
    public var spawnedAt: TimeInterval
    public var health: Int

    public func position(at time: TimeInterval) -> Vec3 {
        anchor + driftAxis * (sin((time - spawnedAt) * driftSpeed) * driftAmplitude)
    }
}

public struct TrainingStats: Equatable, Sendable {
    public var shots = 0
    public var hits = 0
    public var destroyed = 0
    public var score = 0
    public var bestStreak = 0
    public var reactionTimes: [TimeInterval] = []
    public var reloadTimes: [TimeInterval] = []
    var streak = 0

    public init() {}

    public var accuracy: Double { shots > 0 ? Double(hits) / Double(shots) : 0 }
    public var averageReaction: TimeInterval? { Self.mean(reactionTimes) }
    public var bestReaction: TimeInterval? { reactionTimes.min() }
    /// From running dry (or starting a reload) to being ready again.
    public var averageReload: TimeInterval? { Self.mean(reloadTimes) }

    private static func mean(_ values: [TimeInterval]) -> TimeInterval? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

public enum TrainingShot: Equatable, Sendable {
    case miss
    case hit(targetID: Int, point: Vec3, remaining: Int)
    case destroyed(targetID: Int, point: Vec3)
}

/// Local-only drill: floating steel targets around the player for a fixed time.
public struct TrainingSession: Sendable {
    public let duration: TimeInterval
    public let concurrentTargets: Int
    public private(set) var targets: [TrainingTarget] = []
    public private(set) var stats = TrainingStats()
    public private(set) var startedAt: TimeInterval?
    public private(set) var pausedAt: TimeInterval?
    private var generator: SeededGenerator
    private var nextID = 1
    private var dryAt: TimeInterval?

    public init(duration: TimeInterval = 60, concurrentTargets: Int = 4, seed: UInt64) {
        self.duration = duration
        self.concurrentTargets = concurrentTargets
        generator = SeededGenerator(seed: seed)
    }

    public var isRunning: Bool { startedAt != nil && pausedAt == nil }

    public func remaining(now: TimeInterval) -> TimeInterval {
        guard let startedAt else { return duration }
        return max(0, duration - ((pausedAt ?? now) - startedAt))
    }

    public func isFinished(now: TimeInterval) -> Bool { startedAt != nil && remaining(now: now) <= 0 }

    public mutating func start(now: TimeInterval) { startedAt = now }

    public mutating func pause(now: TimeInterval) {
        if startedAt != nil, pausedAt == nil { pausedAt = now }
    }

    public mutating func resume(now: TimeInterval) {
        guard let paused = pausedAt, let started = startedAt else { return }
        let gap = now - paused
        startedAt = started + gap
        for i in targets.indices { targets[i].spawnedAt += gap }
        dryAt = dryAt.map { $0 + gap }
        pausedAt = nil
    }

    /// Tops up targets around the player's current position and facing (yaw in radians, 0 = -Z).
    public mutating func update(playerPosition: Vec3, playerYaw: Double, now: TimeInterval) -> [TrainingTarget] {
        guard isRunning, !isFinished(now: now) else { return [] }
        var spawned: [TrainingTarget] = []
        while targets.count < concurrentTargets {
            let target = makeTarget(near: playerPosition, yaw: playerYaw, now: now)
            targets.append(target)
            spawned.append(target)
        }
        return spawned
    }

    public mutating func fire(ray: Ray, weapon: WeaponDefinition, now: TimeInterval) -> TrainingShot {
        guard isRunning, !isFinished(now: now) else { return .miss }
        stats.shots += 1
        var best: (index: Int, distance: Double)?
        for (i, target) in targets.enumerated() {
            guard let d = ray.distance(toSphereAt: target.position(at: now), radius: target.radius) else { continue }
            if d < best?.distance ?? .infinity { best = (i, d) }
        }
        guard let best else {
            stats.streak = 0
            return .miss
        }
        let point = ray.origin + ray.direction * best.distance
        var target = targets[best.index]
        stats.hits += 1
        stats.streak += 1
        stats.bestStreak = max(stats.bestStreak, stats.streak)
        target.health -= weapon.damage(zone: .torso, distance: best.distance)
        guard target.health <= 0 else {
            targets[best.index] = target
            return .hit(targetID: target.id, point: point, remaining: target.health)
        }
        targets.remove(at: best.index)
        let reaction = now - target.spawnedAt
        stats.destroyed += 1
        stats.reactionTimes.append(reaction)
        stats.score += 100 + max(0, Int((3 - reaction) * 25)) + min(50, stats.streak * 2)
        return .destroyed(targetID: target.id, point: point)
    }

    public mutating func noteEmptyOrReloading(now: TimeInterval) { if dryAt == nil { dryAt = now } }

    public mutating func noteReady(now: TimeInterval) {
        if let dryAt { stats.reloadTimes.append(now - dryAt) }
        dryAt = nil
    }

    public mutating func noteReloadCancelled() { dryAt = nil }

    private mutating func makeTarget(near origin: Vec3, yaw: Double, now: TimeInterval) -> TrainingTarget {
        var candidate = Vec3.zero
        // Retry a few times to avoid stacking targets; an overlap is harmless.
        for _ in 0..<8 {
            let angle = yaw + Double.random(in: -0.75...0.75, using: &generator)
            let distance = Double.random(in: 2...5, using: &generator)
            let height = Double.random(in: -0.35...0.65, using: &generator)
            candidate = origin + Vec3(-sin(angle) * distance, height, -cos(angle) * distance)
            if targets.allSatisfy({ ($0.anchor - candidate).length > 0.7 }) { break }
        }
        let vertical = Bool.random(using: &generator)
        defer { nextID += 1 }
        return TrainingTarget(id: nextID, anchor: candidate, radius: Double.random(in: 0.13...0.2, using: &generator),
                              driftAxis: vertical ? Vec3(0, 1, 0) : Vec3(cos(yaw), 0, -sin(yaw)),
                              driftAmplitude: Double.random(in: 0...0.35, using: &generator),
                              driftSpeed: Double.random(in: 0.8...1.8, using: &generator),
                              spawnedAt: now, health: 48)
    }
}
