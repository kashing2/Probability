import Foundation

enum RuntimeEnvironment {
    /// The Simulator has no camera, so the world, and people are synthetic there.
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

    /// UI tests in the Simulator only: raids run in slow motion and play themselves, and matches show where a throw would land, so screenshots can show how things move.
    static let isShowingMotion = isSimulator && isUITest && ProcessInfo.processInfo.arguments.contains("-showMotion")
}
