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
            LobbyStage(members: [LobbyMember(id: 0, weapon: weapon.id, fitting: app.profile.loadout[fitting: weapon.id], finish: app.progress.finish(of: weapon.id), accent: app.profile.accent)],
                       reducedMotion: app.settings.reducedMotion, onShown: { isWeaponShown = true }).ignoresSafeArea()
            shade
            HStack(alignment: .top, spacing: 0) {
                play.frame(width: ui(268))
                Spacer()
                party.frame(width: ui(214))
            }
            .padding(.vertical, ui(16)).padding(.horizontal, ui(20))
            equipment.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, ui(14)).padding(.leading, ui(54))
        }
        .onAppear { career = app.store.career() }
        .alert("Room closed", isPresented: Binding(get: { app.notice != nil }, set: { if !$0 { app.notice = nil } })) {
            Button("OK") {}
        } message: { Text(app.notice ?? "") }
    }

    /// Keeps words readable over the hangar.
    private var shade: some View {
        ZStack {
            LinearGradient(colors: [Palette.obsidian.opacity(0.9), Palette.obsidian.opacity(0.35), .clear, .clear, Palette.obsidian.opacity(0.6)], startPoint: .leading, endPoint: .trailing)
            LinearGradient(colors: [.clear, .clear, Palette.obsidian.opacity(0.75)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea().allowsHitTesting(false)
    }

    /// Everything to play alone.
    private var play: some View {
        VStack(alignment: .leading, spacing: ui(9)) {
            HStack(spacing: ui(10)) {
                LogoMark().fill(Palette.warmWhite).frame(width: ui(32), height: ui(32))
                Text("STRIKE \(Text("AR").foregroundStyle(Palette.amber))").font(.display(28, weight: .black)).tracking(ui(2))
            }
            .entrance(0, x: -26)
            VStack(alignment: .leading, spacing: ui(6)) {
                HStack(spacing: ui(8)) {
                    Rectangle().fill(app.profile.accent.color).frame(width: ui(4), height: ui(18))
                    Text(app.profile.nickname).font(.display(18)).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: ui(4))
                    CoinLabel(coins: app.progress.coins, size: 18)
                }
                LevelBadge(level: career.level)
            }
            .padding(ui(10)).panel(opacity: 0.7).entrance(1, x: -26)
            Spacer(minLength: 0)
            HStack(spacing: ui(9)) {
                tile(.survival)
                tile(.mission)
            }
            .frame(height: ui(92)).entrance(2, x: -26)
            TacticalButton("SOLO RAID", icon: .raid, height: 46) { app.route = .raid }.entrance(3, x: -26)
            TacticalButton("TRAINING", icon: .target, height: 46) { app.route = .training }.entrance(4, x: -26)
        }
    }

    private func tile(_ choice: RaidChoice) -> some View {
        Button {
            app.audio.play(.menuConfirm)
            app.raidChoice = choice
            app.route = .raid
        } label: {
            ZStack(alignment: .bottomLeading) {
                Palette.gunmetal.opacity(0.75)
                RadialGradient(colors: [choice.tint.opacity(0.75), .clear], center: .init(x: 0.6, y: 0.4), startRadius: 0, endRadius: ui(90))
                GeometryReader { proxy in
                    HStack(spacing: -proxy.size.height * 0.42) {
                        ForEach(choice.pictures, id: \.self) { name in
                            if let picture = UIImage(named: name) { Image(uiImage: picture).resizable().scaledToFit().accessibilityHidden(true) }
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height * 1.5, alignment: .top)
                }
                LinearGradient(colors: [.clear, Palette.obsidian.opacity(0.95)], startPoint: .init(x: 0.5, y: 0.35), endPoint: .bottom)
                Text(choice.name).font(.display(14)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading).padding(ui(8))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
            .clipShape(ChamferedRectangle(cut: ui(10)))
            .overlay(ChamferedRectangle(cut: ui(10)).strokeBorder(choice.tint, lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityLabel(choice.name).accessibilityIdentifier(choice.name)
    }

    /// Everything to play together.
    private var party: some View {
        VStack(alignment: .trailing, spacing: ui(9)) {
            HStack(spacing: ui(9)) {
                TacticalButton("CAREER", icon: .star, role: .quiet, height: 40) { app.route = .career }
                TacticalButton("SETTINGS", role: .quiet, height: 40) { app.route = .settings }
            }
            .entrance(1, x: 26)
            Text(Self.version).font(.label(11)).foregroundStyle(Palette.muted)
                .contentShape(Rectangle()).onTapGesture(perform: revealDeveloperMenu)
                .accessibilityIdentifier("VERSION")
            Spacer(minLength: 0)
            Text(app.network.isOnWiFi ? "WI-FI READY" : "WI-FI OFF").font(.label(12, weight: .bold)).foregroundStyle(app.network.isOnWiFi ? Palette.success : Palette.amber).entrance(3, x: 26)
            TacticalButton("JOIN ROOM", icon: .join, height: 46) { app.route = .join }.entrance(4, x: 26)
            TacticalButton("CREATE ROOM", icon: .host, role: .primary, height: 60) { app.enter(.hosting(profile: app.profile)) }.entrance(5, x: 26)
        }
    }

    private var equipment: some View {
        HStack(spacing: ui(14)) {
            VStack(alignment: .leading, spacing: 0) {
                Text(weapon.name).font(.display(30, weight: .black))
                    .accessibilityIdentifier(isWeaponShown ? "WEAPON SHOWN" : "WEAPON LOADING")
                Text(weapon.weaponClass.displayName).font(.label(12)).foregroundStyle(Palette.amber)
            }
            .fixedSize()
            TacticalButton("LOADOUT", icon: .loadout) { app.route = .loadout }.frame(width: ui(150))
        }
        .shadow(color: .black.opacity(0.6), radius: ui(3)).entrance(4, y: 26)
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
