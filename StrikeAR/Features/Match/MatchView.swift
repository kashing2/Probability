import StrikeCore
import SwiftUI

struct MatchView: View {
    let room: RoomSession
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: MatchController?
    @State private var isConfirmingLeave = false
    @State private var showsSettings = false

    var body: some View {
        ZStack {
            if let controller { content(controller) } else { Palette.obsidian.ignoresSafeArea() }
            // Drawn on top, so the match keeps running underneath.
            if showsSettings { SettingsView(onClose: { showsSettings = false }) }
        }
        .task {
            guard controller == nil else { return }
            let new = MatchController(app: app, room: room)
            controller = new
            await new.load()
        }
        .onDisappear { controller?.stop() }
        // Leaving the app hides the camera, so the match stops for everyone's safety.
        .onChange(of: scenePhase) { _, phase in if phase == .inactive { room.requestPause() } }
        .onChange(of: app.performance.thermal) { controller?.applySettings() }
        .onChange(of: app.settings) { controller?.applySettings() }
        .confirmationDialog("Leave the match?", isPresented: $isConfirmingLeave) {
            Button("Leave match", role: .destructive) { app.leaveRoom() }
        } message: { Text(room.isHost ? "You are the host, so the room closes for everyone." : "You cannot rejoin this match.") }
    }

    @ViewBuilder
    private func content(_ c: MatchController) -> some View {
        SightView(scene: c.scene, weapon: c.weapon, settings: app.settings, isActive: c.isFiring) {
            TrackingOverlay(scene: c.scene, names: c.names, showsDebug: app.showsDebugOverlay)
        }
        DamageVignette(intensity: max(app.settings.reducedFlash ? c.damageFlash * 0.4 : c.damageFlash, lowHealthGlow))
        if let angle = c.damageAngle { DamageDirectionView(angle: angle).ignoresSafeArea() }
        HitMarkerView(feedback: c.feedback).ignoresSafeArea()
        if let target = c.targetLabel, c.feedback == nil {
            Text(target.name).font(.label(13, weight: .bold)).foregroundStyle(target.isFriendly ? Palette.friendly : Palette.warmWhite)
                .shadow(color: .black, radius: 2).offset(y: 34).ignoresSafeArea().allowsHitTesting(false)
        }

        VStack(spacing: 6) {
            topBar(c)
            if c.scene.tracking.isSimulated { SimulationBadge() }
            if let warning = c.scene.status.warning {
                WarningBanner(message: warning.message, showsSettings: warning == .permissionDenied)
            }
            if c.scene.status.cannotReadSpace {
                WarningBanner(message: "PHONES CANNOT SHARE POSITIONS. UPDATE THEM ALL TO THE SAME iOS VERSION.", showsSettings: false)
            } else if room.snapshot?.phase.isActive == true, !c.unlinked.isEmpty {
                WarningBanner(message: "CANNOT LOCATE \(c.unlinked.joined(separator: ", ")). BOTH LOOK AT THE SAME AREA.", showsSettings: false)
            }
            Spacer()
            HStack(alignment: .bottom, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    if let me = room.localState { HealthBar(health: me.health, maximum: room.snapshot?.config.maxHealth ?? 100) }
                    AmmoView(display: c.weapon.display)
                }
                Spacer()
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 10)
        .shadow(color: .black.opacity(0.6), radius: 2)

        if room.localState?.isAlive == true { CombatControls(weapon: c.weapon, settings: app.settings) }
        if app.showsDebugOverlay {
            DiagnosticsPanel(status: c.scene.status, thermal: app.performance.thermal, room: room)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, 20)
        }
        stateOverlay(c)
    }

    private func openSettings(_ c: MatchController) {
        c.weapon.releaseTrigger()
        showsSettings = true
    }

    private var lowHealthGlow: Double {
        guard let me = room.localState, me.isAlive, me.health <= 30 else { return 0 }
        return 0.35
    }

    private func topBar(_ c: MatchController) -> some View {
        HStack(alignment: .top) {
            Scoreboard(room: room, limit: 3).frame(width: 190, alignment: .leading)
            Spacer()
            VStack(spacing: 0) {
                Text(Double(c.secondsLeft).clockText).font(.numeric(28))
                HStack(spacing: 8) {
                    if let s = room.snapshot, s.config.mode.isTeamBased {
                        Text("\(s.alphaScore)").foregroundStyle(Team.alpha.color)
                        Text(":").foregroundStyle(Palette.muted)
                        Text("\(s.bravoScore)").foregroundStyle(Team.bravo.color)
                    } else {
                        Text("\(room.snapshot?.aliveCount ?? 0) IN PLAY").foregroundStyle(Palette.muted)
                    }
                }
                .font(.numeric(15))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 5) {
                HStack(spacing: 8) {
                    NetworkBadge(quality: room.quality)
                    HUDButton(icon: .settings, label: "Settings") { openSettings(c) }.scaleEffect(0.8)
                    HUDButton(icon: .pause, label: "Pause") { room.requestPause() }.scaleEffect(0.8)
                }
                ForEach(c.feed) { entry in
                    Text("\(entry.shooter)  \(Text(entry.weapon).foregroundStyle(Palette.amber))  \(entry.target)")
                        .font(.label(13, weight: .bold)).lineLimit(1)
                }
            }
            .frame(width: 230, alignment: .trailing)
        }
    }

    @ViewBuilder
    private func stateOverlay(_ c: MatchController) -> some View {
        if room.status == .reconnecting {
            ModalPanel(title: "RECONNECTING") {
                ProgressView().tint(Palette.amber)
                Text("Your place is held for 30 seconds.").font(.label(15)).foregroundStyle(Palette.muted)
                TacticalButton("LEAVE", role: .danger) { app.leaveRoom() }
            }
        } else if let snapshot = room.snapshot {
            switch snapshot.phase {
            case .linking(let linked):
                LinkingPanel(room: room, linked: linked, unlinked: c.unlinked) { isConfirmingLeave = true }
            case .countdown:
                VStack(spacing: 6) {
                    Text(snapshot.config.mode.displayName).font(.display(22)).foregroundStyle(Palette.amber)
                    Text("\(c.countdown ?? 0)").font(.numeric(96)).contentTransition(.numericText())
                }
                .shadow(color: .black, radius: 6).allowsHitTesting(false)
            case .paused:
                ModalPanel(title: "MATCH PAUSED") {
                    Scoreboard(room: room, limit: 6)
                    if room.isHost {
                        HStack(spacing: 12) {
                            TacticalButton("END MATCH", role: .danger) { room.endMatch() }
                            TacticalButton("RESUME", icon: .play, role: .primary) { room.resumeMatch() }
                        }
                    } else {
                        Text("The host can resume.").font(.label(15)).foregroundStyle(Palette.muted)
                    }
                    TacticalButton("LEAVE MATCH", role: .quiet) { isConfirmingLeave = true }
                }
            case .active where room.localState?.isAlive == false:
                VStack(spacing: 10) {
                    Text("ELIMINATED").font(.display(40, weight: .black)).foregroundStyle(Palette.damage)
                    if let wait = c.respawnIn {
                        Text("BACK IN \(wait)").font(.numeric(24))
                    } else {
                        Text("SPECTATING").font(.display(20)).foregroundStyle(Palette.muted)
                        Scoreboard(room: room, limit: 6).padding(14).frame(width: 340).panel()
                    }
                }
                .shadow(color: .black, radius: 5)
            default:
                EmptyView()
            }
        }
    }
}

