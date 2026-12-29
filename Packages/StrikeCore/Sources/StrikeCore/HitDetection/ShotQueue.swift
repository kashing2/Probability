#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// A trigger pull, frozen at the moment it happened.
public struct AimedShot: Equatable, Sendable {
    public var id: UInt32
    public var weapon: WeaponID
    public var firedAt: TimeInterval
    /// Capture time of the camera picture that was on screen, a little before `firedAt`.
    public var pictureTime: TimeInterval
    /// Tracking space.
    public var reticle: CGPoint
    public var reticleDepth: Double?
    public var tolerance: Double
    /// The aim was held long enough for the weapon's bonus.
    public var isSteady: Bool

    public init(id: UInt32, weapon: WeaponID, firedAt: TimeInterval, pictureTime: TimeInterval, reticle: CGPoint,
                reticleDepth: Double? = nil, tolerance: Double = HitResolver.standardTolerance, isSteady: Bool = false) {
        self.id = id
        self.weapon = weapon
        self.firedAt = firedAt
        self.pictureTime = pictureTime
        self.reticle = reticle
        self.reticleDepth = reticleDepth
        self.tolerance = tolerance
        self.isSteady = isSteady
    }
}

/// Decides shots against the picture the player saw when firing.
///
/// Body detection finishes about a tenth of a second after the picture was taken. Comparing the
/// reticle with the newest result would therefore compare it with where people used to be, which
/// misses as soon as the phone or the target moves. A shot that does not hit right away waits
/// briefly for the result of its own picture instead.
///
/// Weapon messages leave in the order they were added, because the host checks ammunition in time order.
public struct ShotQueue: Sendable {
    public enum Item: Equatable, Sendable {
        case shot(AimedShot)
        case reloadStarted(WeaponID, at: TimeInterval)
        case reloadCancelled(WeaponID, at: TimeInterval)
        case reloadPerfected(WeaponID, at: TimeInterval)
    }

    public enum Output: Equatable, Sendable {
        case shot(AimedShot, ShotResolution)
        case reloadStarted(WeaponID, at: TimeInterval)
        case reloadCancelled(WeaponID, at: TimeInterval)
        case reloadPerfected(WeaponID, at: TimeInterval)
    }

    /// Longest time a shot waits for its picture.
    public static let maximumWait: TimeInterval = 0.25
    static let memory: TimeInterval = 0.6
    /// Neighbouring results this close to the picture may also decide it, which absorbs joint jitter.
    static let neighbourhood: TimeInterval = 0.12

    public var resolver: HitResolver
    private var history: [TrackingSnapshot] = []
    private var items: [Item] = []

    public init(resolver: HitResolver = HitResolver()) { self.resolver = resolver }

    /// Call every frame; a repeated snapshot is ignored.
    public mutating func record(_ snapshot: TrackingSnapshot) {
        guard snapshot.timestamp.isFinite else {
            history.removeAll()
            return
        }
        guard snapshot.timestamp > history.last?.timestamp ?? -.infinity else { return }
        history.append(snapshot)
        history.removeAll { snapshot.timestamp - $0.timestamp > Self.memory }
    }

    public mutating func add(_ item: Item) { items.append(item) }

    /// Everything that is decided, oldest first.
    public mutating func drain(now: TimeInterval) -> [Output] {
        var output: [Output] = []
        while let item = items.first {
            switch item {
            case .reloadStarted(let weapon, let at): output.append(.reloadStarted(weapon, at: at))
            case .reloadCancelled(let weapon, let at): output.append(.reloadCancelled(weapon, at: at))
            case .reloadPerfected(let weapon, let at): output.append(.reloadPerfected(weapon, at: at))
            case .shot(let shot):
                guard let resolution = decide(shot, now: now) else { return output }
                output.append(.shot(shot, resolution))
            }
            items.removeFirst()
        }
        return output
    }

