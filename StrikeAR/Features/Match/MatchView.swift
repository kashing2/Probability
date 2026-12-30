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
        .alert("Leave the match?", isPresented: $isConfirmingLeave) {
            Button("Leave match", role: .destructive) { app.leaveRoom() }
            Button("Cancel", role: .cancel) {}
        } message: { Text(room.isHost ? "You are the host, so the room closes for everyone." : "You cannot rejoin this match.") }
    }

    @ViewBuilder
    private func content(_ c: MatchController) -> some View {
        SightView(scene: c.scene, weapon: c.weapon, settings: app.settings, isActive: c.isFiring,
                  target: c.targetLabel.map { $0.isFriendly ? Palette.friendly : Palette.damage }) {
            TrackingOverlay(scene: c.scene, names: c.names, showsDebug: app.showsDebugOverlay)
            if app.settings.showsSkeleton { SkeletonOverlay(scene: c.scene) }
        }
        DamageVignette(intensity: max(app.settings.reducedFlash ? c.damageFlash * 0.4 : c.damageFlash, lowHealthGlow))
        ForEach(c.damageHints) { DamageDirectionView(bearing: $0.bearing, strength: $0.strength) }.ignoresSafeArea()
        ForEach(c.radar) { RadarMark(bearing: $0.bearing, name: c.names[$0.id] ?? "") }.ignoresSafeArea()
        ForEach(Array(c.fragWarnings.enumerated()), id: \.offset) { FragWarning(bearing: $0.element) }.ignoresSafeArea()
        if let me = room.localState, me.shield > 0 {
            Rectangle().strokeBorder(Palette.friendly.opacity(0.55), lineWidth: ui(7)).blur(radius: ui(6)).ignoresSafeArea().allowsHitTesting(false)
        }
        HitMarkerView(feedback: c.feedback, count: c.feedbackCount).ignoresSafeArea()
        if let target = c.targetLabel, c.feedback == nil {
            Text(target.name).font(.label(13, weight: .bold)).foregroundStyle(target.isFriendly ? Palette.friendly : Palette.warmWhite)
                .shadow(color: .black, radius: ui(2)).offset(y: ui(34)).ignoresSafeArea().allowsHitTesting(false)
        }

        // The shop fills the screen and has its own clock and pause button.
        if !isShopping {
            VStack(spacing: ui(6)) {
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
                if let announcement = c.announcement {
                    Text(announcement).font(.display(20, weight: .black)).foregroundStyle(Palette.amber)
                        .id(announcement).transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.4)), removal: .opacity))
                        .accessibilityAddTraits(.updatesFrequently)
                }
                Spacer()
                HStack(alignment: .bottom, spacing: ui(26)) {
                    VStack(alignment: .leading, spacing: ui(4)) {
                        if let me = room.localState { HealthBar(health: me.health, maximum: room.snapshot?.config.maxHealth ?? 100, shield: me.shield + me.armor) }
                        AmmoView(display: c.weapon.display)
                    }
                    Spacer()
                }
            }
            .animation(app.settings.reducedMotion ? nil : .snap, value: c.announcement)
            .padding(.horizontal, ui(20)).padding(.vertical, ui(10))
            .shadow(color: .black.opacity(0.6), radius: ui(2))
            .hidden(behind: c.map)
        }

        if let me = room.localState, me.isAlive, !isShopping {
            // Under the buttons, so nobody loses the controls.
            if c.blindness > 0 {
                // Never fully opaque: people are moving in a real room.
                (app.settings.reducedFlash ? Palette.graphite : Color.white).opacity(c.blindness * 0.88).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            }
            if room.snapshot?.config.allowsGadgets == true, room.snapshot?.config.mode != .duel || me.gadgets > 0 {
                GadgetControl(gadget: me.loadout.gadget, count: me.gadgets, settings: app.settings, onPress: c.beginThrow, onRelease: c.endThrow).hidden(behind: c.map)
            }
            CombatControls(weapon: c.weapon, settings: app.settings) {
                SkillButton(skill: me.loadout.skill, charge: me.skillCharge, active: c.skillLeft, action: c.useSkill)
            }
            .hidden(behind: c.map)
        }
        if !isShopping, !isLinking {
            RadarCorner(unit: c.map, top: 82).hidden(behind: c.map)
            if c.map.isExpanded { RadarMapView(unit: c.map, status: c.scene.status) }
        }
        SafetyBanner(status: c.scene.status)
        if app.showsDebugOverlay {
            DiagnosticsPanel(status: c.scene.status, thermal: app.performance.thermal, room: room)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, ui(20))
        }
        stateOverlay(c)
    }

    private func openSettings(_ c: MatchController) {
        c.weapon.releaseTrigger()
        showsSettings = true
    }

    /// Nothing to pause yet; the linking panel has its own way out.
    private var isLinking: Bool {
        if case .linking = room.snapshot?.phase { return true }
        return false
    }

    private var isShopping: Bool {
        if case .shopping = room.snapshot?.phase { return true }
        return false
    }

    private var lowHealthGlow: Double {
        guard let me = room.localState, me.isAlive, me.health * 10 <= (room.snapshot?.config.maxHealth ?? 100) * 3 else { return 0 }
        return 0.35
    }

    private func topBar(_ c: MatchController) -> some View {
        HStack(alignment: .top) {
            Scoreboard(room: room, limit: 3).frame(width: ui(190), alignment: .leading)
            Spacer()
            VStack(spacing: 0) {
                Text(Double(c.secondsLeft).clockText).font(.numeric(28))
                HStack(spacing: ui(8)) {
                    if let s = room.snapshot, s.config.mode.isTeamBased {
                        Text("\(s.alphaScore)").foregroundStyle(Team.alpha.color)
                        Text(":").foregroundStyle(Palette.muted)
                        Text("\(s.bravoScore)").foregroundStyle(Team.bravo.color)
                    } else if room.snapshot?.config.mode == .gunGame {
                        Text("WEAPON \(min(GameMode.ladder.count, (room.localState?.stats.eliminations ?? 0) + 1)) OF \(GameMode.ladder.count)")
                            .foregroundStyle(Palette.amber)
                    } else if room.snapshot?.config.mode == .duel {
                        RoundScore(room: room)
                    } else {
                        Text("\(room.snapshot?.aliveCount ?? 0) IN PLAY").foregroundStyle(Palette.muted)
                    }
                }
                .font(.numeric(15))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: ui(5)) {
                HStack(spacing: ui(8)) {
                    NetworkBadge(quality: room.quality)
                    SkeletonButton().scaleEffect(0.8)
                    HUDButton(icon: .settings, label: "Settings") { openSettings(c) }.scaleEffect(0.8)
                    if !isLinking { HUDButton(icon: .pause, label: "Pause") { room.requestPause() }.scaleEffect(0.8) }
                }
                ForEach(c.feed) { entry in
                    Text("\(entry.shooter)  \(Text(entry.weapon).foregroundStyle(Palette.amber))  \(entry.target)")
                        .font(.label(13, weight: .bold)).lineLimit(1)
                }
            }
            .frame(width: ui(250), alignment: .trailing)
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
                LinkingPanel(room: room, linked: linked) { isConfirmingLeave = true }
            case .countdown:
                VStack(spacing: ui(6)) {
                    Text(snapshot.config.mode == .duel ? "ROUND \(snapshot.round)" : snapshot.config.mode.displayName).font(.display(22)).foregroundStyle(Palette.amber)
                    Text(snapshot.config.mode == .duel ? "Spread out. Keep an eye on the furniture." : snapshot.config.mode.summary).font(.label(15, weight: .bold))
                    Text("\(c.countdown ?? 0)").font(.numeric(96)).contentTransition(.numericText())
                }
                .shadow(color: .black, radius: ui(6)).allowsHitTesting(false)
            case .shopping:
                ShopView(room: room, controller: c)
            case .roundOver(_, let winner):
                RoundBanner(room: room, winner: winner, earned: (room.localState?.cash ?? 0) - c.cashBefore)
            case .paused:
                ModalPanel(title: "MATCH PAUSED") {
                    Scoreboard(room: room, limit: 6)
                    if room.isHost {
                        HStack(spacing: ui(12)) {
                            TacticalButton("END MATCH", role: .danger) { room.endMatch() }
                            TacticalButton("RESUME", icon: .play, role: .primary) { room.resumeMatch() }
                        }
                    } else {
                        Text("The host can resume.").font(.label(15)).foregroundStyle(Palette.muted)
                    }
                    TacticalButton("LEAVE MATCH", role: .quiet) { isConfirmingLeave = true }
                }
            case .active where room.localState?.isAlive == false:
                EliminatedPanel(room: room, controller: c)
            default:
                EmptyView()
            }
        }
    }
}

