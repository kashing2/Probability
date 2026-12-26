import SwiftUI
import StrikeCore

@main
struct StrikeARApp: App {
    var body: some Scene {
        WindowGroup { Text(WeaponCatalog.standard[.vx4].name) }
    }
}
