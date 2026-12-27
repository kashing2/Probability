#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public struct TrackingConfig: Codable, Equatable, Sendable {
    public var minimumJointConfidence = 0.3
    /// Low-pass time constant for joint positions.
    public var smoothingTime: TimeInterval = 0.035
    /// Maximum match distance, in torso lengths.
    public var matchRadius = 1.4
    public var duplicateOverlap = 0.6
    public var trackLifetime: TimeInterval = 0.6
    public var maximumPrediction: TimeInterval = 0.15
    /// Torso overlap at which two people can no longer be told apart.
    public var ambiguityContainment = 0.35
    /// How long an identity survives on a continuous track while the phone's position is unknown.
    public var identityHalfLife: TimeInterval = 4
    /// What one sighting of the phone somewhere else leaves of an identity. A single bad frame must not undo it.
    public var identityKeptOnMismatch = 0.75
    public var minimumIdentityConfidence = 0.55
    public var identityGainPerSighting = 0.25
    /// How much better the best match must be than the next one.
    public var identityMargin = 0.35
    /// Farthest a phone is held from the hands or upper torso, in metres, including tracking delay.
    public var phoneReach = 0.75
    /// Farthest a visible hand, elbow or shoulder is from the device its owner holds, in metres.
    public var holdingReach = 0.45
    /// Typical shoulder-to-hip length of a player, in metres.
    public var torsoMetres = 0.5
    /// Below this torso-colour similarity the track probably jumped to someone else.
    public var minimumColorSimilarity = 0.45
    public var maximumSnapshotAge: TimeInterval = 0.25
    /// How long a body that detection lost can still be hit where it was last seen.
    public var maximumCoast: TimeInterval = 0.2
    /// Bodies differing this much in apparent size stand at clearly different distances.
    static let clearSizeRatio = 1.4

    public init() {}
}

public enum TrackIdentity: Equatable, Sendable {
    case unknown
    /// Phone position fits, but not yet enough evidence to score.
    case tentative(PlayerID, confidence: Double)
    case identified(PlayerID, confidence: Double)
    /// Overlapping or contradictory evidence.
    case ambiguous

    public var playerID: PlayerID? {
        switch self {
        case .identified(let id, _), .tentative(let id, _): id
        case .unknown, .ambiguous: nil
        }
    }

    public var confidence: Double {
        switch self {
        case .identified(_, let c), .tentative(_, let c): c
        case .unknown, .ambiguous: 0
        }
    }
}

public struct TrackedPerson: Equatable, Identifiable, Sendable {
    public var id: Int
    public var pose: BodyPose
    /// Tracking units per second.
    public var velocity: CGPoint
    public var confidence: Double
    public var identity: TrackIdentity
    public var lastSeen: TimeInterval
    public var distance: Double?
}

public struct TrackingSnapshot: Equatable, Sendable {
    /// Capture time of the camera frame.
    public var timestamp: TimeInterval
    public var people: [TrackedPerson]
    /// Phones of other players that currently have a live position.
    public var phones: [PhoneSighting]

    /// Players whose position is known, in view or not.
    public var linkedPlayers: Set<PlayerID> { Set(phones.map(\.player)) }

    public static let empty = TrackingSnapshot(timestamp: -.infinity, people: [], phones: [])
    public init(timestamp: TimeInterval, people: [TrackedPerson], phones: [PhoneSighting]) {
        self.timestamp = timestamp
        self.people = people
        self.phones = phones
    }
}

/// Follows anonymous bodies between frames and attaches player identities to them. The position
/// of a player's phone is the only source of identity: a body holding it, at the right distance,
/// is that player. Colour can revoke an identity, never grant one.
public struct PlayerTracker: Sendable {
    private struct Track {
        var id: Int
        var pose: BodyPose
        var velocity: CGPoint = .zero
        var lastSeen: TimeInterval
        var detectionConfidence: Double
        var color: ColorSignature?
        var distance: Double?
        var candidate: PlayerID?
        var identityConfidence = 0.0
        var identityUpdatedAt: TimeInterval
        var isAmbiguous = false

