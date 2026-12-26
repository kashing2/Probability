import Foundation

enum RuntimeEnvironment {
    /// The Simulator has no camera, so the world, people and markers are synthetic there.
    static var isSimulator: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        false
        #endif
    }

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    /// UI tests start on the menu with a ready-made profile.
    static var isUITest: Bool { ProcessInfo.processInfo.arguments.contains("-uiTest") }
}
