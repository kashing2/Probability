import StrikeCore
import SwiftUI

/// Everything that happens inside a room: connecting, lobby, match and results.
struct RoomView: View {
    let room: RoomSession
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let snapshot = room.snapshot, snapshot.config.mode == .coop {
                OperationView(config: snapshot.config.operation, room: room) { app.leaveRoom() }.id(room.matchID)
            } else if let result = room.snapshot?.result {
                ResultsView(room: room, result: result)
            } else if room.snapshot != nil {
                // A new match gets a fresh controller.
                MatchView(room: room).id(room.matchID)
            } else if room.lobby != nil {
                LobbyView(room: room)
            } else {
                ScreenScaffold(title: "JOINING", onBack: { app.leaveRoom() }) {
                    VStack(spacing: ui(14)) {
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
    @State private var showsInvite = false
    @State private var armorySlot: LoadoutSlot?

    var body: some View {
        ZStack {
            LobbyStage(members: squad, reducedMotion: app.settings.reducedMotion).ignoresSafeArea()
            ScreenScaffold(title: "LOBBY", onBack: { app.leaveRoom() }, hasBackdrop: false) {
                if room.isSimulation { SimulationBadge() }
                Text(room.roomCode).font(.numeric(28)).tracking(ui(3)).foregroundStyle(Palette.amber)
                    .accessibilityLabel("Room code \(room.roomCode)")
            } content: {
                if let lobby = room.lobby {
                    HStack(alignment: .top, spacing: ui(12)) {
                        VStack(spacing: ui(8)) {
                            roster(lobby).padding(ui(12)).frame(maxHeight: .infinity, alignment: .top).panel(opacity: 0.82)
                            if let me = room.localEntry { equipment(me, lobby.config.mode) }
                        }
                        .frame(width: ui(280))
                        // The squad stands here.
                        Spacer(minLength: 0)
                        VStack(spacing: ui(10)) {
                            ScrollView {
                                if room.isHost {
                                    MatchConfigEditor(config: lobby.config, onShuffle: { room.shuffleTeams() }) { room.setConfig($0) }
                                } else {
                                    ConfigSummary(config: lobby.config)
                                }
                            }
                            .scrollIndicators(.hidden)
                            .frame(maxHeight: .infinity).padding(ui(12)).panel(opacity: 0.82)
                            mainAction(lobby)
                        }
                        .frame(width: ui(300))
                    }
                }
            }
            if armorySlot != nil, let me = room.localEntry {
                ArmoryView(loadout: Binding(get: { me.loadout }, set: { choose($0) }), slot: armorySlot ?? .primary) { armorySlot = nil }
            }
        }
        .sheet(isPresented: $showsInvite) { InviteView(room: room).presentationBackground(Palette.obsidian) }
        .onChange(of: room.lobby?.roster.count) { old, new in
            if let old, let new, new > old { app.audio.play(.menuConfirm) }
        }
    }

    /// Everyone in the room, me first.
    private var squad: [LobbyMember] {
        guard let lobby = room.lobby else { return [] }
        let isTeamBased = lobby.config.mode.isTeamBased
        return lobby.roster.sorted { ($0.id == room.playerID ? 0 : 1, $0.id.rawValue) < ($1.id == room.playerID ? 0 : 1, $1.id.rawValue) }.map { entry in
            let id = lobby.config.mode == .duel ? WeaponID.p12 : entry.loadout.primary
            return LobbyMember(id: Int(entry.id.rawValue), weapon: id, fitting: entry.loadout[fitting: id], finish: entry.id == room.playerID ? app.progress.finish(of: id) : .standard,
                               accent: isTeamBased ? (entry.team == .alpha ? .blue : .amber) : entry.accent, isReady: entry.isReady || entry.isHost)
        }
    }

    private func choose(_ loadout: Loadout) {
        app.choose(loadout)
        room.setLoadout(loadout)
    }

    // MARK: Players

    private func roster(_ lobby: LobbyState) -> some View {
        let ready = lobby.roster.filter { $0.isReady || $0.isHost }.count
        return VStack(alignment: .leading, spacing: ui(8)) {
            HStack {
                Text("PLAYERS \(lobby.roster.count)/\(StrikeProtocol.maximumPlayers)")
                Spacer()
                Text("\(ready) READY").foregroundStyle(ready == lobby.roster.count ? Palette.success : Palette.muted)
            }
            .font(.label(13)).foregroundStyle(Palette.muted)
            ScrollView {
                VStack(spacing: ui(6)) {
                    if lobby.config.mode.isTeamBased {
                        ForEach(Team.allCases, id: \.self) { team in
                            HStack(spacing: ui(8)) {
                                Text("TEAM \(team.displayName)").font(.label(13, weight: .bold)).foregroundStyle(team.color)
                                Rectangle().fill(team.color.opacity(0.4)).frame(height: 1)
                                if let me = room.localEntry, me.team != team {
                                    Button("JOIN \(team.displayName)") {
                                        app.audio.play(.menuTap)
                                        room.setTeam(team)
                                    }
                                    .font(.label(13, weight: .bold)).foregroundStyle(team.color).frame(minHeight: ui(32))
                                }
                            }
                            ForEach(lobby.roster.filter { $0.team == team }) { row($0, lobby.config.mode) }
                        }
                    } else {
                        ForEach(lobby.roster) { row($0, lobby.config.mode) }
                    }
                    if !room.isSimulation, lobby.roster.count < StrikeProtocol.maximumPlayers { openSlot }
                }
            }
            .scrollIndicators(.hidden)
        }
    }

    private func row(_ entry: RosterEntry, _ mode: GameMode) -> some View {
        HStack(spacing: ui(10)) {
            Text("\(entry.id.rawValue)").font(.numeric(18)).foregroundStyle(Palette.obsidian).frame(width: ui(30), height: ui(30))
                .background(mode.isTeamBased ? entry.team.color : entry.accent.color)
                .accessibilityLabel("Player number \(entry.id.rawValue)")
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: ui(6)) {
                    Text(entry.nickname).font(.display(18)).lineLimit(1)
                    if entry.id == room.playerID { Text("YOU").font(.label(11, weight: .bold)).foregroundStyle(Palette.amber) }
                }
                if mode.usesLoadouts {
                    Text(entry.loadout.weapons.map { WeaponCatalog.standard[$0].name }.joined(separator: " + "))
                        .font(.label(12)).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            Text(entry.isHost ? "HOST" : entry.isReady ? "READY" : "NOT READY").font(.label(13, weight: .bold))
                .foregroundStyle(entry.isHost ? Palette.amber : entry.isReady ? Palette.success : Palette.muted)
            if room.isHost, !entry.isHost {
                Button { room.kick(entry.id) } label: { GameIconView(icon: .close).frame(width: ui(12), height: ui(12)).frame(width: ui(44), height: ui(36)) }
                    .foregroundStyle(Palette.muted).accessibilityLabel("Remove \(entry.nickname)")
            }
        }
        .padding(.horizontal, ui(10)).frame(minHeight: ui(44)).background(Palette.obsidian.opacity(0.5))
    }

    private var openSlot: some View {
        Button {
            app.audio.play(.menuTap)
            showsInvite = true
        } label: {
            HStack(spacing: ui(10)) {
                GameIconView(icon: .card).frame(width: ui(16), height: ui(16))
                Text("INVITE A FRIEND").font(.display(16))
                Spacer()
                Text("CODE OR QR").font(.label(12))
            }
            .foregroundStyle(Palette.muted)
            .padding(.horizontal, ui(16)).frame(maxWidth: .infinity, minHeight: ui(44)).contentShape(Rectangle())
            .overlay(Rectangle().strokeBorder(Palette.line, style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
        .buttonStyle(.plain).accessibilityIdentifier("INVITE")
    }

    // MARK: Own weapons

    @ViewBuilder
    private func equipment(_ me: RosterEntry, _ mode: GameMode) -> some View {
        if mode.usesLoadouts {
            HStack(spacing: ui(8)) {
                slotButton("PRIMARY", .primary, me.loadout)
                slotButton("SECONDARY", .secondary, me.loadout)
                skillButton(me.loadout)
            }
        } else if mode == .duel {
            VStack(alignment: .leading, spacing: ui(6)) {
                Text("EVERYONE STARTS WITH A P12").font(.display(15)).lineLimit(1).minimumScaleFactor(0.7)
                Text("Shoot well, win rounds and buy the rest between them.").font(.label(12, weight: .medium)).foregroundStyle(Palette.muted)
                HStack(spacing: ui(8)) {
                    // Bought weapons come with the parts fitted here.
                    TacticalButton("PARTS", icon: .loadout, role: .quiet) { armorySlot = .primary }
                    skillButton(me.loadout)
                }
            }
            .padding(ui(10)).frame(maxWidth: .infinity).panel()
        } else {
            VStack(alignment: .leading, spacing: ui(4)) {
                Text("WEAPONS IN ORDER").font(.label(12)).foregroundStyle(Palette.muted)
                ScrollView(.horizontal) {
                    HStack(spacing: ui(12)) {
                        ForEach(Array(GameMode.ladder.enumerated()), id: \.element) { index, id in
                            VStack(spacing: 0) {
                                WeaponThumbnail(id: id).frame(width: ui(72), height: ui(29))
                                Text("\(index + 1) \(WeaponCatalog.standard[id].name)").font(.label(11, weight: .bold))
                            }
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            .padding(ui(10)).frame(maxWidth: .infinity).panel()
        }
    }

    private func skillButton(_ loadout: Loadout) -> some View {
        Button {
            app.audio.play(.menuTap)
            armorySlot = .skill
        } label: {
            VStack(spacing: ui(3)) {
                HStack(spacing: ui(6)) {
                    GameIconView(icon: loadout.skill.icon).frame(width: ui(22), height: ui(22))
                    GameIconView(icon: loadout.gadget.icon).frame(width: ui(17), height: ui(17)).foregroundStyle(Palette.warmWhite)
                }
                Text(loadout.skill.name).font(.label(11, weight: .bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .foregroundStyle(Palette.friendly)
            .padding(.horizontal, ui(6)).frame(width: ui(84)).frame(minHeight: ui(62)).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: .standard))
        .accessibilityLabel("Skill, \(loadout.skill.name), throwing \(loadout.gadget.name)").accessibilityIdentifier("CHOOSE SKILL")
    }

    private func slotButton(_ title: String, _ slot: LoadoutSlot, _ loadout: Loadout) -> some View {
        Button {
            app.audio.play(.menuTap)
            armorySlot = slot
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.label(10)).foregroundStyle(Palette.muted).lineLimit(1)
                Text(WeaponCatalog.standard[loadout[slot]].name).font(.display(18)).lineLimit(1).minimumScaleFactor(0.7)
                WeaponThumbnail(id: loadout[slot]).frame(maxWidth: ui(84), maxHeight: ui(24))
            }
            .padding(.horizontal, ui(8)).frame(maxWidth: .infinity, minHeight: ui(66), alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: .standard))
        .accessibilityLabel("\(title), \(WeaponCatalog.standard[loadout[slot]].name)")
        .accessibilityIdentifier(title)
    }

    // MARK: Starting

    @ViewBuilder
    private func mainAction(_ lobby: LobbyState) -> some View {
        if room.isHost {
            TacticalButton(lobby.config.mode == .coop ? "START OPERATION" : "START MATCH", icon: .play, role: .primary, height: 52) { room.startMatch() }.disabled(room.hostProblem != nil)
            status(hostStatus(lobby), isGood: room.hostProblem == nil)
        } else {
            let isReady = room.localEntry?.isReady ?? false
            TacticalButton(isReady ? "NOT READY" : "READY", icon: isReady ? .close : .check, role: isReady ? .standard : .primary, height: 52) {
                room.setReady(!isReady)
            }
            status(isReady ? "Waiting for the host to start." : "Tap READY when you are set.", isGood: isReady)
        }
    }

    private func status(_ text: String, isGood: Bool) -> some View {
        Text(text).font(.label(13, weight: .medium)).foregroundStyle(isGood ? Palette.success : Palette.muted).lineLimit(1).minimumScaleFactor(0.7)
            // The hangar floor behind it is bright.
            .padding(.horizontal, ui(10)).padding(.vertical, ui(3)).background(Palette.obsidian.opacity(0.72))
    }

    private func hostStatus(_ lobby: LobbyState) -> String {
        switch room.hostProblem {
        case nil: return "Everyone is ready."
        case .notEveryoneReady:
            let waiting = lobby.roster.filter { !$0.isReady && !$0.isHost }.map(\.nickname)
            return "Waiting for \(waiting.joined(separator: ", "))."
        case let problem?: return problem.rawValue
        }
    }
}

private struct MatchConfigEditor: View {
    let config: MatchConfig
    let onShuffle: () -> Void
    let onChange: (MatchConfig) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: ui(9)) {
            Grid(horizontalSpacing: ui(6), verticalSpacing: ui(6)) {
                GridRow {
                    TacticalButton("DUEL", role: config.mode == .duel ? .primary : .quiet, height: 40) { update { $0.mode = .duel } }
                        .accessibilityAddTraits(config.mode == .duel ? .isSelected : []).gridCellColumns(2)
                }
                ForEach([[GameMode.freeForAll, .teamDeathmatch], [.gunGame, .lastPlayerStanding]], id: \.self) { pair in
                    GridRow {
                        ForEach(pair, id: \.self) { mode in
                            TacticalButton(mode == .lastPlayerStanding ? "LAST STANDING" : mode.displayName, role: mode == config.mode ? .primary : .quiet, height: 40) { update { $0.mode = mode } }
                                .accessibilityAddTraits(mode == config.mode ? .isSelected : [])
                        }
                    }
                }
                GridRow {
                    TacticalButton("CO-OP", icon: .raid, role: config.mode == .coop ? .primary : .quiet, height: 40) { update { $0.mode = .coop } }
                        .accessibilityAddTraits(config.mode == .coop ? .isSelected : []).gridCellColumns(2)
                }
            }
            Text(config.mode.summary).font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
            if config.mode == .coop { operation } else { rules }
        }
    }

    @ViewBuilder
    private var operation: some View {
        SegmentPicker(options: [(true, "ZOMBIE APOCALYPSE"), (false, "TACTICAL MISSION")], selection: Binding(get: { config.operation.mode.isSurvival }, set: { isSurvival in
            update { $0.operation.mode = isSurvival ? .survival : .mission(.rescue) }
        }))
        if case .mission(let kind) = config.operation.mode {
            MissionPicker(mission: Binding(get: { kind }, set: { new in update { $0.operation.mode = .mission(new) } }))
        }
        label("DIFFICULTY")
        SegmentPicker(options: RaidDifficulty.allCases.map { ($0, $0.name) }, selection: binding(\.operation.difficulty))
        Text("Up to four players. The host scans the room for everyone.").font(.label(12, weight: .medium)).foregroundStyle(Palette.muted)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: ui(9)) {
            if config.mode.isTeamBased {
                TacticalButton("SHUFFLE TEAMS", icon: .swap, role: .quiet, height: 40, action: onShuffle)
            }
            if config.mode == .duel {
                label("ROUNDS TO WIN")
                SegmentPicker(options: [2, 3, 5, 7].map { ($0, "\($0)") }, selection: binding(\.roundsToWin))
                label("LONGEST ROUND")
                SegmentPicker(options: [(60, "60 S"), (90, "90 S"), (120, "2 MIN")], selection: binding(\.roundDuration))
            } else {
                label("DURATION")
                SegmentPicker(options: [(180, "3 MIN"), (300, "5 MIN"), (600, "10 MIN"), (900, "15 MIN")], selection: binding(\.duration))
            }
            if config.mode.usesScoreLimit {
                label("ELIMINATIONS TO WIN")
                SegmentPicker(options: [5, 10, 15, 25].map { ($0, "\($0)") }, selection: binding(\.scoreLimit))
            }
            label("HEALTH")
            SegmentPicker(options: [(50, "50 FAST"), (100, "100"), (150, "150"), (200, "200 LONG")], selection: binding(\.maxHealth))
            if config.mode.allowsRespawn {
                label("RESPAWN")
                SegmentPicker(options: [(3, "3 S"), (5, "5 S"), (10, "10 S")], selection: binding(\.respawnDelay))
            }
            Toggle("Frags, smoke and flashes", isOn: binding(\.allowsGadgets)).font(.label(15)).tint(Palette.amber)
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
        VStack(alignment: .leading, spacing: ui(8)) {
            Text(config.mode.displayName).font(.display(22)).foregroundStyle(Palette.amber)
            Text(config.mode.summary).font(.label(14, weight: .medium)).foregroundStyle(Palette.muted)
            Rectangle().fill(Palette.line).frame(height: 1)
            if config.mode == .coop { operation } else { rules }
            Text("The host chooses the rules.").font(.label(12)).foregroundStyle(Palette.muted).padding(.top, ui(4))
        }
    }

    @ViewBuilder
    private var operation: some View {
        StatRow(label: "OPERATION", value: config.operation.mode.name)
        if case .mission(let kind) = config.operation.mode { Text(kind.summary).font(.label(13, weight: .medium)).foregroundStyle(Palette.muted) }
        StatRow(label: "DIFFICULTY", value: config.operation.difficulty.name)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: ui(8)) {
            if config.mode == .duel {
                StatRow(label: "ROUNDS TO WIN", value: "\(config.roundsToWin)")
                StatRow(label: "LONGEST ROUND", value: config.roundDuration.clockText)
            } else {
                StatRow(label: "DURATION", value: config.duration.clockText)
            }
            StatRow(label: "THROWABLES", value: config.allowsGadgets ? "ON" : "OFF")
            if config.mode.usesScoreLimit { StatRow(label: "ELIMINATIONS TO WIN", value: "\(config.scoreLimit)") }
            StatRow(label: "HEALTH", value: "\(config.maxHealth)")
            if config.mode.allowsRespawn { StatRow(label: "RESPAWN", value: "\(Int(config.respawnDelay)) S") }
            if config.mode.isTeamBased { StatRow(label: "FRIENDLY FIRE", value: config.friendlyFire ? "ON" : "OFF") }
        }
    }
}

/// Another way to join, instead of typing the code.
private struct InviteView: View {
    let room: RoomSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: ui(12)) {
            HStack {
                Text("INVITE").font(.display(26))
                Spacer()
                TacticalButton("DONE", role: .quiet) { dismiss() }.frame(width: ui(110))
            }
            QRCodeView(payload: RoomInvitation(serviceName: room.serviceName, code: room.roomCode).payload).frame(width: ui(190), height: ui(190))
            Text("Friends on the same Wi-Fi scan this in JOIN ROOM, or type \(room.roomCode).")
                .font(.label(15, weight: .medium)).foregroundStyle(Palette.muted)
        }
        .padding(ui(22))
        .foregroundStyle(Palette.warmWhite)
    }
}
