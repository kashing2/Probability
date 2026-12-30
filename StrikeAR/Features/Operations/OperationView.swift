import StrikeCore
import SwiftUI

/// Survival and missions in the scanned room, alone or with a team.
struct OperationView: View {
    let config: OperationConfig
    var room: RoomSession?
    let onLeave: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: OperationController?
    @State private var showsSettings = false
    @State private var isConfirmingLeave = false

    var body: some View {
        ZStack {
            if let controller { content(controller) } else { Palette.obsidian.ignoresSafeArea() }
            if showsSettings { SettingsView(onClose: { showsSettings = false }) }
        }
        .task {
            guard controller == nil else { return }
            let new = OperationController(app: app, config: config, room: room)
            controller = new
            await new.load()
        }
        .onDisappear { controller?.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { controller?.pause() }
            if phase == .inactive { room?.requestPause() }
        }
        .onChange(of: app.performance.thermal) { controller?.applySettings() }
        .onChange(of: app.settings) { controller?.applySettings() }
        .alert("Leave the operation?", isPresented: $isConfirmingLeave) {
            Button("Leave", role: .destructive, action: onLeave)
            Button("Cancel", role: .cancel) {}
        } message: { Text(room?.isHost == true ? "You are the host, so the room closes for everyone." : "You cannot rejoin this operation.") }
    }

    // MARK: Layers

