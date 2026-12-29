import StrikeCore
import SwiftUI
import UIKit

/// Choosing a raid, then playing it.
struct RaidView: View {
    @Environment(AppModel.self) private var app
    @State private var controller: RaidController?
    @State private var map = RaidMap.scrapyard
    @State private var difficulty = RaidDifficulty.normal

    var body: some View {
        ZStack {
            if let controller {
                RaidPlayView(c: controller) {
                    controller.stop()
                    self.controller = nil
                }
            } else {
                RaidSetup(map: $map, difficulty: $difficulty) { controller = RaidController(app: app, map: map, difficulty: difficulty) }
            }
        }
        .onDisappear { controller?.stop() }
    }
}

struct MonsterPortrait: View {
    let kind: MonsterKind

    /// Plain files, like the weapon pictures.
    static func picture(_ kind: MonsterKind) -> UIImage? { UIImage(named: "monster_\(kind.rawValue)") }

    var body: some View {
        if let picture = Self.picture(kind) { Image(uiImage: picture).resizable().scaledToFit().accessibilityHidden(true) }
    }
}

private struct RaidSetup: View {
    @Binding var map: RaidMap
    @Binding var difficulty: RaidDifficulty
    let onStart: () -> Void
    @Environment(AppModel.self) private var app
    @State private var showsArmory = false