        mutating func clearIdentity() {
            candidate = nil
            identityConfidence = 0
        }
    }

    public var config: TrackingConfig
    private var registered: Set<PlayerID> = []
    private var localPlayer: PlayerID?
    private var tracks: [Track] = []
    private var nextID = 1

    public init(config: TrackingConfig = TrackingConfig()) { self.config = config }

    /// Only the phones of these players can identify anyone.
    public mutating func register(players: Set<PlayerID>, localPlayer: PlayerID?) {
        self.localPlayer = localPlayer
        registered = players
        for i in tracks.indices where !isEligible(tracks[i].candidate) { tracks[i].clearIdentity() }
    }

    public mutating func reset() { tracks.removeAll() }

    public mutating func update(detections: [PersonDetection], phones: [PhoneSighting],
                                timestamp: TimeInterval) -> TrackingSnapshot {
        let known = phones.filter { registered.contains($0.player) && $0.player != localPlayer }
        let clear = detections.map { detection -> PersonDetection in
            var d = detection
            d.pose = d.pose.filtered(minimumConfidence: config.minimumJointConfidence)
            return d
        }
        let usable = suppressDuplicates(HiddenTorso.completed(clear, phones: known, config: config).filter { $0.pose.torsoCenter != nil })
        associate(usable, timestamp: timestamp)
        tracks.removeAll { timestamp - $0.lastSeen > config.trackLifetime }

        decayIdentities(timestamp: timestamp)
        flagOverlaps()
        applyPhones(known, timestamp: timestamp)
        resolveSharedIdentities()
        return snapshot(timestamp: timestamp, phones: known)
    }

    // MARK: Body association

    private func suppressDuplicates(_ detections: [PersonDetection]) -> [PersonDetection] {
        var kept: [PersonDetection] = []
        for d in detections.sorted(by: { $0.pose.meanConfidence > $1.pose.meanConfidence }) {
            let bounds = d.pose.torsoBounds ?? .null
            let length = d.pose.torsoLength ?? 0
            let isDuplicate = kept.contains { other in
                guard let c = d.pose.torsoCenter, let o = other.pose.torsoCenter else { return false }
                return bounds.overlap(with: other.pose.torsoBounds ?? .null) > config.duplicateOverlap
                    && c.distance(to: o) < length * 0.2
            }
            if !isDuplicate { kept.append(d) }
        }
        return kept
    }

    private mutating func associate(_ detections: [PersonDetection], timestamp: TimeInterval) {
        struct Pair { var track: Int; var detection: Int; var cost: Double }
        var pairs: [Pair] = []
        for (t, track) in tracks.enumerated() {
            guard let center = track.pose.torsoCenter, let length = track.pose.torsoLength else { continue }
            let dt = min(config.maximumPrediction, max(0, timestamp - track.lastSeen))
            let predicted = CGPoint(x: Double(center.x) + Double(track.velocity.x) * dt,
                                    y: Double(center.y) + Double(track.velocity.y) * dt)
            for (d, detection) in detections.enumerated() {
                guard let c = detection.pose.torsoCenter, let l = detection.pose.torsoLength else { continue }
                let scale = max(length, l, 0.02)
                let cost = predicted.distance(to: c) / scale + abs(length - l) / scale * 0.5
                if cost < config.matchRadius { pairs.append(Pair(track: t, detection: d, cost: cost)) }
            }
        }
        var usedTracks = Set<Int>(), usedDetections = Set<Int>()
        for pair in pairs.sorted(by: { $0.cost < $1.cost }) {
            guard !usedTracks.contains(pair.track), !usedDetections.contains(pair.detection) else { continue }
            usedTracks.insert(pair.track)
            usedDetections.insert(pair.detection)
            merge(detections[pair.detection], into: pair.track, timestamp: timestamp)
        }
        for (d, detection) in detections.enumerated() where !usedDetections.contains(d) {
            tracks.append(Track(id: nextID, pose: detection.pose, lastSeen: timestamp,
                                detectionConfidence: detection.pose.meanConfidence, color: detection.color,
                                distance: detection.depth, identityUpdatedAt: timestamp))
            nextID += 1
        }
    }

