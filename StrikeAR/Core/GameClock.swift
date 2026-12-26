import QuartzCore

/// One monotonic clock for everything. ARFrame timestamps use the same time base.
enum GameClock {
    static var now: TimeInterval { CACurrentMediaTime() }
}
