import Foundation
import StrikeCore

/// Keeps the phones of a room located relative to each other, and tells the host about it.
@MainActor
final class PhoneLinker {
    private let scene: GameScene
    private let room: RoomSession
    private var configuredRoster: [RosterEntry] = []
    private var lastReport: (links: Set<PlayerID>, at: TimeInterval) = ([], 0)

    init(scene: GameScene, room: RoomSession) {
        self.scene = scene
        self.room = room
        configure()
    }

    private func configure() {
        guard let roster = room.lobby?.roster, roster != configuredRoster else { return }
        configuredRoster = roster
        let spaces = roster.reduce(into: [PlayerID: UUID]()) { $0[$1.id] = $1.space }
        scene.tracking.configure(players: Set(roster.map(\.id)), spaces: spaces, localPlayer: room.playerID)
    }

    /// Repeats once a second, because messages are lost while reconnecting.
    /// - Returns: names of the players whose phones cannot be located.
    func update(now: TimeInterval) -> [String] {
        configure()
        let links = scene.tracking.linkedPlayers
        let missing = (room.snapshot?.players ?? []).filter {
            $0.id != room.playerID && $0.isConnected && !$0.hasForfeited && !links.contains($0.id)
        }.map(\.nickname)
        guard room.status == .connected, now - lastReport.at > 1 || links != lastReport.links else { return missing }
        lastReport = (links, now)
        if let space = scene.space, room.localEntry?.space != space { room.announceSpace(space) }
        if case .linking = room.snapshot?.phase { room.reportLinks(links) }
        return missing
    }
}