    private mutating func merge(_ detection: PersonDetection, into index: Int, timestamp: TimeInterval) {
        var track = tracks[index]
        let dt = max(1e-3, timestamp - track.lastSeen)
        let blend = 1 - exp(-dt / config.smoothingTime)
        let oldCenter = track.pose.torsoCenter

        var joints: [BodyJoint: JointSample] = [:]
        for (joint, new) in detection.pose.joints {
            if let old = track.pose.joints[joint] {
                joints[joint] = JointSample(position: old.position.lerp(to: new.position, blend),
                                            confidence: new.confidence)
            } else {
                joints[joint] = new
            }
        }
        track.pose = BodyPose(joints: joints)
        if let a = oldCenter, let b = track.pose.torsoCenter {
            let raw = CGPoint(x: Double(b.x - a.x) / dt, y: Double(b.y - a.y) / dt)
            track.velocity = track.velocity.lerp(to: raw, 0.5)
        }
        if let new = detection.color {
            if var known = track.color {
                if known.similarity(to: new) < config.minimumColorSimilarity { track.clearIdentity() }
                known.blend(toward: new, 0.2)
                track.color = known
            } else {
                track.color = new
            }
        }
        track.distance = detection.depth
        track.detectionConfidence = detection.pose.meanConfidence
        track.lastSeen = timestamp
        tracks[index] = track
    }

    // MARK: Identity

    private func isEligible(_ id: PlayerID?) -> Bool {
        guard let id else { return true }
        return registered.contains(id) && id != localPlayer
    }

    private mutating func decayIdentities(timestamp: TimeInterval) {
        for i in tracks.indices {
            let dt = max(0, timestamp - tracks[i].identityUpdatedAt)
            tracks[i].identityConfidence *= pow(0.5, dt / config.identityHalfLife)
            tracks[i].identityUpdatedAt = timestamp
            if tracks[i].identityConfidence < 0.05 { tracks[i].clearIdentity() }
        }
    }

    /// Two overlapping people could swap tracks unnoticed, so both lose their identity
    /// until their phones tell them apart again.
    private mutating func flagOverlaps() {
        for i in tracks.indices { tracks[i].isAmbiguous = false }
        for i in tracks.indices {
            for j in tracks.indices where j > i {
                guard let a = tracks[i].pose.torsoBounds, let b = tracks[j].pose.torsoBounds,
                      a.containment(with: b) > config.ambiguityContainment,
                      !areAtDifferentDistances(tracks[i], tracks[j]) else { continue }
                for k in [i, j] {
                    tracks[k].isAmbiguous = true
                    tracks[k].clearIdentity()
                }
            }
        }
    }

    /// Someone small in the background cannot be mistaken for the person in front.
    private func areAtDifferentDistances(_ a: Track, _ b: Track) -> Bool {
        guard let x = a.pose.torsoLength, let y = b.pose.torsoLength else { return false }
        return max(x, y) > min(x, y) * TrackingConfig.clearSizeRatio
    }