    @ViewBuilder
    private func content(_ c: OperationController) -> some View {
        let d = c.display
        SightView(scene: c.scene, weapon: c.weapon, settings: app.settings, isActive: c.isFiring) {
            ForEach(d.marks.indices, id: \.self) { i in
                Rectangle().strokeBorder(Palette.damage, lineWidth: ui(1.5)).frame(width: ui(42), height: ui(42)).rotationEffect(.degrees(45)).position(d.marks[i])
            }
        }
        if c.phase == .running { atmosphere(c, d) }
        if c.phase == .running {
            Group {
                ForEach(d.condition == .up ? RaidDisplay.Threat.merged(d.threats) : []) { ThreatView(bearing: $0.bearing, isWindingUp: $0.isWindingUp) }
                ForEach(c.hurtFrom.indices, id: \.self) { DamageDirectionView(bearing: c.hurtFrom[$0].bearing, strength: c.hurtFrom[$0].strength) }
                ForEach(Array(c.fragWarnings.enumerated()), id: \.offset) { FragWarning(bearing: $0.element) }
                HitMarkerView(feedback: c.feedback, count: c.feedbackCount)
            }
            .ignoresSafeArea()
            hud(c, d).hidden(behind: c.radar)
            controls(c, d).hidden(behind: c.radar)
            RadarCorner(unit: c.radar).hidden(behind: c.radar)
        }
        if c.phase == .scanning || c.phase == .loading { ScanView(c: c, canBegin: isMatchActive, onLeave: { room == nil ? onLeave() : (isConfirmingLeave = true) }) }
        if app.showsDebugOverlay {
            DiagnosticsPanel(status: c.scene.status, thermal: app.performance.thermal, room: room).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, ui(20))
        }
        if c.radar.isExpanded, c.phase == .running { RadarMapView(unit: c.radar, status: c.scene.status, canMark: true) }
        SafetyBanner(status: c.scene.status)
        panels(c)
        if let room { roomState(room) }
    }

    /// Fear comes from what cannot be seen, but people still have to see their furniture.
    @ViewBuilder
    private func atmosphere(_ c: OperationController, _ d: OperationDisplay) -> some View {
        Group {
            if c.config.mode.isSurvival {
                Rectangle().fill(RadialGradient(colors: [.clear, Color(hex: 0x120606).opacity(0.62)], center: .center, startRadius: ui(170), endRadius: ui(540)))
            }
            Rectangle().fill(RadialGradient(colors: [Palette.obsidian.opacity(0.05), Palette.obsidian.opacity(0.5), Palette.obsidian.opacity(0.86)], center: .center, startRadius: ui(60), endRadius: ui(330)))
                .opacity(d.isDark ? 1 : 0).animation(.easeInOut(duration: 0.5), value: d.isDark)
            if d.isPoisoned { Rectangle().fill(RadialGradient(colors: [.clear, Color(hex: 0x5BBF2A).opacity(0.5)], center: .center, startRadius: ui(120), endRadius: ui(480))) }
            if d.hasShield { Rectangle().strokeBorder(Palette.friendly.opacity(0.55), lineWidth: ui(7)).blur(radius: ui(6)) }
            if d.stimulant != nil { Rectangle().strokeBorder(Color(hex: 0xA98BFF).opacity(0.6), lineWidth: ui(7)).blur(radius: ui(6)) }
            if d.condition != .up { Rectangle().fill(Palette.damage.opacity(0.22)) }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        DamageVignette(intensity: max(app.settings.reducedFlash ? c.damageFlash * 0.4 : c.damageFlash, d.health * 10 < d.maximumHealth * 3 ? 0.4 : 0))
    }

    // MARK: HUD

    private func hud(_ c: OperationController, _ d: OperationDisplay) -> some View {
        VStack(spacing: ui(6)) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(2)) {
                    Text("\(d.score)").font(.numeric(24)).contentTransition(.numericText()).accessibilityIdentifier("SCORE")
                    CoinLabel(coins: d.coins, size: 14)
                }
                .frame(width: ui(210), alignment: .leading)
                Spacer()
                VStack(spacing: ui(4)) {
                    if let boss = d.boss { bossBar(boss) } else if let mission = d.mission { missionLabel(mission) } else { waveLabel(d) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: ui(4)) {
                    HStack(spacing: ui(8)) {
                        if RuntimeEnvironment.isUITest, c.isHost { Button("SKIP") { c.skip() }.accessibilityIdentifier("SKIP WAVE") }
                        if let room { NetworkBadge(quality: room.quality) }
                        HUDButton(icon: .settings, label: "Settings") {
                            c.pause()
                            showsSettings = true
                        }
                        .scaleEffect(0.8)
                        HUDButton(icon: .pause, label: "Pause") { room == nil ? c.pause() : room?.requestPause() }.scaleEffect(0.8)
                    }
                    ForEach(d.mates) { mate($0) }
                }
                .frame(width: ui(210), alignment: .trailing)
            }
            if c.scene.isSimulatedWorld { SimulationBadge() }
            // The upgrade cards sit here.
            if d.condition == .up, !d.offer.isEmpty { Color.clear.frame(height: ui(60)) }
            warnings(c)
            if let news = c.announcement {
                VStack(spacing: ui(1)) {
                    Text(news.title).font(.display(27, weight: .black)).foregroundStyle(Palette.amber).multilineTextAlignment(.center)
                    if let detail = news.detail { Text(detail).font(.label(15, weight: .bold)).multilineTextAlignment(.center) }
                }
                .id(news.title).transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.4)), removal: .opacity)).accessibilityAddTraits(.updatesFrequently)
            } else if let hint = c.hint {
                Text("\(Text(hint.name).foregroundStyle(Palette.amber))  \(hint.text)").font(.label(15, weight: .bold))
                    .padding(.horizontal, ui(12)).padding(.vertical, ui(5)).background(Palette.obsidian.opacity(0.55)).transition(.opacity)
            }
            Spacer()
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: ui(4)) {
                    HStack(spacing: ui(5)) {
                        ForEach(c.boons.indices, id: \.self) { i in
                            HStack(spacing: ui(2)) {
                                GameIconView(icon: c.boons[i].boon.icon).frame(width: ui(13), height: ui(13))
                                Text("\(c.boons[i].level)").font(.numeric(12))
                            }
                            .foregroundStyle(Palette.friendly).accessibilityElement(children: .ignore).accessibilityLabel("\(c.boons[i].boon.name), level \(c.boons[i].level)")
                        }
                    }
                    HealthBar(health: d.health, maximum: d.maximumHealth, shield: d.shield)
                    AmmoView(display: c.weapon.display)
                }
                Spacer()
            }
        }
        .animation(app.settings.reducedMotion ? nil : .snap, value: c.announcement?.title)
        .animation(.easeOut(duration: 0.2), value: c.hint?.name)
        .padding(.horizontal, ui(20)).padding(.vertical, ui(10))
        .shadow(color: .black.opacity(0.6), radius: ui(2))
    }

    @ViewBuilder
    private func warnings(_ c: OperationController) -> some View {
        if c.isLost {
            WarningBanner(message: room == nil ? "PAUSED: THE PHONE LOST ITS PLACE. HOLD IT STILL AND LOOK AROUND SLOWLY." : "YOUR PHONE LOST ITS PLACE. NOTHING ATTACKS YOU UNTIL IT IS BACK.", showsSettings: c.scene.status.warning == .permissionDenied)
        } else if let warning = c.scene.status.warning {
            WarningBanner(message: warning.message)
        }
        if c.scene.status.cannotReadSpace {
            WarningBanner(message: "PHONES CANNOT SHARE POSITIONS. UPDATE THEM ALL TO THE SAME iOS VERSION.")
        } else if !c.isAligned {
            WarningBanner(message: "FINDING THE HOST'S PHONE: BOTH LOOK AT THE SAME AREA.")
        } else if !c.unlinked.isEmpty {
            WarningBanner(message: "CANNOT LOCATE \(c.unlinked.joined(separator: ", ")). BOTH LOOK AT THE SAME AREA.")
        }
    }

    private func waveLabel(_ d: OperationDisplay) -> some View {
        VStack(spacing: 0) {
            Text(d.wave == 0 ? "GET READY" : "WAVE \(d.wave)").font(.display(24)).accessibilityIdentifier("WAVE").pops(d.wave, by: 0.4)
            if let left = d.breather { Text("NEXT IN \(left)").font(.numeric(15)).foregroundStyle(Palette.success) } else if d.wave > 0 {
                Text("\(d.remaining) LEFT").font(.numeric(15)).contentTransition(.numericText()).foregroundStyle(Palette.muted)
            }
        }
    }

    private func missionLabel(_ m: OperationDisplay.Mission) -> some View {
        VStack(spacing: ui(2)) {
            HStack(spacing: ui(8)) {
                Text(m.title).font(.display(20)).lineLimit(1).minimumScaleFactor(0.6).accessibilityIdentifier("MISSION")
                if m.stageCount > 1 { Text("\(m.stage)/\(m.stageCount)").font(.numeric(15)).foregroundStyle(Palette.muted) }
            }
            HStack(spacing: ui(9)) {
                if m.total > 0 { Text("\(m.done) OF \(m.total) DONE").foregroundStyle(m.done == m.total ? Palette.success : Palette.warmWhite) }
                if let left = m.secondsLeft { Text(Double(left).clockText).foregroundStyle(left < 20 ? Palette.damage : Palette.amber) }
                let isUnseen = m.isSilent && !m.isNoticed
                Text(m.isAlarmed ? "ALARM" : isUnseen ? "UNDETECTED" : m.isSilent ? "NOTICED" : "SEARCHING").foregroundStyle(m.isAlarmed ? Palette.damage : isUnseen ? Palette.success : Palette.amber)
            }
            .font(.numeric(14))
            if let progress = m.progress {
                ZStack(alignment: .leading) {
                    Rectangle().fill(Palette.obsidian.opacity(0.65))
                    Rectangle().fill(Palette.success).frame(width: ui(200 * progress))
                }
                .frame(width: ui(200), height: ui(7)).accessibilityLabel("Progress").accessibilityValue("\(Int(progress * 100)) percent")
            }
        }
        .frame(maxWidth: ui(380))
    }

    private func bossBar(_ boss: OperationDisplay.Boss) -> some View {
        VStack(spacing: ui(4)) {
            Text(boss.name).font(.display(20, weight: .black))
            TrailBar(fraction: boss.fraction, tint: Palette.damage).frame(width: ui(300), height: ui(9))
        }
        .entrance(0, y: -24).accessibilityElement(children: .ignore).accessibilityLabel("\(boss.name), \(Int(boss.fraction * 100)) percent").accessibilityIdentifier("BOSS")
    }

    private func mate(_ m: OperationDisplay.Mate) -> some View {
        HStack(spacing: ui(6)) {
            if m.isLost { Image(systemName: "location.slash.fill").font(.system(size: ui(10))).foregroundStyle(Palette.amber) }
            Text(m.name).font(.label(13, weight: .bold)).lineLimit(1)
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.obsidian.opacity(0.6))
                Rectangle().fill(m.condition == .down ? Palette.amber : Palette.friendly).frame(width: ui(54 * (m.condition == .down ? m.revival : m.fraction)))
            }
            .frame(width: ui(54), height: ui(6))
            Text(m.condition == .up ? "\(m.distance) M" : m.condition == .down ? "DOWN" : "OUT").font(.numeric(12)).foregroundStyle(m.condition == .up ? Palette.muted : Palette.damage).frame(width: ui(34), alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Controls

    @ViewBuilder
    private func controls(_ c: OperationController, _ d: OperationDisplay) -> some View {
        if d.condition == .up {
            GadgetControl(gadget: c.gadget, count: c.gadgets, settings: app.settings, onPress: c.beginThrow, onRelease: c.endThrow)
            CombatControls(weapon: c.weapon, settings: app.settings) { SkillButton(skill: c.skill, charge: d.charge, active: d.skillLeft, action: c.useSkill) }
            VStack(spacing: ui(8)) {
                Spacer()
                if let action = d.interaction { InteractionButton(action: action, onHold: c.hold) }
            }
            .padding(.bottom, ui(14))
            if !d.offer.isEmpty {
                // Below the wave, clear of ammunition and triggers.
                boonChoice(c, d.offer).frame(maxHeight: .infinity, alignment: .top).padding(.top, ui(92))
            }
            if room != nil || !c.config.mode.isSurvival {
                HUDButton(icon: .target, label: "Mark", action: c.markTarget).scaleEffect(0.8).opacity(app.settings.hud.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: app.settings.leftHanded ? .topLeading : .topTrailing).padding(.top, ui(124)).padding(.horizontal, ui(104))
            }
        } else {
            DownPanel(display: d, isAlone: room == nil)
        }
    }

    /// The game goes on, so the cards stay out of the way.
    private func boonChoice(_ c: OperationController, _ offered: [Boon]) -> some View {
        HStack(spacing: ui(8)) {
            ForEach(Array(offered.enumerated()), id: \.element) { index, boon in
                Button { c.choose(boon) } label: {
                    HStack(spacing: ui(8)) {
                        GameIconView(icon: boon.icon).frame(width: ui(22), height: ui(22)).foregroundStyle(Palette.friendly)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(boon.name).font(.display(14)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(boon.summary).font(.label(11, weight: .medium)).foregroundStyle(Palette.muted).lineLimit(2).multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.horizontal, ui(9)).frame(width: ui(150), height: ui(54), alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(TacticalButtonStyle(role: .standard)).accessibilityLabel("\(boon.name), \(boon.summary)").accessibilityIdentifier("BOON").entrance(index, y: -26)
            }
        }
    }

    // MARK: Panels

    private var isMatchActive: Bool { room?.snapshot?.phase.isActive ?? true }

    @ViewBuilder
    private func panels(_ c: OperationController) -> some View {
        switch c.phase {
        case .running, .scanning: EmptyView()
        case .loading: ModalPanel(title: "PREPARING") { ProgressView().tint(Palette.amber) }
        case .paused:
            ModalPanel(title: "PAUSED") {
                HStack(spacing: ui(12)) {
                    TacticalButton("END OPERATION", role: .danger) { c.surrender() }
                    TacticalButton("SETTINGS", icon: .settings) { showsSettings = true }
                    TacticalButton("RESUME", icon: .play, role: .primary) { c.resume() }
                }
            }
        case .finished(let outcome): results(c, outcome)
        }
    }

    private func results(_ c: OperationController, _ outcome: OperationOutcome) -> some View {
        let r = outcome.result, isSurvival = r.config.mode.isSurvival
        return ZStack {
            Palette.obsidian.opacity(0.72).ignoresSafeArea()
            VStack(spacing: ui(12)) {
                HStack(spacing: ui(14)) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(isSurvival ? "WAVE \(r.wavesCleared) SURVIVED" : r.isCleared ? "MISSION COMPLETE" : "MISSION FAILED").font(.display(30, weight: .black)).foregroundStyle(r.isCleared || isSurvival ? Palette.amber : Palette.warmWhite)
                        Text(outcome.defeat?.text ?? r.config.mode.name).font(.label(13, weight: .bold)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    if outcome.isBest { Text("NEW BEST").font(.display(18)).foregroundStyle(Palette.success) }
                    CountingText(value: r.score).font(.numeric(30)).accessibilityIdentifier("FINAL SCORE")
                }
                HStack(alignment: .top, spacing: ui(26)) {
                    VStack(spacing: ui(5)) {
                        StatRow(label: isSurvival ? "WAVES" : "STAGES", value: "\(r.wavesCleared)")
                        StatRow(label: isSurvival ? "INFECTED" : "HOSTILES", value: "\(r.kills)")
                        StatRow(label: "ACCURACY", value: r.accuracy.formatted(.percent.precision(.fractionLength(0))))
                    }
                    VStack(spacing: ui(5)) {
                        if room == nil { StatRow(label: "DIFFICULTY", value: r.config.difficulty.name) } else { StatRow(label: "TEAMMATES REVIVED", value: "\(r.revives)") }
                        StatRow(label: "TIME", value: r.duration.clockText)
                        if isSurvival { StatRow(label: "LONGEST RUN", value: "WAVE \(app.progress.bestWave)") } else { StatRow(label: "UNDETECTED", value: r.isSilent ? "YES" : "NO") }
                    }
                }
                HStack(spacing: ui(18)) {
                    LevelBadge(level: outcome.after)
                    VStack(alignment: .trailing, spacing: ui(2)) {
                        if room?.isSimulation == true { Text("BOTS: NO REWARD").font(.label(13, weight: .bold)).foregroundStyle(Palette.muted) } else {
                            HStack(spacing: ui(5)) {
                                Text("+").font(.numeric(24)).foregroundStyle(Palette.amber)
                                CoinLabel(coins: r.coins, size: 24)
                            }
                            CountingText(value: outcome.after.experience - outcome.before.experience, prefix: "+", suffix: " XP").font(.numeric(15)).foregroundStyle(Palette.muted)
                        }
                    }
                }
                HStack(spacing: ui(12)) {
                    if let room {
                        if room.isHost {
                            TacticalButton("LOBBY", role: .quiet) {
                                room.endMatch()
                                room.returnToLobby()
                            }
                            TacticalButton("RUN AGAIN", icon: .reload, role: .primary) { c.begin() }
                        } else {
                            TacticalButton("LEAVE ROOM", role: .quiet) { isConfirmingLeave = true }
                            Text("The host decides what comes next.").font(.label(14, weight: .medium)).foregroundStyle(Palette.muted)
                        }
                    } else {
                        TacticalButton("RAIDS", role: .quiet, action: onLeave)
                        TacticalButton("RUN AGAIN", icon: .reload, role: .primary) { c.begin() }
                    }
                }
            }
            .padding(ui(22)).frame(maxWidth: ui(600)).panel(opacity: 0.94, cut: 16).entrance(0, y: 26)
        }
    }

    @ViewBuilder
    private func roomState(_ room: RoomSession) -> some View {
        if room.status == .reconnecting {
            ModalPanel(title: "RECONNECTING") {
                ProgressView().tint(Palette.amber)
                TacticalButton("LEAVE", role: .danger, action: onLeave)
            }
        } else if let snapshot = room.snapshot {
            switch snapshot.phase {
            case .linking(let linked): LinkingPanel(room: room, linked: linked) { isConfirmingLeave = true }
            case .paused:
                ModalPanel(title: "OPERATION PAUSED") {
                    if room.isHost {
                        HStack(spacing: ui(12)) {
                            TacticalButton("BACK TO LOBBY", role: .danger) {
                                room.endMatch()
                                room.returnToLobby()
                            }
                            TacticalButton("RESUME", icon: .play, role: .primary) { room.resumeMatch() }
                        }
                    } else { Text("The host can resume.").font(.label(15)).foregroundStyle(Palette.muted) }
                    TacticalButton("LEAVE ROOM", role: .quiet) { isConfirmingLeave = true }
                }
            default: EmptyView()
            }
        }
    }
}

// MARK: - Scanning

/// Walking through the room before it starts. The camera stays visible, with the plan painted on the floor.
private struct ScanView: View {
    let c: OperationController
    let canBegin: Bool
    let onLeave: () -> Void
    @Environment(AppModel.self) private var app
    @State private var showsRooms = false

    var body: some View {
        let s = c.scanned
        VStack(spacing: ui(8)) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(1)) {
                    Text(c.config.mode.name).font(.display(24, weight: .black)).foregroundStyle(Palette.amber)
                    Text(c.isHost ? "SCAN YOUR ROOM" : "THE HOST SCANS THE ROOM").font(.display(17))
                }
                Spacer()
                if c.isHost {
                    if c.room == nil {
                        TacticalButton("SAVED ROOMS \(c.savedSpaces.count)", role: .quiet, height: 40) { showsRooms.toggle() }.frame(width: ui(170))
                        TacticalButton(c.isSaving ? "SAVING" : "SAVE ROOM", role: .quiet, height: 40) { c.saveSpace() }.frame(width: ui(130)).disabled(!s.isEnough || c.isSaving || s.isOpenField)
                    }
                    TacticalButton("SCAN AGAIN", icon: .reload, role: .quiet, height: 40) { c.scanAgain() }.frame(width: ui(150))
                }
                TacticalButton("LEAVE", role: .quiet, height: 40, action: onLeave).frame(width: ui(100))
            }
            if c.scene.isSimulatedWorld { SimulationBadge() }
            if let warning = c.scene.status.warning { WarningBanner(message: warning.message, showsSettings: warning == .permissionDenied) }
            if let note = c.scanNote { Text(note).font(.display(20)).foregroundStyle(Palette.amber).shadow(color: .black, radius: ui(3)).transition(.opacity) }
            Spacer()
            if showsRooms { rooms }
            HStack(alignment: .bottom, spacing: ui(12)) {
                RadarDial(unit: c.radar, size: 104).allowsHitTesting(false)
                VStack(alignment: .leading, spacing: ui(8)) {
                    HStack(spacing: ui(16)) {
                        figure("\(s.area.formatted(.number.precision(.fractionLength(s.area < 10 ? 1 : 0)))) M²", "FLOOR", isGood: s.isEnough)
                        figure("\(s.rooms)", "ROOMS")
                        figure("\(s.doors)", "DOORS")
                        figure("\(s.windows)", "WINDOWS")
                    }
                    Text(advice(s)).font(.label(13, weight: .bold)).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
                    if c.isHost {
                        HStack(spacing: ui(8)) {
                            TacticalButton("MARK DOOR", role: .standard, height: 40) { c.markEntry(.door) }
                            TacticalButton("MARK WINDOW", role: .standard, height: 40) { c.markEntry(.window) }
                            TacticalButton("FLOOR −", role: .quiet, height: 40) { c.adjustFloor(by: -0.05) }.frame(width: ui(88))
                            TacticalButton("FLOOR +", role: .quiet, height: 40) { c.adjustFloor(by: 0.05) }.frame(width: ui(88))
                        }
                    }
                }
                if c.isHost {
                    VStack(spacing: ui(8)) {
                        TacticalButton("OPEN FIELD", role: .quiet, height: 40) { c.useOpenField() }
                        TacticalButton("BEGIN", icon: .play, role: .primary, height: 52) { c.begin() }.disabled(!s.isEnough || !canBegin || c.isLost || c.phase == .loading)
                    }
                    .frame(width: ui(150))
                }
            }
            .padding(ui(12)).panel(opacity: 0.86)
        }
        .animation(.snap, value: c.scanNote)
        .animation(.settle, value: showsRooms)
        .padding(.horizontal, ui(20)).padding(.vertical, ui(10))
        .shadow(color: .black.opacity(0.5), radius: ui(2))
    }

    private func advice(_ s: ScanDisplay) -> String {
        if !c.isHost { return s.area > 0 ? "This is the room as the host sees it. Stay close and get ready." : "Walk along with the host. The game starts when the room is ready." }
        if s.isOpenField { return "An empty field of eight metres. Keep it free of furniture: this plan knows of no walls." }
        if !s.isEnough { return s.usesMesh ? "Walk slowly and point at floor, walls and furniture. The orange parts are what the game has understood." : "Point at the floor and sweep slowly along the walls. Without LiDAR the phone finds large flat surfaces only, so mark doors yourself." }
        if s.doors + s.windows == 0 { return "Good. Mark doors and windows: that is where they come in. Walk into the next room to add it." }
        return "Ready. Keep walking to add more rooms, or begin."
    }

    private func figure(_ value: String, _ name: String, isGood: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.numeric(20)).foregroundStyle(isGood ? Palette.success : Palette.warmWhite).contentTransition(.numericText()).lineLimit(1).fixedSize()
            Text(name).font(.label(11, weight: .bold)).foregroundStyle(Palette.muted).lineLimit(1).fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private var rooms: some View {
        VStack(spacing: ui(6)) {
            if c.savedSpaces.isEmpty { Text("Scan a room and tap SAVE ROOM to keep it. Rooms stay on this phone.").font(.label(14, weight: .medium)).foregroundStyle(Palette.muted) }
            ForEach(c.savedSpaces) { entry in
                HStack(spacing: ui(10)) {
                    Text("\(Int(entry.area.rounded())) M²").font(.numeric(18))
                    Text(entry.savedAt.formatted(date: .abbreviated, time: .shortened)).font(.label(14)).foregroundStyle(Palette.muted)
                    Spacer()
                    TacticalButton("LOAD", role: .standard, height: 36) {
                        showsRooms = false
                        c.restore(entry)
                    }
                    .frame(width: ui(100))
                    TacticalButton("DELETE", role: .danger, height: 36) { c.deleteSpace(entry) }.frame(width: ui(100))
                }
            }
        }
        .padding(ui(12)).frame(maxWidth: ui(560)).panel(opacity: 0.92)
    }
}

