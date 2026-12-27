import CoreGraphics
import Foundation
import StrikeCore

/// Source of people and their phones: the real camera or a simulation.
@MainActor
protocol TrackingProvider: AnyObject {
    var isSimulated: Bool { get }
    var snapshot: TrackingSnapshot { get }
    /// `spaces` are the AR sessions of the players' phones.
    func configure(players: Set<PlayerID>, spaces: [PlayerID: UUID], localPlayer: PlayerID?)
    /// Players whose phones can be located right now.
    var linkedPlayers: Set<PlayerID> { get }
    /// Capture time of the camera picture on screen, a little before now.
    var pictureTime: TimeInterval { get }
    /// Metres to the surface under a tracking-space point, when a depth sensor is available.
    func depth(at point: CGPoint) -> Double?
}

/// Synthetic people run through the same tracker as real detections.
@MainActor
final class SimulatedTracking: TrackingProvider {
    let isSimulated = true
    private(set) var snapshot = TrackingSnapshot.empty
    private var tracker = PlayerTracker()
    private var world = SimulatedWorld()
    private(set) var linkedPlayers: Set<PlayerID> = []
    private var gate = FrameGate(rate: 12)

    func configure(players: Set<PlayerID>, spaces: [PlayerID: UUID], localPlayer: PlayerID?) {
        tracker.register(players: players, localPlayer: localPlayer)
        let others = players.filter { $0 != localPlayer }
        guard others != linkedPlayers else { return }
        linkedPlayers = others
        world.setPlayers(others.sorted())
    }

    func update(camera: SimulatedCamera, aspect: Double, now: TimeInterval) {
        guard gate.tryBegin(at: now) else { return }
        let seen = world.observe(camera: camera, aspect: aspect, time: now)
        snapshot = tracker.update(detections: seen.detections, phones: seen.phones, timestamp: now)
        gate.finish()
    }

    var pictureTime: TimeInterval { GameClock.now }
    func depth(at point: CGPoint) -> Double? { nil }
}
