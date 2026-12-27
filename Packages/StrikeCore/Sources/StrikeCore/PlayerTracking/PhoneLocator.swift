#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// Pinhole model of one camera frame, in units of the image height.
public struct CameraLens: Equatable, Sendable {
    public var focal: Double
    /// Principal point in the sensor's native orientation.
    public var center: CGPoint
    public var aspect: Double
    public var orientation: CameraOrientation

    public init(focal: Double, center: CGPoint, aspect: Double, orientation: CameraOrientation) {
        self.focal = focal
        self.center = center
        self.aspect = aspect
        self.orientation = orientation
    }

    /// `p` is in ARKit camera space: +x right, +y up, -z forward, sensor-native orientation.
    /// Returns nil for points behind or almost at the camera.
    public func project(_ p: Vec3) -> CGPoint? {
        let depth = -p.z
        guard depth > 0.2 else { return nil }
        let x = Double(center.x) + focal * p.x / depth
        let y = Double(center.y) - focal * p.y / depth
        switch orientation {
        case .sensorNative: return CGPoint(x: x, y: y)
        case .rotated180: return CGPoint(x: aspect - x, y: 1 - y)
        }
    }
}

/// Another player's phone, as reported by the shared AR space.
public struct PhonePose: Equatable, Sendable {
    /// Identifier of the AR session running on that phone.
    public var space: UUID
    public var world: Vec3
    /// Same point relative to the local camera.
    public var camera: Vec3

    public init(space: UUID, world: Vec3, camera: Vec3) {
        self.space = space
        self.world = world
        self.camera = camera
    }
}

/// Where a player's phone appears in the current camera frame.
public struct PhoneSighting: Equatable, Sendable {
    public var player: PlayerID
    /// Tracking space, possibly outside the picture. Nil when behind the camera.
    public var point: CGPoint?
    /// Metres in front of the camera.
    public var distance: Double
    public var focal: Double
    /// Measured distance to whatever is visible at `point`, with a depth sensor.
    public var visibleDistance: Double?
    /// Position in the local AR space.
    public var world: Vec3?

    public init(player: PlayerID, point: CGPoint?, distance: Double, focal: Double, visibleDistance: Double? = nil, world: Vec3? = nil) {
        self.player = player
        self.point = point
        self.distance = distance
        self.focal = focal
        self.visibleDistance = visibleDistance
        self.world = world
    }

    /// Tracking units per metre at the phone's distance.
    var scale: Double { focal / max(distance, 0.01) }
}

/// Turns raw phone poses into sightings of known players and drops positions that stopped updating.
public struct PhoneLocator: Sendable {
    /// A phone in someone's hands always moves a little, so a frozen position means it was lost.
    public static let staleAfter: TimeInterval = 2

    private var players: [UUID: PlayerID] = [:]
    private var lastMove: [UUID: (position: Vec3, at: TimeInterval)] = [:]

    public init() {}

    public mutating func register(_ spaces: [PlayerID: UUID]) {
        // Two players claiming the same phone cannot be told apart, so neither is accepted.
        let owners = Dictionary(grouping: spaces.keys) { spaces[$0] }
        players = [:]
        for case (let space?, let ids) in owners where ids.count == 1 { players[space] = ids[0] }
        lastMove = lastMove.filter { players[$0.key] != nil }
    }

    public mutating func locate(_ phones: [PhonePose], lens: CameraLens, at time: TimeInterval) -> [PhoneSighting] {
        phones.compactMap { phone in
            guard let player = players[phone.space], phone.world.isFinite, phone.camera.isFinite else { return nil }
            if lastMove[phone.space]?.position != phone.world { lastMove[phone.space] = (phone.world, time) }
            guard let moved = lastMove[phone.space]?.at, time - moved < Self.staleAfter else { return nil }
            return PhoneSighting(player: player, point: lens.project(phone.camera), distance: -phone.camera.z, focal: lens.focal,
                                 world: phone.world)
        }
    }
}
