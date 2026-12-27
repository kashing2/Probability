#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public struct TrackingConfig: Codable, Equatable, Sendable {
    public var minimumJointConfidence = 0.3
    /// Low-pass time constant for joint positions.
    public var smoothingTime: TimeInterval = 0.06
    /// Maximum match distance, in torso lengths.
    public var matchRadius = 1.4
    public var duplicateOverlap = 0.6
    public var trackLifetime: TimeInterval = 0.6
    public var maximumPrediction: TimeInterval = 0.15
    /// Torso overlap at which two people can no longer be told apart.
    public var ambiguityContainment = 0.35
    /// How long an identity survives without its marker on a continuous track.
    public var identityHalfLife: TimeInterval = 2.5
    public var minimumIdentityConfidence = 0.55
    public var identityGainPerSighting = 0.4
    /// Below this torso-colour similarity the track probably jumped to someone else.
    public var minimumColorSimilarity = 0.45
    public var maximumSnapshotAge: TimeInterval = 0.25

    public init() {}
}

public enum TrackIdentity: Equatable, Sendable {
    case unknown
    /// Marker sighted, but not yet enough evidence to score.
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
    public var markers: [MarkerObservation]

    public static let empty = TrackingSnapshot(timestamp: -.infinity, people: [], markers: [])
    public init(timestamp: TimeInterval, people: [TrackedPerson], markers: [MarkerObservation]) {
        self.timestamp = timestamp
        self.people = people
        self.markers = markers
    }
}

/// Follows anonymous bodies between frames and attaches player identities to them, using
/// QR markers as the only source of identity. Colour can revoke an identity, never grant one.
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
    public private(set) var markerSet: MarkerSetID?
    private var registered: Set<PlayerID> = []
    private var localPlayer: PlayerID?
    private var tracks: [Track] = []
    private var nextID = 1

    public init(config: TrackingConfig = TrackingConfig()) { self.config = config }

    /// Only markers from this set belonging to these players can identify anyone.
    public mutating func register(markerSet: MarkerSetID?, players: Set<PlayerID>, localPlayer: PlayerID?) {
        if markerSet != self.markerSet { tracks.removeAll() }
        self.markerSet = markerSet
        self.localPlayer = localPlayer
        registered = players
        for i in tracks.indices where !isEligible(tracks[i].candidate) { tracks[i].clearIdentity() }
    }

    public mutating func reset() { tracks.removeAll() }

    public mutating func update(detections: [PersonDetection], markers: [MarkerObservation],
                                timestamp: TimeInterval) -> TrackingSnapshot {
        let usable = suppressDuplicates(detections.compactMap { detection -> PersonDetection? in
            var d = detection
            d.pose = d.pose.filtered(minimumConfidence: config.minimumJointConfidence)
            return d.pose.torsoCenter == nil ? nil : d
        })
        associate(usable, timestamp: timestamp)
        tracks.removeAll { timestamp - $0.lastSeen > config.trackLifetime }

        let valid = markers.filter { $0.payload.set == markerSet && registered.contains($0.payload.player) }
        decayIdentities(timestamp: timestamp)
        flagOverlaps()
        applyMarkers(valid, timestamp: timestamp)
        resolveSharedIdentities()
        return snapshot(timestamp: timestamp, markers: markers)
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
    /// and must show a marker again after separating.
    private mutating func flagOverlaps() {
        for i in tracks.indices { tracks[i].isAmbiguous = false }
        for i in tracks.indices {
            for j in tracks.indices where j > i {
                guard let a = tracks[i].pose.torsoBounds, let b = tracks[j].pose.torsoBounds,
                      a.containment(with: b) > config.ambiguityContainment else { continue }
                for k in [i, j] {
                    tracks[k].isAmbiguous = true
                    tracks[k].clearIdentity()
                }
            }
        }
    }

    private mutating func applyMarkers(_ markers: [MarkerObservation], timestamp: TimeInterval) {
        var claims: [Int: Set<PlayerID>] = [:]
        var strength: [Int: Double] = [:]
        for marker in markers {
            let owners = tracks.indices.filter { owns(tracks[$0], marker) }
            // A marker inside two torsos proves nothing.
            guard owners.count == 1, let owner = owners.first, !tracks[owner].isAmbiguous else { continue }
            claims[owner, default: []].insert(marker.payload.player)
            strength[owner] = max(strength[owner] ?? 0, marker.confidence)
        }
        for (index, players) in claims {
            guard players.count == 1, let player = players.first, player != localPlayer else {
                tracks[index].isAmbiguous = true
                tracks[index].clearIdentity()
                continue
            }
            if tracks[index].candidate != player { tracks[index].clearIdentity() }
            tracks[index].candidate = player
            let gain = config.identityGainPerSighting * min(1, max(0, strength[index] ?? 0))
            tracks[index].identityConfidence = min(1, tracks[index].identityConfidence + gain)
        }
    }

    private func owns(_ track: Track, _ marker: MarkerObservation) -> Bool {
        guard track.lastSeen == track.identityUpdatedAt,
              let torso = track.pose.torsoBounds, let length = track.pose.torsoLength else { return false }
        // A card larger than the torso is much closer to the camera than this body.
        guard Double(marker.bounds.height) < length * 1.1 else { return false }
        return torso.insetBy(dx: -length * 0.08, dy: -length * 0.08).contains(marker.bounds.center)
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

    private func snapshot(timestamp: TimeInterval, markers: [MarkerObservation]) -> TrackingSnapshot {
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
        return TrackingSnapshot(timestamp: timestamp, people: people, markers: markers)
    }
}