/// Shown while the phones work out where they are relative to each other. The camera stays visible.
private struct LinkingPanel: View {
    let room: RoomSession
    let linked: [PlayerID]
    let unlinked: [String]
    let onLeave: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Text("LINK PHONES").font(.display(24)).foregroundStyle(Palette.amber)
            Text("Stand side by side. Point every phone at the same detailed area and move it slowly.")
                .font(.label(15, weight: .medium)).multilineTextAlignment(.center)
            HStack(spacing: 14) {
                ForEach((room.snapshot?.players ?? []).filter { !$0.hasForfeited }) { player in
                    let isLinked = linked.contains(player.id)
                    HStack(spacing: 5) {
                        GameIconView(icon: isLinked ? .check : .target).frame(width: 13, height: 13)
                        Text(player.nickname).font(.label(14, weight: .bold)).lineLimit(1)
                    }
                    .foregroundStyle(isLinked ? Palette.success : Palette.muted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(player.nickname), \(isLinked ? "linked" : "searching")")
                }
            }
            if !unlinked.isEmpty {
                Text("This phone is looking for \(unlinked.joined(separator: ", ")).").font(.label(13)).foregroundStyle(Palette.muted)
            }
            HStack(spacing: 10) {
                TacticalButton("LEAVE", role: .quiet, height: 38) { onLeave() }
                if room.isHost { TacticalButton("START ANYWAY", role: .standard, height: 38) { room.skipLinking() } }
            }
            if room.isHost {
                Text("Players who are not linked cannot be hit.").font(.label(12)).foregroundStyle(Palette.muted)
            }
        }
        .padding(14).frame(width: 440).panel()
        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 14)
    }
}

struct NetworkBadge: View {
    let quality: NetworkQuality

    var body: some View {
        let bars = switch quality { case .excellent: 3; case .good: 2; case .poor: 1; case .lost: 0 }
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Rectangle().fill(i < bars ? (bars == 1 ? Palette.amber : Palette.success) : Palette.line).frame(width: 4, height: 6 + CGFloat(i) * 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Connection \(quality.rawValue)")
    }
}

/// Live ranking, best first.
struct Scoreboard: View {
    let room: RoomSession
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(ranked.prefix(limit)) { player in
                HStack(spacing: 7) {
                    Rectangle().fill(isTeamMode ? player.team.color : player.accent.color).frame(width: 3, height: 16)
                    Text(player.nickname).font(.label(14, weight: player.id == room.playerID ? .heavy : .semibold)).lineLimit(1)
                    if !player.isConnected { Text("OFFLINE").font(.label(10)).foregroundStyle(Palette.amber) }
                    Spacer(minLength: 4)
                    Text("\(player.health)").font(.numeric(12)).foregroundStyle(Palette.muted)
                    Text("\(player.stats.eliminations)").font(.numeric(16)).frame(width: 24, alignment: .trailing)
                }
                .opacity(player.isAlive ? 1 : 0.45)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var isTeamMode: Bool { room.snapshot?.config.mode.isTeamBased == true }

    private var ranked: [PlayerState] {
        (room.snapshot?.players ?? []).filter { !$0.hasForfeited }.sorted {
            ($0.stats.eliminations, -$0.stats.deaths, Int($1.id.rawValue)) > ($1.stats.eliminations, -$1.stats.deaths, Int($0.id.rawValue))
        }
    }
}