// MARK: - Parts

/// Has to be held, so nobody does it by accident.
private struct InteractionButton: View {
    let action: Interaction
    let onHold: (Bool) -> Void
    @State private var isPressed = false

    var body: some View {
        ZStack(alignment: .leading) {
            ChamferedRectangle(cut: ui(10)).fill(Palette.gunmetal.opacity(0.85))
            GeometryReader { proxy in Rectangle().fill(Palette.amber.opacity(0.75)).frame(width: proxy.size.width * action.progress) }.clipShape(ChamferedRectangle(cut: ui(10)))
            ChamferedRectangle(cut: ui(10)).strokeBorder(Palette.amber, lineWidth: ui(2))
            VStack(spacing: 0) {
                Text(action.title).font(.display(18, weight: .black)).lineLimit(1).minimumScaleFactor(0.7)
                Text("HOLD").font(.label(11, weight: .bold)).foregroundStyle(Palette.muted)
            }
            .frame(maxWidth: .infinity).padding(.horizontal, ui(12))
        }
        .frame(width: ui(200), height: ui(52)).scaleEffect(isPressed ? 0.96 : 1).animation(.snap, value: isPressed)
        .overlay {
            PressArea(label: "Interact") {
                isPressed = true
                onHold(true)
            } onRelease: {
                isPressed = false
                onHold(false)
            }
            .padding(ui(-10))
        }
    }
}

