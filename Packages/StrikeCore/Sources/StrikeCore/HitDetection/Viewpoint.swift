import Foundation

/// Where the player stands and looks.
public struct Viewpoint: Equatable, Sendable {
    public var position: Vec3
    /// 0 along -Z, positive to the left.
    public var yaw: Double
    /// Positive looks up.
    public var pitch: Double

    public init(position: Vec3 = .zero, yaw: Double = 0, pitch: Double = 0) {
        self.position = position
        self.yaw = yaw
        self.pitch = pitch
    }

    public func bearing(to target: Vec3) -> Bearing {
        let d = target - position, flat = (d.x * d.x + d.z * d.z).squareRoot()
        return Bearing(turn: DamageDirections.clockwiseAngle(from: position, yaw: yaw, to: target),
                       rise: atan2(d.y, flat) - pitch, distance: d.length)
    }

    /// The same way of looking in another space.
    public func mapped(by frame: SpaceFrame) -> Viewpoint {
        Viewpoint(position: frame.map(position), yaw: yaw + frame.yaw, pitch: pitch)
    }
}

/// How the phone has to move to look at something: to the side and up or down.
public struct Bearing: Equatable, Sendable {
    /// Radians clockwise; half a turn when it is behind.
    public var turn: Double
    /// Radians; positive when it is above the middle of the screen.
    public var rise: Double
    public var distance: Double

    public init(turn: Double, rise: Double, distance: Double = 0) {
        self.turn = turn
        self.rise = rise
        self.distance = distance
    }

    /// Direction on the screen that leads to it, radians clockwise from the top.
    /// The way round is the way the phone has to turn, so something behind and slightly lower still points sideways.
    public var screenAngle: Double { atan2(turn, rise) }

    /// How far the phone has to move altogether.
    public var offset: Double { (turn * turn + rise * rise).squareRoot() }

    /// Roughly within the picture of a phone held sideways.
    public var isInView: Bool { abs(turn) < 0.5 && abs(rise) < 0.27 }

    public enum Level: Sendable { case above, level, below }
    /// Whether it helps to say that it is higher or lower.
    public var level: Level { rise > 0.45 ? .above : rise < -0.45 ? .below : .level }

    /// Small differences would redraw the screen all the time.
    public var rounded: Bearing {
        Bearing(turn: (turn * 40).rounded() / 40, rise: (rise * 40).rounded() / 40, distance: (distance * 2).rounded() / 2)
    }
}
