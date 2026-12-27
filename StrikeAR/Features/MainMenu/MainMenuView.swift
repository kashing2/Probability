import StrikeCore
import SwiftUI

struct MainMenuView: View {
    @Environment(AppModel.self) private var app
    @State private var career = CareerSummary()
    @State private var versionTaps = 0

    private var weapon: WeaponDefinition { WeaponCatalog.standard[app.profile.loadout.primary] }

    var body: some View {
        ZStack {
            WeaponShowcase(weapon: weapon.id, reducedMotion: app.settings.reducedMotion).ignoresSafeArea()
            LinearGradient(colors: [Palette.obsidian.opacity(0.92), Palette.obsidian.opacity(0.4), .clear, Palette.obsidian.opacity(0.45)],
                           startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea().allowsHitTesting(false)
            HStack(alignment: .top, spacing: 0) {
                actions.frame(width: 268)
                Spacer()
                sidebar.frame(width: 190)
            }
            .padding(.vertical, 16).padding(.horizontal, 20)
        }
        .onAppear { career = app.store.career() }
        .alert("Room closed", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("OK") {}
        } message: { Text(app.notice ?? "") }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                LogoMark().fill(Palette.warmWhite).frame(width: 34, height: 34)
                Text("STRIKE \(Text("AR").foregroundStyle(Palette.amber))").font(.display(30, weight: .black)).tracking(2)
            }
            .padding(.bottom, 4)
            TacticalButton("CREATE ROOM", icon: .host, role: .primary, height: 60) {
                app.enter(.hosting(profile: app.profile))
            }
            TacticalButton("JOIN ROOM", icon: .join, height: 50) { app.route = .join }
            TacticalButton("TRAINING", icon: .target, height: 50) { app.route = .training }
            Spacer(minLength: 0)
            HStack(spacing: 9) {
                TacticalButton("LOADOUT", icon: .loadout, role: .quiet) { app.route = .loadout }
                TacticalButton("SETTINGS", icon: .settings, role: .quiet) { app.route = .settings }
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .trailing, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Rectangle().fill(app.profile.accent.color).frame(width: 4, height: 20)
                    Text(app.profile.nickname).font(.display(20)).lineLimit(1).minimumScaleFactor(0.6)
                }
                StatRow(label: "WI-FI", value: app.network.isOnWiFi ? "READY" : "OFF",
                        tint: app.network.isOnWiFi ? Palette.success : Palette.amber)
                StatRow(label: "MATCHES", value: "\(career.matches)")
                StatRow(label: "WINS", value: "\(career.wins)")
                StatRow(label: "ELIMINATIONS", value: "\(career.eliminations)")
                StatRow(label: "ACCURACY", value: career.matches > 0 ? career.accuracy.formatted(.percent.precision(.fractionLength(0))) : "–")
            }
            .padding(14).panel(opacity: 0.7)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(weapon.name).font(.display(34, weight: .black))
                Text(weapon.weaponClass.displayName).font(.label(13)).foregroundStyle(Palette.amber)
                Text(Self.version).font(.label(11)).foregroundStyle(Palette.muted).padding(.top, 6)
                    .contentShape(Rectangle()).onTapGesture(perform: revealDeveloperMenu)
                    .accessibilityIdentifier("VERSION")
            }
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?", build = info?["CFBundleVersion"] as? String ?? "?"
        return "VERSION \(version) (\(build))\(RuntimeEnvironment.isDebugBuild ? " DEBUG" : "")"
    }

    /// Five taps on the version open the developer menu, in Debug builds only.
    private func revealDeveloperMenu() {
        guard RuntimeEnvironment.isDebugBuild else { return }
        versionTaps += 1
        if versionTaps >= 5 {
            versionTaps = 0
            app.route = .developer
        }
    }
}
