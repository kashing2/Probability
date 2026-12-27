import StrikeCore
import SwiftUI

/// Debug builds only: tap the version number on the main menu five times.
struct DeveloperView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var app = app
        ScreenScaffold(title: "DEVELOPER", onBack: { app.route = .menu }) {
            HStack(alignment: .top, spacing: ui(16)) {
                VStack(alignment: .leading, spacing: ui(14)) {
                    Toggle("Tracking and performance overlay", isOn: $app.showsDebugOverlay).font(.label(16, weight: .medium)).tint(Palette.amber)
                    Text("Skeletons, hit regions, phone positions, identity confidence, frame rate, inference time, temperature, memory and network numbers, drawn during play.")
                        .font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                }
                .padding(ui(16)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel()
                VStack(alignment: .leading, spacing: ui(12)) {
                    Text("SIMULATED MATCH").font(.display(18)).foregroundStyle(Palette.amber)
                    Text("Bots join through the real protocol and walk around you as synthetic figures, plus one bystander who cannot be hit. This tests rules and interface, not camera recognition.")
                        .font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
                    Spacer(minLength: 0)
                    HStack(spacing: ui(10)) {
                        ForEach([1, 3, 5], id: \.self) { count in
                            TacticalButton("\(count) BOT\(count == 1 ? "" : "S")", role: .standard) {
                                app.enter(.hosting(profile: app.profile, botCount: count))
                            }
                        }
                    }
                }
                .padding(ui(16)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).panel()
            }
        }
    }
}
