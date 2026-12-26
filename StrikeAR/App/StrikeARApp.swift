import SwiftUI

@main
struct StrikeARApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .persistentSystemOverlays(.hidden)
                .defersSystemGestures(on: .all)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { app.didBecomeActive() }
        }
    }
}