    var body: some View {
        ZStack {
            ScreenScaffold(title: "RAID", onBack: { app.route = .menu }) {
                CoinLabel(coins: app.progress.coins)
            } content: {
                HStack(alignment: .top, spacing: ui(14)) {
                    HStack(spacing: ui(10)) {
                        ForEach(Array(RaidMap.allCases.enumerated()), id: \.element) { index, map in card(map).entrance(index, y: 22) }
                    }
                    VStack(alignment: .leading, spacing: ui(8)) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: ui(8)) {
                                Text("DIFFICULTY").font(.label(12)).foregroundStyle(Palette.muted)
                                SegmentPicker(options: RaidDifficulty.allCases.map { ($0, $0.name) }, selection: $difficulty)
                                Text(note).font(.label(12, weight: .medium)).foregroundStyle(Palette.muted)
                                    .fixedSize(horizontal: false, vertical: true)
                                equipment
                            }
                        }
                        .scrollIndicators(.hidden)
                        TacticalButton("START RAID", icon: .raid, role: .primary, height: 52, action: onStart)
                    }
                    .padding(ui(14)).frame(width: ui(300)).frame(maxHeight: .infinity).panel().entrance(3, x: 26)
                }
            }
            if showsArmory {
                ArmoryView(loadout: Binding(get: { app.profile.loadout }, set: { app.choose($0) }), isForRaid: true) { showsArmory = false }
            }
        }
    }

    private var note: String {
        switch difficulty {
        case .normal: "One second wind. You can play it standing on the spot."
        case .hard: "Tougher enemies and golden elites. Pays 50% more."
        case .nightmare: "No second wind. Pays double."
        }
    }

    private var equipment: some View {
        let loadout = app.profile.loadout
        return Button {
            app.audio.play(.menuTap)
            showsArmory = true
        } label: {
            HStack(spacing: ui(8)) {
                VStack(alignment: .leading, spacing: ui(1)) {
                    ForEach(loadout.weapons, id: \.self) { Text(WeaponCatalog.standard[$0].name).font(.display(16)).lineLimit(1) }
                    HStack(spacing: ui(5)) {
                        GameIconView(icon: loadout.skill.icon).frame(width: ui(13), height: ui(13))
                        Text(loadout.skill.name).font(.label(12, weight: .bold)).lineLimit(1)
                    }
                    .foregroundStyle(Palette.friendly)
                }
                Spacer(minLength: 0)
                WeaponThumbnail(id: loadout.primary).frame(width: ui(110), height: ui(44))
            }
            .padding(.horizontal, ui(12)).padding(.vertical, ui(7)).frame(maxWidth: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: .standard))
        .accessibilityLabel("Change loadout").accessibilityIdentifier("RAID LOADOUT")
    }

    private func card(_ m: RaidMap) -> some View {
        let isSelected = m == map
        return Button {
            app.audio.play(.menuTap)
            map = m
        } label: {
            VStack(alignment: .leading, spacing: ui(5)) {
                ZStack {
                    RadialGradient(colors: [m.tint.opacity(isSelected ? 0.5 : 0.22), .clear], center: .center, startRadius: 0, endRadius: ui(100))
                    if m == .endless {
                        HStack(spacing: ui(-34)) {
                            MonsterPortrait(kind: .broodmother)
                            MonsterPortrait(kind: .warden)
                        }
                    } else {
                        MonsterPortrait(kind: m.boss).padding(ui(4))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(m.name).font(.display(19)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(isSelected ? Palette.amber : Palette.warmWhite)
                Text(m.summary).font(.label(12, weight: .medium)).foregroundStyle(Palette.muted).lineLimit(4).minimumScaleFactor(0.85)
                    .multilineTextAlignment(.leading).frame(minHeight: ui(48), alignment: .topLeading)
                Text(app.progress.bestScore(m, difficulty).map { "BEST \($0)" } ?? "NOT PLAYED YET").font(.label(12, weight: .bold))
                    .foregroundStyle(Palette.muted)
            }
            .padding(ui(12)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).contentShape(Rectangle())
            .background(ChamferedRectangle(cut: ui(12)).fill(Palette.gunmetal.opacity(isSelected ? 0.95 : 0.6)))
            .overlay(ChamferedRectangle(cut: ui(12)).strokeBorder(isSelected ? Palette.amber : Palette.line, lineWidth: isSelected ? 2 : 1))
            .scaleEffect(isSelected || app.settings.reducedMotion ? 1 : 0.97)
            .animation(.snap, value: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(m.name). \(m.summary)").accessibilityIdentifier(m.name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private extension RaidMap {
    var tint: Color {
        switch self {
        case .scrapyard: Color(hex: 0xFF6B2B)
        case .hive: Color(hex: 0x73E03C)
        case .endless: Color(hex: 0x9A5CFF)
        }
    }
}

struct CoinLabel: View {
    let coins: Int
    var size: CGFloat = 20

    var body: some View {
        HStack(spacing: ui(5)) {
            GameIconView(icon: .coin).frame(width: ui(size * 0.85), height: ui(size * 0.85))
            Text("\(coins)").font(.numeric(size)).contentTransition(.numericText()).animation(.easeOut(duration: 0.3), value: coins)
        }
        .foregroundStyle(Palette.amber)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(coins) coins").accessibilityIdentifier("COINS")
    }
}

private struct RaidPlayView: View {
    let c: RaidController
    let onLeave: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsSettings = false

    var body: some View {
        ZStack {
            content
            if showsSettings { SettingsView(onClose: { showsSettings = false }) }
        }
        .task { await c.load() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { c.pause() } }
        .onChange(of: app.performance.thermal) { c.applySettings() }
        .onChange(of: app.settings) { c.applySettings() }
    }

    @ViewBuilder
    private var content: some View {
        let d = c.display
        SightView(scene: c.scene, weapon: c.weapon, settings: app.settings, isActive: c.isFiring) {
            ForEach(d.marks.indices, id: \.self) { i in
                Rectangle().strokeBorder(Palette.damage, lineWidth: ui(1.5)).frame(width: ui(46), height: ui(46)).rotationEffect(.degrees(45))
                    .position(d.marks[i])
            }
        }
        if d.shield > 0 {
            Rectangle().strokeBorder(Palette.friendly.opacity(0.55), lineWidth: ui(7)).blur(radius: ui(6)).ignoresSafeArea().allowsHitTesting(false)
        }
        DamageVignette(intensity: max(app.settings.reducedFlash ? c.damageFlash * 0.4 : c.damageFlash,
                                      d.health > 0 && d.health * 10 < d.maximumHealth * 3 ? 0.35 : 0))
        Group {
            ForEach(d.threats) { ThreatView(threat: $0) }
            ForEach(c.hurtFrom.indices, id: \.self) { DamageDirectionView(angle: c.hurtFrom[$0].angle, strength: c.hurtFrom[$0].strength) }
            HitMarkerView(feedback: c.feedback, count: c.feedbackCount)
        }
        .ignoresSafeArea()
        hud(d)
        if c.phase == .running {
            CombatControls(weapon: c.weapon, settings: app.settings) {
                SkillButton(skill: c.skill, charge: d.charge, active: d.skillLeft, action: c.useSkill)
            }
        }
        if app.showsDebugOverlay {
            DiagnosticsPanel(status: c.scene.status, thermal: app.performance.thermal).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, ui(20))
        }
        panels
    }

    private func hud(_ d: RaidDisplay) -> some View {
        VStack(spacing: ui(6)) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(2)) {
                    Text("\(d.score)").font(.numeric(26)).contentTransition(.numericText()).animation(.easeOut(duration: 0.25), value: d.score).accessibilityIdentifier("SCORE")
                    HStack(spacing: ui(10)) {
                        CoinLabel(coins: d.coins, size: 15)
                        if d.combo > 1 { Text("COMBO ×\(d.combo)").font(.display(15)).foregroundStyle(Palette.friendly).pops(d.combo, by: 0.35).transition(.opacity) }
                    }
                    .animation(.easeOut(duration: 0.2), value: d.combo > 1)
                }
                .frame(width: ui(210), alignment: .leading)
                Spacer()
                if let boss = d.boss { bossBar(boss) } else { waveLabel(d) }
                Spacer()
                HStack(spacing: ui(8)) {
                    if RuntimeEnvironment.isUITest { Button("SKIP") { c.skipWave() }.accessibilityIdentifier("SKIP WAVE") }
                    HUDButton(icon: .settings, label: "Settings") {
                        c.pause()
                        showsSettings = true
                    }
                    .scaleEffect(0.8)
                    HUDButton(icon: .pause, label: "Pause") { c.pause() }.scaleEffect(0.8)
                }
                .frame(width: ui(210), alignment: .trailing)
            }
            if c.scene.isSimulatedWorld { SimulationBadge() }
            if let warning = c.scene.status.warning { WarningBanner(message: warning.message, showsSettings: warning == .permissionDenied) }
            // The upgrade cards have a heading of their own in this place.
            if let text = c.announcement, c.phase == .running {
                Text(text).font(.display(26, weight: .black)).foregroundStyle(Palette.amber)
                    .id(text).transition(.asymmetric(insertion: .opacity.combined(with: .scale(scale: 1.5)), removal: .opacity.combined(with: .offset(y: ui(-10))))).accessibilityAddTraits(.updatesFrequently)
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
                            .foregroundStyle(Palette.friendly)
                            .accessibilityElement(children: .ignore).accessibilityLabel("\(c.boons[i].boon.name), level \(c.boons[i].level)")
                        }
                    }
                    HealthBar(health: d.health, maximum: d.maximumHealth, shield: d.shield)
                    AmmoView(display: c.weapon.display)
                }
                Spacer()
            }
        }
        .animation(app.settings.reducedMotion ? nil : .snap, value: c.announcement)
        .animation(.easeOut(duration: 0.2), value: c.hint?.name)
        .padding(.horizontal, ui(20)).padding(.vertical, ui(10))
        .shadow(color: .black.opacity(0.6), radius: ui(2))
    }

    private func waveLabel(_ d: RaidDisplay) -> some View {
        VStack(spacing: 0) {
            Text(d.wave == 0 ? c.map.name : c.map.waveCount.map { "WAVE \(d.wave)/\($0)" } ?? "WAVE \(d.wave)").font(.display(24)).accessibilityIdentifier("WAVE").pops(d.wave, by: 0.4)
            if d.wave > 0 { Text("\(d.remaining) LEFT").font(.numeric(15)).contentTransition(.numericText()).animation(.easeOut(duration: 0.2), value: d.remaining).foregroundStyle(Palette.muted) }
        }
    }

    private func bossBar(_ boss: RaidDisplay.Boss) -> some View {
        VStack(spacing: ui(4)) {
            HStack(spacing: ui(7)) {
                Text(boss.name).font(.display(20, weight: .black))
                if boss.isShielded { GameIconView(icon: .shield).frame(width: ui(15), height: ui(15)).foregroundStyle(Palette.friendly) }
            }
            ZStack(alignment: .leading) {
                TrailBar(fraction: boss.fraction, tint: boss.isShielded ? Palette.friendly : Palette.damage)
                // Where the pylons come back.
                ForEach(1..<3, id: \.self) { Rectangle().fill(Palette.warmWhite.opacity(0.7)).frame(width: ui(2)).offset(x: ui(CGFloat($0) * 100)) }
            }
            .frame(width: ui(300), height: ui(9))
        }
        .entrance(0, y: -24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(boss.name), \(Int(boss.fraction * 100)) percent\(boss.isShielded ? ", shielded" : "")")
        .accessibilityIdentifier("BOSS")
    }

    // MARK: Panels

    @ViewBuilder
    private var panels: some View {
        switch c.phase {
        case .running: EmptyView()
        case .loading: ModalPanel(title: "PREPARING") { ProgressView().tint(Palette.amber) }
        case .ready:
            ModalPanel(title: c.map.name) {
                Text("Clear a space of about two by two metres and point the phone at the floor for a moment. Then turn to find the enemies. You only ever need a single step to dodge.")
                    .font(.label(15, weight: .medium)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                Text("\(c.skill.name): \(c.skill.raidSummary)").font(.label(14, weight: .bold)).foregroundStyle(Palette.friendly).multilineTextAlignment(.center)
                HStack(spacing: ui(12)) {
                    TacticalButton("BACK TO RAIDS", role: .quiet, action: onLeave)
                    TacticalButton("BEGIN", icon: .raid, role: .primary) { c.begin() }
                }
            }
        case .paused:
            ModalPanel(title: "PAUSED") {
                HStack(spacing: ui(12)) {
                    TacticalButton("END RAID", role: .danger) { c.surrender() }
                    TacticalButton("SETTINGS", icon: .settings) { showsSettings = true }
                    TacticalButton("RESUME", icon: .play, role: .primary) { c.resume() }
                }
            }
        case .choosing(let offered): boonChoice(offered).transition(.opacity)
        case .finished(let outcome): results(outcome)
        }
    }

    private func boonChoice(_ offered: [Boon]) -> some View {
        ZStack {
            Palette.obsidian.opacity(0.5).ignoresSafeArea()
            VStack(spacing: ui(14)) {
                Text("CHOOSE AN UPGRADE").font(.display(28)).accessibilityAddTraits(.isHeader)
                HStack(spacing: ui(14)) {
                    ForEach(Array(offered.enumerated()), id: \.element) { index, boon in
                        let level = c.boons.first { $0.boon == boon }?.level ?? 0
                        Button { c.choose(boon) } label: {
                            VStack(spacing: ui(9)) {
                                GameIconView(icon: boon.icon).frame(width: ui(42), height: ui(42)).foregroundStyle(Palette.friendly)
                                Text(boon.name).font(.display(19)).lineLimit(1).minimumScaleFactor(0.7)
                                Text(boon.summary).font(.label(14, weight: .medium)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                                    .frame(minHeight: ui(40), alignment: .top)
                                HStack(spacing: ui(4)) {
                                    ForEach(0..<Boon.maximumLevel, id: \.self) { i in
                                        Rectangle().fill(i < level ? Palette.friendly : i == level ? Palette.amber : Palette.graphite).frame(width: ui(22), height: ui(4))
                                    }
                                }
                            }
                            .padding(ui(16)).frame(width: ui(196)).contentShape(Rectangle())
                        }
                        .buttonStyle(TacticalButtonStyle(role: .standard))
                        .accessibilityLabel("\(boon.name), \(boon.summary)").accessibilityIdentifier("BOON")
                        .entrance(index * 2, y: 40)
                    }
                }
            }
        }
    }

    private func results(_ outcome: RaidOutcome) -> some View {
        let r = outcome.result
        return ZStack {
            Palette.obsidian.opacity(0.7).ignoresSafeArea()
            VStack(spacing: ui(12)) {
                HStack(spacing: ui(14)) {
                    Text(r.isCleared ? "RAID CLEARED" : "RAID OVER").font(.display(32, weight: .black)).foregroundStyle(r.isCleared ? Palette.amber : Palette.warmWhite)
                    Spacer()
                    if outcome.isBest { Text("NEW BEST").font(.display(18)).foregroundStyle(Palette.success) }
                    CountingText(value: r.score).font(.numeric(30)).accessibilityIdentifier("FINAL SCORE")
                }
                HStack(alignment: .top, spacing: ui(26)) {
                    VStack(spacing: ui(5)) {
                        StatRow(label: "WAVES", value: r.map.waveCount.map { "\(r.wavesCleared)/\($0)" } ?? "\(r.wavesCleared)")
                        StatRow(label: "ENEMIES", value: "\(r.kills)")
                        StatRow(label: "ACCURACY", value: r.accuracy.formatted(.percent.precision(.fractionLength(0))))
                    }
                    VStack(spacing: ui(5)) {
                        StatRow(label: "BEST COMBO", value: "\(r.bestCombo)")
                        StatRow(label: "TIME", value: r.duration.clockText)
                        StatRow(label: "DIFFICULTY", value: r.difficulty.name)
                    }
                }
                HStack(spacing: ui(18)) {
                    LevelBadge(level: outcome.after)
                    VStack(alignment: .trailing, spacing: ui(2)) {
                        HStack(spacing: ui(5)) {
                            Text("+").font(.numeric(24)).foregroundStyle(Palette.amber)
                            CoinLabel(coins: r.coins, size: 24)
                        }
                        CountingText(value: outcome.after.experience - outcome.before.experience, prefix: "+", suffix: " XP").font(.numeric(15)).foregroundStyle(Palette.muted)
                    }
                }
                HStack(spacing: ui(12)) {
                    TacticalButton("RAIDS", role: .quiet, action: onLeave)
                    TacticalButton("RUN AGAIN", icon: .reload, role: .primary) { c.begin() }
                }
            }
            .padding(ui(22)).frame(maxWidth: ui(600)).panel(opacity: 0.94, cut: 16).entrance(0, y: 26)
        }
    }
}

/// Points at an enemy that is out of view; red while it is about to attack.
private struct ThreatView: View {
    let threat: RaidDisplay.Threat

    var body: some View {
        Path { p in
            p.move(to: CGPoint(x: ui(9), y: 0))
            p.addLine(to: CGPoint(x: ui(18), y: ui(13)))
            p.addLine(to: CGPoint(x: ui(9), y: ui(9)))
            p.addLine(to: CGPoint(x: 0, y: ui(13)))
            p.closeSubpath()
        }
        .fill(threat.isWindingUp ? Palette.damage : Palette.warmWhite.opacity(0.7))
        .frame(width: ui(18), height: ui(13)).scaleEffect(threat.isWindingUp ? 1.5 : 1).animation(.snap, value: threat.isWindingUp)
        .offset(y: ui(-128)).rotationEffect(.radians(threat.angle))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

extension Boon {
    var icon: GameIcon {
        switch self {
        case .sharpRounds: .fire
        case .criticalEye: .target
        case .blastRounds: .star
        case .arcRounds: .overcharge
        case .vitality, .leech: .heal
        case .plating: .shield
        case .slowField: .radar
        case .quickCharge: .reload
        }
    }
}