/// An opponent found by the radar.
private struct RadarMark: View {
    let bearing: Bearing
    let name: String

    private var angle: Double { bearing.screenAngle }

    var body: some View {
        VStack(spacing: ui(2)) {
            Text("\(name) \(bearing.distance.formatted(.number.precision(.fractionLength(0)))) M").font(.label(11, weight: .bold)).lineLimit(1).fixedSize()
            Circle().fill(Palette.damage).frame(width: ui(9), height: ui(9))
        }
        .foregroundStyle(Palette.damage).shadow(color: .black, radius: ui(2))
        .rotationEffect(.radians(-angle))
        .offset(y: ui(-140)).rotationEffect(.radians(angle))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Who did it, when the player is back, and with which weapons.
private struct EliminatedPanel: View {
    let room: RoomSession
    let controller: MatchController

    var body: some View {
        VStack(spacing: ui(8)) {
            HStack(spacing: ui(14)) {
                Text("ELIMINATED").font(.display(30, weight: .black)).foregroundStyle(Palette.damage)
                if let wait = controller.respawnIn { Text("BACK IN \(wait)").font(.numeric(22)) }
            }
            if let by = controller.eliminatedBy {
                HStack(spacing: ui(10)) {
                    Text(by.isOwnFault ? "BY YOUR OWN" : "BY \(by.shooter)").font(.display(18)).lineLimit(1)
                    if let weapon = by.weapon {
                        WeaponThumbnail(id: weapon.id).frame(width: ui(84), height: ui(34))
                    } else {
                        GameIconView(icon: .frag).frame(width: ui(26), height: ui(26))
                    }
                    Text(by.weapon?.name ?? "FRAG").font(.label(15, weight: .bold)).foregroundStyle(Palette.amber)
                }
                .accessibilityElement(children: .combine)
            }
            if controller.respawnIn == nil {
                Text("SPECTATING").font(.display(18)).foregroundStyle(Palette.muted)
                Scoreboard(room: room, limit: 6)
            } else if room.snapshot?.config.mode.usesLoadouts == true, let entry = room.localEntry {
                Rectangle().fill(Palette.line).frame(height: 1)
                WeaponStrip(loadout: Binding(get: { entry.loadout }, set: { controller.chooseNextLoadout($0) }))
            }
        }
        .padding(ui(14)).frame(width: ui(560)).panel(opacity: 0.88)
        .shadow(color: .black, radius: ui(5))
    }
}

/// Shown while the phones work out where they are relative to each other. The camera stays visible.
struct LinkingPanel: View {
    let room: RoomSession
    let linked: [PlayerID]
    let onLeave: () -> Void

    var body: some View {
        VStack(spacing: ui(6)) {
            Text("LINK PHONES").font(.display(20)).foregroundStyle(Palette.amber)
            Text("1. STAND SIDE BY SIDE, NOT FACE TO FACE\n2. AIM AT THE SAME OBJECTS, LIKE A DESK OR BAG\n3. MOVE SLOWLY LEFT AND RIGHT")
                .font(.label(14, weight: .bold))
            HStack(spacing: ui(14)) {
                ForEach((room.snapshot?.players ?? []).filter { !$0.hasForfeited }) { player in
                    let isLinked = linked.contains(player.id)
                    HStack(spacing: ui(5)) {
                        GameIconView(icon: isLinked ? .check : .target).frame(width: ui(13), height: ui(13))
                        Text(player.nickname).font(.label(14, weight: .bold)).lineLimit(1)
                    }
                    .foregroundStyle(isLinked ? Palette.success : Palette.muted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(player.nickname), \(isLinked ? "linked" : "searching")")
                }
            }
            HStack(spacing: ui(10)) {
                TacticalButton("LEAVE", role: .quiet, height: 38) { onLeave() }
                if room.isHost {
                    TacticalButton("SCAN AGAIN", role: .quiet, height: 38) { room.rescan() }
                    TacticalButton("START ANYWAY", role: .standard, height: 38) { room.skipLinking() }
                }
            }
        }
        .padding(ui(10)).frame(width: ui(430)).panel()
        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, ui(4))
    }
}

struct NetworkBadge: View {
    let quality: NetworkQuality

    var body: some View {
        let bars = switch quality { case .excellent: 3; case .good: 2; case .poor: 1; case .lost: 0 }
        HStack(alignment: .bottom, spacing: ui(2)) {
            ForEach(0..<3, id: \.self) { i in
                Rectangle().fill(i < bars ? (bars == 1 ? Palette.amber : Palette.success) : Palette.line).frame(width: ui(4), height: ui(6 + CGFloat(i) * 4))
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
        VStack(alignment: .leading, spacing: ui(4)) {
            ForEach(ranked.prefix(limit)) { player in
                HStack(spacing: ui(7)) {
                    Rectangle().fill(isTeamMode ? player.team.color : player.accent.color).frame(width: ui(3), height: ui(16))
                    Text(player.nickname).font(.label(14, weight: player.id == room.playerID ? .heavy : .semibold)).lineLimit(1)
                    if !player.isConnected { Text("OFFLINE").font(.label(10)).foregroundStyle(Palette.amber) }
                    Spacer(minLength: 4)
                    Text("\(player.health)").font(.numeric(12)).foregroundStyle(Palette.muted)
                    Text("\(isDuel ? player.roundWins : player.stats.eliminations)").font(.numeric(16)).frame(width: ui(24), alignment: .trailing)
                }
                .opacity(player.isAlive ? 1 : 0.45)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var isDuel: Bool { room.snapshot?.config.mode == .duel }
    private var isTeamMode: Bool { room.snapshot?.config.mode.isTeamBased == true }

    private var ranked: [PlayerState] {
        let players = (room.snapshot?.players ?? []).filter { !$0.hasForfeited }
        if isDuel { return players.sorted { ($0.roundWins, Int($1.id.rawValue)) > ($1.roundWins, Int($0.id.rawValue)) } }
        return players.sorted {
            ($0.stats.eliminations, -$0.stats.deaths, Int($1.id.rawValue)) > ($1.stats.eliminations, -$1.stats.deaths, Int($0.id.rawValue))
        }
    }
}
