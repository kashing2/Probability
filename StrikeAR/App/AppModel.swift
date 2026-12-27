import Observation
import StrikeCore
import SwiftUI

enum Route: Equatable {
    case splash, onboarding, menu, training, loadout, settings, join, room, developer
}

/// Application-wide services and navigation.
@MainActor
@Observable
final class AppModel {
    var route = Route.splash
    private(set) var room: RoomSession?
    var settings: GameSettings {
        didSet {
            guard settings != oldValue else { return }
            applySettings()
            UserDefaults.standard.set(try? JSONEncoder().encode(settings), forKey: Self.settingsKey)
        }
    }
    var showsDebugOverlay = false
    /// Private-area confirmation, asked once per launch.
    var hasConfirmedPlayArea = false
    /// Shown on the menu after a room closes unexpectedly.
    var notice: String?

    let store: PlayerStore
    let audio = AudioPlayer()
    let haptics = HapticsPlayer()
    let performance = PerformanceMonitor()
    let network = NetworkStatus()
    private static let settingsKey = "settings.v1"

    init() {
        let isUITest = RuntimeEnvironment.isUITest
        store = PlayerStore(inMemory: isUITest)
        settings = isUITest ? GameSettings() : GameSettings.decode(UserDefaults.standard.data(forKey: Self.settingsKey))
        if isUITest {
            let isFirstRun = ProcessInfo.processInfo.arguments.contains("-firstRun")
            store.profile.hasCompletedOnboarding = !isFirstRun
            hasConfirmedPlayArea = !isFirstRun
            route = isFirstRun ? .onboarding : .menu
        }
        applySettings()
        haptics.prepare()
        Task { [audio] in await audio.prepare() }
    }

    var profile: PlayerProfile { store.profile }

    func finishSplash() {
        guard route == .splash else { return }
        route = profile.hasCompletedOnboarding ? .menu : .onboarding
    }

    func enter(_ room: RoomSession) {
        self.room = room
        route = .room
    }

    func leaveRoom(notice: String? = nil) {
        room?.leave()
        room = nil
        self.notice = notice
        route = .menu
    }

    func screenDidChange(to size: CGSize) {
        ScreenMetrics.shared.update(size)
        settings.hud.adopt(isTall: ScreenMetrics.shared.layout.isTall)
    }

    func didBecomeActive() { audio.startEngine() }

    private func applySettings() {
        audio.settings = settings
        haptics.isEnabled = settings.hapticsEnabled
    }
}
