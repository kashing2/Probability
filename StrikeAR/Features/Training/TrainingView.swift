import StrikeCore
import SwiftUI

struct TrainingView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var controller: TrainingController?
    @State private var showsSettings = false

    var body: some View {
        ZStack {
            if let controller { content(controller) } else { Palette.obsidian.ignoresSafeArea() }
            if showsSettings { SettingsView(onClose: { showsSettings = false }) }
        }
        .task {
            guard controller == nil else { return }
            let new = TrainingController(app: app)
            controller = new
            await new.load()
        }
        .onDisappear { controller?.stop() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { controller?.pause() } }
        .onChange(of: app.performance.thermal) { controller?.applySettings() }
        .onChange(of: app.settings) { controller?.applySettings() }
    }

    @ViewBuilder
    private func content(_ c: TrainingController) -> some View {
        SightView(scene: c.scene, weapon: c.weapon, settings: app.settings, isActive: c.isFiring) {
            if app.settings.showsSkeleton { SkeletonOverlay(scene: c.scene) }
        }
        HitMarkerView(feedback: c.feedback, count: c.feedbackCount).ignoresSafeArea()

        VStack(spacing: ui(6)) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: ui(1)) {
                    Text("SCORE").font(.label(12)).foregroundStyle(Palette.muted)
                    Text("\(c.stats.score)").font(.numeric(26)).accessibilityIdentifier("SCORE")
                }
                Spacer()
                Text(Double(c.secondsLeft).clockText).font(.numeric(30))
                Spacer()
                SkeletonButton().scaleEffect(0.8)
                HUDButton(icon: .pause, label: "Pause") { c.pause() }.scaleEffect(0.8)
            }
            if c.scene.isSimulatedWorld { SimulationBadge() }
            if let warning = c.scene.status.warning {
                WarningBanner(message: warning.message, showsSettings: warning == .permissionDenied)
            }
            Spacer()
            HStack { AmmoView(display: c.weapon.display); Spacer() }
        }
        .padding(.horizontal, ui(20)).padding(.vertical, ui(10))
        .shadow(color: .black.opacity(0.6), radius: ui(2))
        .hidden(behind: c.radar)

        CombatControls(weapon: c.weapon, settings: app.settings) { EmptyView() }.hidden(behind: c.radar)
        if c.phase == .running {
            RadarCorner(unit: c.radar).hidden(behind: c.radar)
            if c.radar.isExpanded { RadarMapView(unit: c.radar, status: c.scene.status) }
        }
        SafetyBanner(status: c.scene.status)
        if app.showsDebugOverlay {
            DiagnosticsPanel(status: c.scene.status, thermal: app.performance.thermal).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).padding(.leading, ui(20))
        }

        switch c.phase {
        case .running: EmptyView()
        case .loading: ModalPanel(title: "PREPARING") { ProgressView().tint(Palette.amber) }
        case .ready:
            ModalPanel(title: "TARGET DRILL") {
                Text("Targets float around you for 60 seconds. Turn your body to find them, aim with the centre of the screen and reload when you have to.")
                    .font(.label(15, weight: .medium)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                HStack(spacing: ui(12)) {
                    TacticalButton("LEAVE", role: .quiet) { app.route = .menu }
                    TacticalButton("START", icon: .play, role: .primary) { c.begin() }
                }
            }
        case .paused:
            ModalPanel(title: "PAUSED") {
                HStack(spacing: ui(12)) {
                    TacticalButton("LEAVE", role: .danger) { app.route = .menu }
                    TacticalButton("SETTINGS", icon: .settings) { showsSettings = true }
                    TacticalButton("RESUME", icon: .play, role: .primary) { c.resume() }
                }
            }
        case .finished:
            ModalPanel(title: "DRILL COMPLETE") {
                TrainingSummary(stats: c.stats)
                HStack(spacing: ui(12)) {
                    TacticalButton("MAIN MENU", role: .quiet) { app.route = .menu }
                    TacticalButton("AGAIN", icon: .reload, role: .primary) { c.begin() }
                }
            }
        }
    }
}

struct TrainingSummary: View {
    let stats: TrainingStats

    var body: some View {
        HStack(alignment: .top, spacing: ui(26)) {
            VStack(spacing: ui(6)) {
                StatRow(label: "SCORE", value: "\(stats.score)", tint: Palette.amber)
                StatRow(label: "TARGETS", value: "\(stats.destroyed)")
                StatRow(label: "ACCURACY", value: stats.accuracy.formatted(.percent.precision(.fractionLength(0))))
            }
            VStack(spacing: ui(6)) {
                StatRow(label: "AVG REACTION", value: Self.seconds(stats.averageReaction))
                StatRow(label: "BEST REACTION", value: Self.seconds(stats.bestReaction))
                StatRow(label: "AVG RELOAD", value: Self.seconds(stats.averageReload))
            }
        }
    }

    private static func seconds(_ value: TimeInterval?) -> String { value.map { String(format: "%.2f s", $0) } ?? "–" }
}

/// Centred dialog over the camera picture.
struct ModalPanel<Content: View>: View {
    let title: String
    @State private var isIn = false
    @Environment(AppModel.self) private var app
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            Palette.obsidian.opacity(0.62).ignoresSafeArea()
            VStack(spacing: ui(16)) {
                Text(title).font(.display(30)).accessibilityAddTraits(.isHeader)
                content
            }
            .padding(ui(24)).frame(maxWidth: ui(480)).panel(opacity: 0.94, cut: 16)
            .scaleEffect(isIn || app.settings.reducedMotion ? 1 : 0.93)
        }
        .opacity(isIn ? 1 : 0)
        .onAppear { withAnimation(.settle) { isIn = true } }
    }
}
