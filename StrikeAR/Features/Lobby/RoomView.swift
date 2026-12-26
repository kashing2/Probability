import StrikeCore
import SwiftUI

/// Everything that happens inside a room: connecting, lobby, match and results.
struct RoomView: View {
    let room: RoomSession
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let result = room.snapshot?.result {
                ResultsView(room: room, result: result)
            } else if room.snapshot != nil {
                // A new match gets a fresh controller.
                MatchView(room: room).id(room.matchID)
            } else if room.lobby != nil {
                LobbyView(room: room)
            } else {
                ScreenScaffold(title: "JOINING", onBack: { app.leaveRoom() }) {
                    VStack(spacing: 14) {
                        ProgressView().tint(Palette.amber)
                        Text(room.serviceName).font(.display(22))
                    }
                }
            }
        }
        .onChange(of: room.status, initial: true) { _, status in
            if case .closed(let message) = status { app.leaveRoom(notice: message) }
        }
    }
}

struct LobbyView: View {
    let room: RoomSession
    @Environment(AppModel.self) private var app
    @State private var showsCards = false

    var body: some View {
        ScreenScaffold(title: "LOBBY", onBack: { app.leaveRoom() }) {
            if room.isSimulation { SimulationBadge() }
            Text(room.roomCode).font(.numeric(28)).tracking(3).foregroundStyle(Palette.amber)
                .accessibilityLabel("Room code \(room.roomCode)")
        } content: {
            if let lobby = room.lobby {
                HStack(alignment: .top, spacing: 14) {
                    roster(lobby).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).padding(14).panel()
                    VStack(spacing: 10) {
                        ScrollView {
                            if room.isHost { MatchConfigEditor(config: lobby.config) { room.setConfig($0) } } else { ConfigSummary(config: lobby.config) }
                        }
                        .frame(maxHeight: .infinity).padding(14).panel()
                        TacticalButton("PLAYER CARDS & INVITE", icon: .card) { showsCards = true }
                        mainAction
                    }
                    .frame(width: 330)
                }
                .sheet(isPresented: $showsCards) { CardsView(room: room).presentationBackground(Palette.obsidian) }
            }
        }
    }

    private func roster(_ lobby: LobbyState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PLAYERS \(lobby.roster.count)/\(StrikeProtocol.maximumPlayers)").font(.label(13)).foregroundStyle(Palette.muted)
            ScrollView {
                VStack(spacing: 7) { ForEach(lobby.roster) { row($0, lobby.config.mode) } }
            }
            if let me = room.localEntry {
                if lobby.config.mode.isTeamBased {
                    SegmentPicker(options: Team.allCases.map { ($0, "TEAM \($0.displayName)") },
                                  selection: Binding(get: { me.team }, set: { room.setTeam($0) }))
                }
                SegmentPicker(options: WeaponCatalog.standard.all.map { ($0.id, $0.name) },
                              selection: Binding(get: { me.loadout.primary }, set: { choosePrimary($0, from: me.loadout) }))
            }
        }
    }

    private func choosePrimary(_ id: WeaponID, from current: Loadout) {
        var loadout = current
        if id == loadout.secondary { loadout.secondary = loadout.primary }
        loadout.primary = id
        app.profile.loadout = loadout
        app.store.save()
        room.setLoadout(loadout)
    }

    private func row(_ entry: RosterEntry, _ mode: GameMode) -> some View {
        HStack(spacing: 10) {
            Text("\(entry.id.rawValue)").font(.numeric(18)).foregroundStyle(Palette.obsidian).frame(width: 30, height: 30)
                .background(mode.isTeamBased ? entry.team.color : entry.accent.color)
                .accessibilityLabel("Card number \(entry.id.rawValue)")
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.nickname).font(.display(18)).lineLimit(1)
                Text(entry.loadout.weapons.map { WeaponCatalog.standard[$0].name }.joined(separator: " + "))
                    .font(.label(12)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Text(entry.isHost ? "HOST" : entry.isReady ? "READY" : "WAITING").font(.label(13, weight: .bold))
                .foregroundStyle(entry.isHost ? Palette.amber : entry.isReady ? Palette.success : Palette.muted)
            if room.isHost, !entry.isHost {
                Button { room.kick(entry.id) } label: { GameIconView(icon: .close).frame(width: 12, height: 12).frame(width: 44, height: 36) }
                    .foregroundStyle(Palette.muted).accessibilityLabel("Remove \(entry.nickname)")
            }
        }
        .padding(.horizontal, 10).frame(minHeight: 46).background(Palette.obsidian.opacity(0.5))
    }

    @ViewBuilder
    private var mainAction: some View {
        if room.isHost {
            TacticalButton("START MATCH", icon: .play, role: .primary, height: 54) { room.startMatch() }.disabled(room.hostProblem != nil)
            Text(room.hostProblem?.rawValue ?? "Everyone is ready.").font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
        } else {
            let isReady = room.localEntry?.isReady ?? false
            TacticalButton(isReady ? "NOT READY" : "READY", icon: isReady ? .close : .check, role: isReady ? .standard : .primary, height: 54) {
                room.setReady(!isReady)
            }
        }
    }
}