    private mutating func applyPhones(_ phones: [PhoneSighting], timestamp: TimeInterval) {
        let seen = tracks.indices.filter { tracks[$0].lastSeen == timestamp }
        var claims: [Int: [(player: PlayerID, mismatch: Double)]] = [:]
        for phone in phones {
            let fits = seen.compactMap { index in mismatch(tracks[index], phone).map { (index: index, mismatch: $0) } }
                .sorted { $0.mismatch < $1.mismatch }
            // The phone is demonstrably somewhere else, so this body is losing its claim to be that player.
            for index in seen where tracks[index].candidate == phone.player && !fits.contains(where: { $0.index == index }) {
                tracks[index].identityConfidence *= config.identityKeptOnMismatch
            }
            guard let best = fits.first, !tracks[best.index].isAmbiguous else { continue }
            // Two bodies that fit almost equally well prove nothing.
            if fits.count > 1, fits[1].mismatch - best.mismatch < config.identityMargin { continue }
            claims[best.index, default: []].append((phone.player, best.mismatch))
        }
        for (index, unordered) in claims {
            let claim = unordered.sorted { $0.mismatch < $1.mismatch }
            if claim.count > 1, claim[1].mismatch - claim[0].mismatch < config.identityMargin { continue }
            if tracks[index].candidate != claim[0].player { tracks[index].clearIdentity() }
            tracks[index].candidate = claim[0].player
            tracks[index].identityConfidence = min(1, tracks[index].identityConfidence + config.identityGainPerSighting)
        }
    }

    /// How badly a phone fits a body holding it: 0 is perfect, nil is impossible.
    private func mismatch(_ track: Track, _ phone: PhoneSighting) -> Double? {
        guard let point = phone.point, phone.distance > 0.3, let torso = track.pose.torsoCenter,
              let shoulders = track.pose.shoulderCenter, let length = track.pose.torsoLength, length > 0.01 else { return nil }
        let holds = [track.pose.point(.leftWrist), track.pose.point(.rightWrist), torso.midpoint(to: shoulders)]
        let reach = (holds.compactMap { $0?.distance(to: point) }.min() ?? .infinity) / phone.scale / config.phoneReach
        guard reach <= 1 else { return nil }
        // Without a depth sensor, distance is estimated from the size of the torso.
        let bodyDistance = track.distance ?? phone.focal * config.torsoMetres / length
        let tolerance = track.distance == nil ? phone.distance * 0.35 : 0.3
        let depth = max(0, abs(bodyDistance - phone.distance) - config.phoneReach * 0.6) / tolerance
        guard depth <= 1 else { return nil }
        return reach + depth
    }

    /// One player cannot be in two places: the weaker claim, or both when close, is dropped.
    private mutating func resolveSharedIdentities() {
        let groups = Dictionary(grouping: tracks.indices.filter { tracks[$0].candidate != nil }) {
            tracks[$0].candidate
        }
        for indices in groups.values where indices.count > 1 {
            let ordered = indices.sorted { tracks[$0].identityConfidence > tracks[$1].identityConfidence }
            let isClear = tracks[ordered[0]].identityConfidence - tracks[ordered[1]].identityConfidence > 0.3
            for index in isClear ? Array(ordered.dropFirst()) : ordered {
                tracks[index].isAmbiguous = true
                tracks[index].clearIdentity()
            }
        }
    }

    private func snapshot(timestamp: TimeInterval, phones: [PhoneSighting]) -> TrackingSnapshot {
        let people = tracks.map { track -> TrackedPerson in
            let age = timestamp - track.lastSeen
            let decay = max(0, 1 - age / config.trackLifetime)
            let confidence = track.identityConfidence * decay
            let identity: TrackIdentity
            if track.isAmbiguous {
                identity = .ambiguous
            } else if let candidate = track.candidate {
                identity = confidence >= config.minimumIdentityConfidence
                    ? .identified(candidate, confidence: confidence)
                    : .tentative(candidate, confidence: confidence)
            } else {
                identity = .unknown
            }
            return TrackedPerson(id: track.id, pose: track.pose, velocity: track.velocity,
                                 confidence: track.detectionConfidence * decay, identity: identity,
                                 lastSeen: track.lastSeen, distance: track.distance)
        }
        return TrackingSnapshot(timestamp: timestamp, people: people, phones: phones)
    }
}
