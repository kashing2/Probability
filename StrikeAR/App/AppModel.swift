import Observation
import StrikeCore
import SwiftUI

enum Route: Equatable {
    case splash, onboarding, menu, raid, training, loadout, career, settings, join, room, developer
}

/// Application-wide services and navigation.
@MainActor
@Observable
final class AppModel {
    var route = Route.splash
    private(set) var room: RoomSession?
    /// What the raid screen opens with.
    var raidChoice = RaidChoice.raid(.scrapyard)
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
    /// What became of this player's shots in the latest match.
    var shotLog = ShotLog()
    /// Shown on the menu after a room closes unexpectedly.
    var notice: String?

    /// Coins, purchases and raid records.
    private(set) var progress: PlayerProgress

    let store: PlayerStore
    let audio = AudioPlayer()
    let haptics = HapticsPlayer()
    let performance = PerformanceMonitor()
    let network = NetworkStatus()
    private static let settingsKey = "settings.v1"

    init() {
        let isUITest = RuntimeEnvironment.isUITest
        store = PlayerStore(inMemory: isUITest)
        var progress = PlayerProgress.decode(store.profile.progressData)
        // Something to spend in the armory tests.
        if isUITest { progress.earn(2000) }
        self.progress = progress
        settings = isUITest ? GameSettings() : GameSettings.decode(UserDefaults.standard.data(forKey: Self.settingsKey))
        if isUITest {
            let isFirstRun = ProcessInfo.processInfo.arguments.contains("-firstRun")
            store.profile.hasCompletedOnboarding = !isFirstRun
            hasConfirmedPlayArea = !isFirstRun
            route = isFirstRun ? .onboarding : .menu
        }
        applySettings()
        haptics.prepare()
        audio.prepare()
    }

    var profile: PlayerProfile { store.profile }

    func finishSplash() {
        guard route == .splash else { return }
        route = profile.hasCompletedOnboarding ? .menu : .onboarding
    }

    // MARK: Progress

    private func changeProgress<Result>(_ change: (inout PlayerProgress) -> Result) -> Result {
        let result = change(&progress)
        profile.progressData = try? JSONEncoder().encode(progress)
        store.save()
        return result
    }

    var level: CareerLevel { store.career().level }

    func buy(_ attachment: AttachmentID) -> Bool { changeProgress { $0.buy(attachment) } }
    func buy(_ finish: WeaponFinish) -> Bool { changeProgress { $0.buy(finish) } }
    func setFinish(_ finish: WeaponFinish, of weapon: WeaponID) { changeProgress { $0.setFinish(finish, of: weapon) } }

    /// Returns whether the score is a new best.
    func recordRaid(_ result: RaidResult) -> Bool { changeProgress { $0.record(result) } }
    func recordOperation(_ result: OperationResult) -> Bool { changeProgress { $0.record(result) } }

    /// Books the pay for a match and returns what was credited.
    func earn(_ amount: Int, isAgainstBots: Bool) -> Int {
        changeProgress {
            guard isAgainstBots else {
                $0.earn(amount)
                return amount
            }
            let day = Calendar.current.dateComponents([.day], from: .distantPast, to: .now).day ?? 0
            return $0.earnFromBots(amount, day: day)
        }
    }

    func choose(_ loadout: Loadout) {
        profile.loadout = loadout
        store.save()
    }

    func enter(_ room: RoomSession) {
        self.room = room
        route = .room
    }

    /// The controller that owns the shared scene's callbacks.
    @ObservationIgnored weak var currentMatch: MatchController?
    @ObservationIgnored private var sharedScene: (scene: GameScene, generation: UInt32)?

    /// The camera view of a room. It outlives single matches, so the phones stay linked, and is
    /// replaced only when the host starts a new shared space.
    func scene(for room: RoomSession) -> GameScene {
        let generation = room.spaceGeneration
        if let sharedScene, sharedScene.generation == generation { return sharedScene.scene }
        sharedScene?.scene.stop()
        let scene = GameScene(simulatedPlayers: room.isSimulation, onSpaceData: { [weak room] data, isCritical in
            Task { @MainActor in room?.sendSpaceData(data, isCritical: isCritical, generation: generation) }
        })
        sharedScene = (scene, generation)
        scene.start()
        room.onSpaceData = { [weak scene] in scene?.receiveSpaceData($0) }
        return scene
    }

    func leaveRoom(notice: String? = nil) {
        sharedScene?.scene.stop()
        sharedScene = nil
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
