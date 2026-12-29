import StrikeCore
import SwiftUI

struct MainMenuView: View {
    @Environment(AppModel.self) private var app
    @State private var career = CareerSummary()
    @State private var versionTaps = 0
    @State private var isWeaponShown = false

    private var weapon: WeaponDefinition { WeaponCatalog.standard[app.profile.loadout.primary] }

    var body: some View {
        ZStack {
            WeaponShowcase(weapon: weapon.id, fitting: app.profile.loadout[fitting: weapon.id], finish: app.progress.finish(of: weapon.id),
                           reducedMotion: app.settings.reducedMotion, onShown: { isWeaponShown = true }).ignoresSafeArea()
            LinearGradient(colors: [Palette.obsidian.opacity(0.92), Palette.obsidian.opacity(0.4), .clear, Palette.obsidian.opacity(0.45)],
                           startPoint: .leading, endPoint: .trailing)
                .ignoresSafeArea().allowsHitTesting(false)
            HStack(alignment: .top, spacing: 0) {
                actions.frame(width: ui(268))
                Spacer()
                sidebar.frame(width: ui(214))
            }
            .padding(.vertical, ui(16)).padding(.horizontal, ui(20))
        }
        .onAppear { career = app.store.career() }
        .alert("Room closed", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("OK") {}
        } message: { Text(app.notice ?? "") }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: ui(9)) {
            HStack(spacing: ui(10)) {
                LogoMark().fill(Palette.warmWhite).frame(width: ui(34), height: ui(34))
                Text("STRIKE \(Text("AR").foregroundStyle(Palette.amber))").font(.display(30, weight: .black)).tracking(ui(2))
            }
            .padding(.bottom, ui(4)).entrance(0, x: -26)
            TacticalButton("CREATE ROOM", icon: .host, role: .primary, height: 56) {
                app.enter(.hosting(profile: app.profile))
            }
            .entrance(1, x: -26)
            TacticalButton("JOIN ROOM", icon: .join, height: 46) { app.route = .join }.entrance(2, x: -26)
            TacticalButton("SOLO RAID", icon: .raid, height: 46) { app.route = .raid }.entrance(3, x: -26)
            TacticalButton("TRAINING", icon: .target, height: 46) { app.route = .training }.entrance(4, x: -26)
            Spacer(minLength: 0)
            HStack(spacing: ui(9)) {
                TacticalButton("LOADOUT", icon: .loadout, role: .quiet) { app.route = .loadout }
                TacticalButton("SETTINGS", icon: .settings, role: .quiet) { app.route = .settings }
            }
            .entrance(5, x: -26)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .trailing, spacing: ui(12)) {
            VStack(alignment: .leading, spacing: ui(7)) {
                HStack(spacing: ui(8)) {
                    Rectangle().fill(app.profile.accent.color).frame(width: ui(4), height: ui(20))
                    Text(app.profile.nickname).font(.display(20)).lineLimit(1).minimumScaleFactor(0.6)
                }
                CoinLabel(coins: app.progress.coins, size: 22)
                StatRow(label: "WI-FI", value: app.network.isOnWiFi ? "READY" : "OFF",
                        tint: app.network.isOnWiFi ? Palette.success : Palette.amber)
                LevelBadge(level: career.level).padding(.vertical, ui(4))
                TacticalButton("CAREER", icon: .star, role: .quiet, height: 40) { app.route = .career }
            }
            .padding(ui(14)).panel(opacity: 0.7).entrance(2, x: 26)
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: ui(2)) {
                Text(weapon.name).font(.display(34, weight: .black))
                    .accessibilityIdentifier(isWeaponShown ? "WEAPON SHOWN" : "WEAPON LOADING")
                Text(weapon.weaponClass.displayName).font(.label(13)).foregroundStyle(Palette.amber)
                Text(Self.version).font(.label(11)).foregroundStyle(Palette.muted).padding(.top, ui(6))
                    .contentShape(Rectangle()).onTapGesture(perform: revealDeveloperMenu)
                    .accessibilityIdentifier("VERSION")
            }
            .entrance(4, x: 26)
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
