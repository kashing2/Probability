import CoreGraphics
import Foundation
import StrikeCore

/// Source of people and marker observations: the real camera or a simulation.
@MainActor
protocol TrackingProvider: AnyObject {
    var isSimulated: Bool { get }
    var snapshot: TrackingSnapshot { get }
    func configure(markerSet: MarkerSetID?, players: Set<PlayerID>, localPlayer: PlayerID?)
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
    private var markerSet: MarkerSetID?
    private var gate = FrameGate(rate: 12)

    func configure(markerSet: MarkerSetID?, players: Set<PlayerID>, localPlayer: PlayerID?) {
        self.markerSet = markerSet
        tracker.register(markerSet: markerSet, players: players, localPlayer: localPlayer)
        world.setPlayers(players.filter { $0 != localPlayer }.sorted())
    }

    func update(camera: SimulatedCamera, aspect: Double, now: TimeInterval) {
        guard let markerSet, gate.tryBegin(at: now) else { return }
        let seen = world.observe(camera: camera, aspect: aspect, markerSet: markerSet, time: now)
        snapshot = tracker.update(detections: seen.detections, markers: seen.markers, timestamp: now)
        gate.finish()
    }

    func depth(at point: CGPoint) -> Double? { nil }
}
