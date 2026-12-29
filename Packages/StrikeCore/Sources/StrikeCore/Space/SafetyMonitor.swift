import Foundation

/// Watches how the player moves through the real room and warns before something is in the way.
public struct SafetyMonitor: Sendable {
    public enum Warning: Equatable, Sendable {
        case obstacle, tooFast

        public var message: String {
            switch self {
            case .obstacle: "OBSTACLE AHEAD: STOP AND LOOK UP"
            case .tooFast: "TOO FAST: DO NOT RUN"
            }
        }
    }

    /// Faster than a brisk walk.
    static let fastest = 2.1
    private var last: Vec3?
    private var velocity = Vec3.zero
    private var until: TimeInterval = 0
    public private(set) var warning: Warning?

    public init() {}

    /// Call every frame.
    /// - Returns: a warning that has just come up.
    public mutating func update(position: Vec3, map: SpaceMap?, now: TimeInterval, dt: Double) -> Warning? {
        guard position.isFinite, dt > 0, dt < 0.5 else {
            last = nil
            return nil
        }
        defer { last = position }
        guard let last else { return nil }
        let step = (position - last).flat * (1 / dt)
        // The phone finding its place again looks like a leap.
        guard step.length < 8 else {
            velocity = .zero
            return nil
        }
        velocity = velocity + (step - velocity) * min(1, dt * 5)
        let speed = velocity.length
        var found: Warning?
        if speed > Self.fastest {
            found = .tooFast
        } else if speed > 0.35, let map, !map.isEmpty {
            // Far enough to stop: further ahead the faster someone walks.
            let reach = 0.35 + speed * 0.6
            let isBlocked = [0.3, 1.0].contains { height in
                map.distance(along: Ray(origin: Vec3(position.x, map.floor + height, position.z), direction: velocity.normalized), limit: reach) != nil
            }
            if isBlocked { found = .obstacle }
        }
        if let found {
            until = now + 1
            guard found != warning else { return nil }
            warning = found
            return found
        }
        if now > until { warning = nil }
        return nil
    }
}