private struct MatchConfigEditor: View {
    let config: MatchConfig
    let onChange: (MatchConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            label("MODE")
            ForEach(GameMode.allCases, id: \.self) { mode in
                TacticalButton(mode.displayName, role: mode == config.mode ? .primary : .quiet, height: 38) { update { $0.mode = mode } }
            }
            label("DURATION")
            SegmentPicker(options: [(180, "3 MIN"), (300, "5 MIN"), (600, "10 MIN")], selection: binding(\.duration))
            if config.mode != .lastPlayerStanding {
                label("ELIMINATIONS TO WIN")
                SegmentPicker(options: [5, 10, 15, 25].map { ($0, "\($0)") }, selection: binding(\.scoreLimit))
                label("RESPAWN")
                SegmentPicker(options: [(3, "3 S"), (5, "5 S"), (10, "10 S")], selection: binding(\.respawnDelay))
            }
            if config.mode.isTeamBased {
                Toggle("Friendly fire", isOn: binding(\.friendlyFire)).font(.label(15)).tint(Palette.amber)
            }
        }
    }

    private func label(_ text: String) -> some View { Text(text).font(.label(12)).foregroundStyle(Palette.muted) }

    private func binding<Value>(_ path: WritableKeyPath<MatchConfig, Value>) -> Binding<Value> {
        Binding(get: { config[keyPath: path] }, set: { value in update { $0[keyPath: path] = value } })
    }

    private func update(_ change: (inout MatchConfig) -> Void) {
        var copy = config
        change(&copy)
        onChange(copy)
    }
}

private struct ConfigSummary: View {
    let config: MatchConfig

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(config.mode.displayName).font(.display(22)).foregroundStyle(Palette.amber)
            StatRow(label: "DURATION", value: config.duration.clockText)
            if config.mode != .lastPlayerStanding {
                StatRow(label: "ELIMINATIONS TO WIN", value: "\(config.scoreLimit)")
                StatRow(label: "RESPAWN", value: "\(Int(config.respawnDelay)) S")
            }
            if config.mode.isTeamBased { StatRow(label: "FRIENDLY FIRE", value: config.friendlyFire ? "ON" : "OFF") }
        }
    }
}

/// Invitation QR code, printable cards and the marker check.
private struct CardsView: View {
    let room: RoomSession
    @Environment(\.dismiss) private var dismiss
    @State private var file: URL?
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("INVITE & CARDS").font(.display(26))
                    Spacer()
                    TacticalButton("DONE", role: .quiet) { dismiss() }.frame(width: 110)
                }
                HStack(alignment: .top, spacing: 18) {
                    if !room.isSimulation {
                        VStack(spacing: 6) {
                            QRCodeView(payload: RoomInvitation(serviceName: room.serviceName, code: room.roomCode).payload).frame(width: 170, height: 170)
                            Text("SCAN TO JOIN").font(.label(13)).foregroundStyle(Palette.muted)
                        }
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Print one front and one back card per player. Each player wears the number shown next to their name in the lobby. The cards work for this set only: \(room.lobby?.markerSet.rawValue ?? "")")
                            .font(.label(15, weight: .medium)).foregroundStyle(Palette.muted)
                        if let file {
                            ShareLink(item: file) {
                                Text("PRINT OR SHARE PDF").font(.display(17, weight: .bold)).frame(maxWidth: .infinity, minHeight: 46)
                            }
                            .buttonStyle(TacticalButtonStyle(role: .primary))
                        }
                        if let problem { Text(problem).font(.label(14)).foregroundStyle(Palette.damage) }
                        if room.isHost {
                            TacticalButton("NEW CARD SET", icon: .reload, role: .quiet) { room.regenerateMarkers() }
                            Text("A new set makes earlier printouts stop working.").font(.label(13)).foregroundStyle(Palette.muted)
                        }
                    }
                }
            }
            .padding(22)
        }
        .foregroundStyle(Palette.warmWhite)
        .onChange(of: room.lobby?.markerSet, initial: true) { _, set in
            guard let set else { return }
            do {
                file = try MarkerCardPDF.write(set: set, players: 1...UInt8(StrikeProtocol.maximumPlayers))
                problem = nil
            } catch {
                file = nil
                problem = "The PDF could not be saved. Free some storage and try again."
            }
        }
    }
}
