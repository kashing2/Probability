import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            Palette.obsidian.ignoresSafeArea()
            screen.transition(.opacity)
        }
        .animation(app.settings.reducedMotion ? nil : .easeInOut(duration: 0.25), value: app.route)
        .tint(Palette.amber)
        .foregroundStyle(Palette.warmWhite)
        // Playing means looking at the camera without touching the screen.
        .onChange(of: app.route, initial: true) { _, route in
            UIApplication.shared.isIdleTimerDisabled = [.training, .room, .markerCheck].contains(route)
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch app.route {
        case .splash: SplashView()
        case .onboarding: OnboardingView()
        case .menu: MainMenuView()
        case .training: PlayAreaGate { TrainingView() }
        case .loadout: LoadoutView()
        case .settings: SettingsView(onClose: { app.route = .menu })
        case .join: JoinRoomView()
        case .room:
            if let room = app.room { PlayAreaGate { RoomView(room: room) } }
        case .markerCheck: MarkerCheckView()
        case .developer: DeveloperView()
        }
    }
}

/// Blocks play until the safety terms are confirmed, once per launch.
struct PlayAreaGate<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(AppModel.self) private var app

    var body: some View {
        if app.hasConfirmedPlayArea {
            content()
        } else {
            ScreenScaffold(title: "BEFORE YOU PLAY") {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Your eyes will be on the screen. Confirm that:").font(.label(16)).foregroundStyle(Palette.muted)
                    ForEach(Self.terms, id: \.self) { term in
                        HStack(alignment: .top, spacing: 10) {
                            GameIconView(icon: .check).frame(width: 16, height: 16).foregroundStyle(Palette.amber).padding(.top, 2)
                            Text(term).font(.label(16, weight: .medium))
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 12) {
                        TacticalButton("NOT NOW", role: .quiet) { app.leaveRoom() }
                        TacticalButton("I CONFIRM", icon: .check, role: .primary) { app.hasConfirmedPlayArea = true }
                    }
                }
                .padding(18)
                .panel()
            }
        }
    }

    private static var terms: [String] { [
        "We are in a private, enclosed place we have permission to use.",
        "It is well lit, with no stairs, traffic, water or trip hazards.",
        "Everyone being aimed at has agreed to play.",
        "I will not run while looking at the screen, and I will pause if anyone else walks in."
    ] }
}