private struct DownPanel: View {
    let display: OperationDisplay
    let isAlone: Bool

    var body: some View {
        VStack(spacing: ui(8)) {
            Text(display.condition == .down ? "YOU ARE DOWN" : "YOU ARE OUT").font(.display(32, weight: .black)).foregroundStyle(Palette.damage)
            if display.condition == .down {
                Text(isAlone ? "GETTING UP IN \(display.secondsDown)" : display.revival > 0 ? "SOMEONE IS HELPING YOU" : "HELP HAS \(display.secondsDown) SECONDS TO REACH YOU").font(.display(18))
                if !isAlone {
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Palette.obsidian.opacity(0.7))
                        Rectangle().fill(Palette.success).frame(width: ui(240 * display.revival))
                    }
                    .frame(width: ui(240), height: ui(9))
                }
            } else {
                Text("You are back as soon as the team gets through this part.").font(.label(16, weight: .bold))
            }
        }
        .shadow(color: .black, radius: ui(4)).offset(y: ui(40)).accessibilityElement(children: .combine)
    }
}

/// The dial in its place: on the side without the trigger.
struct RadarCorner: View {
    let unit: RadarUnit
    var top: CGFloat = 62
    @Environment(AppModel.self) private var app

    var body: some View {
        RadarDial(unit: unit, size: 94).opacity(max(0.7, app.settings.hud.opacity))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: app.settings.leftHanded ? .topTrailing : .topLeading)
            .padding(.top, ui(top)).padding(.horizontal, ui(18))
    }
}