    /// What a shot would do with what is known now.
    public func preview(_ shot: AimedShot, now: TimeInterval) -> ShotResolution {
        guard let latest = history.last, now - latest.timestamp <= resolver.config.maximumSnapshotAge else { return .trackingUnavailable }
        return best([Self.moved(latest, to: shot.pictureTime, limit: resolver.config.maximumPrediction), latest], for: shot)
    }

    private func decide(_ shot: AimedShot, now: TimeInterval) -> ShotResolution? {
        let early = preview(shot, now: now)
        if case .hit = early { return early }
        let after = history.first { $0.timestamp >= shot.pictureTime }
        if after == nil, now - shot.firedAt < Self.maximumWait { return nil }
        let before = history.last { $0.timestamp < shot.pictureTime }
        switch (before, after) {
        case (let before?, let after?):
            let own = Self.between(before, after, at: shot.pictureTime)
            return best([own] + [after, before].filter { abs($0.timestamp - shot.pictureTime) <= Self.neighbourhood }, for: shot)
        case (nil, let after?): return best([after], for: shot)
        default: return early
        }
    }

    /// The first hit, or else what the first and most accurate snapshot says.
    private func best(_ snapshots: [TrackingSnapshot], for shot: AimedShot) -> ShotResolution {
        let results = snapshots.map { snapshot -> ShotResolution in
            var result = resolver.resolve(reticle: shot.reticle, snapshot: snapshot, reticleDepth: shot.reticleDepth,
                                          tolerance: shot.tolerance, now: snapshot.timestamp)
            if case .hit(var claim) = result {
                claim.snapshotAge = abs(shot.pictureTime - snapshot.timestamp)
                result = .hit(claim)
            }
            return result
        }
        return results.first { if case .hit = $0 { true } else { false } } ?? results.first ?? .trackingUnavailable
    }

    /// People as they were at `time`, between two results.
    static func between(_ before: TrackingSnapshot, _ after: TrackingSnapshot, at time: TimeInterval) -> TrackingSnapshot {
        var result = after
        result.timestamp = time
        result.people = after.people.map { person in
            var person = person
            guard let old = before.people.first(where: { $0.id == person.id }), person.lastSeen > old.lastSeen, old.lastSeen < time else {
                // Not found again since, or first seen just now.
                if person.lastSeen < time { person = shifted(person, by: min(time - person.lastSeen, 0.15)) } else { person.lastSeen = time }
                return person
            }
            let t = min(1, (time - old.lastSeen) / (person.lastSeen - old.lastSeen))
            var pose = person.pose
            for (joint, sample) in pose.joints {
                guard let from = old.pose.joints[joint] else { continue }
                pose.joints[joint]?.position = from.position.lerp(to: sample.position, t)
            }
            person.pose = pose
            // Identity evidence is as good on either side of the shot, unless one side is contradictory.
            if person.identity != .ambiguous, old.identity != .ambiguous, old.identity.confidence > person.identity.confidence,
               person.identity.playerID == old.identity.playerID { person.identity = old.identity }
            person.lastSeen = time
            return person
        }
        return result
    }

    /// People moved along their current course to `time`.
    static func moved(_ snapshot: TrackingSnapshot, to time: TimeInterval, limit: TimeInterval) -> TrackingSnapshot {
        let step = min(max(0, time - snapshot.timestamp), limit)
        var result = snapshot
        result.timestamp += step
        result.people = snapshot.people.map { person in
            var moved = shifted(person, by: min(limit, result.timestamp - person.lastSeen))
            if person.lastSeen == snapshot.timestamp { moved.lastSeen = result.timestamp }
            return moved
        }
        return result
    }

    private static func shifted(_ person: TrackedPerson, by dt: TimeInterval) -> TrackedPerson {
        var person = person
        for joint in person.pose.joints.keys {
            person.pose.joints[joint]?.position.x += person.velocity.x * CGFloat(dt)
            person.pose.joints[joint]?.position.y += person.velocity.y * CGFloat(dt)
        }
        return person
    }
}
