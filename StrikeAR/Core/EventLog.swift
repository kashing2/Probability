import Foundation
import Observation
import StrikeCore

/// Recent room and match events for the debug overlay. Kept in memory only.
@MainActor
@Observable
final class EventLog {
    struct Entry: Identifiable {
        let id: Int
        var time: TimeInterval
        var text: String
    }

    private(set) var entries: [Entry] = []
    @ObservationIgnored private var nextID = 0
    private static let capacity = 8

    func add(_ text: String) {
        guard RuntimeEnvironment.isDebugBuild else { return }
        entries.append(Entry(id: nextID, time: GameClock.now, text: text))
        nextID += 1
        if entries.count > Self.capacity { entries.removeFirst() }
    }

    func add(_ event: MatchEvent) {
        switch event {
        case .shotRejected(let shooter, let shot, let reason): add("\(shooter) shot \(shot) rejected: \(reason)")
        case .shieldHit(let shooter, let target, let absorbed, let left): add("\(shooter) hit the shield of \(target) -\(absorbed), \(left) left")
        case .skillUsed(let id, let skill): add("\(id) used \(skill.rawValue)")
        case .damage(let shooter, let target, _, let amount, let zone, let left): add("\(shooter) hit \(target) \(zone) -\(amount), \(left) left")
        case .elimination(let shooter, let target, let weapon, _): add("\(shooter) eliminated \(target) with \(weapon?.rawValue ?? "frag")")
        case .gadgetThrown(let id, let thrown): add("\(id) threw \(thrown.gadget.rawValue) \(thrown.id)")
        case .blast(let thrower, let target, let amount, let left): add("frag of \(thrower) hit \(target) -\(amount), \(left) left")
        case .respawn(let id): add("\(id) respawned")
        case .forfeit(let id): add("\(id) forfeited")
        // Sent after every reload; it would push everything else out.
        case .ammoSync: break
        case .phaseChanged(let phase): add("phase \(phase)")
        }
    }
}
