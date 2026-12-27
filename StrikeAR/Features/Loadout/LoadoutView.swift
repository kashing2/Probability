import StrikeCore
import SwiftUI

/// The armory as a menu screen.
struct LoadoutView: View {
    @Environment(AppModel.self) private var app
    @State private var loadout = Loadout()

    var body: some View {
        ArmoryView(loadout: Binding(get: { loadout }, set: { new in
            loadout = new
            app.choose(new)
        }), onClose: { app.route = .menu })
            .onAppear { loadout = app.profile.loadout }
    }
}
