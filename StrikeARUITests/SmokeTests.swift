import XCTest

/// Runs in the Simulator with a synthetic room and synthetic players.
/// These tests say nothing about camera recognition or real networking.
@MainActor
final class SmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        app = XCUIApplication()
        app.launchArguments = ["-uiTest"]
        launch()
    }

    /// Loading the 3D lobby stops a busy Simulator for seconds, and a touch in that time is lost.
    private func launch() {
        app.launch()
        let weapon = app.staticTexts["WEAPON SHOWN"]
        if weapon.waitForExistence(timeout: 60) { return }
        // A busy Simulator sometimes leaves the home screen in front. An app that is gone has crashed and must fail.
        let state = app.state
        print("The weapon is not shown after a minute. App state \(state.rawValue)")
        if state == .runningBackground || state == .runningBackgroundSuspended { app.activate() }
        XCTAssertTrue(weapon.waitForExistence(timeout: 90), "The menu did not show the weapon. App state \(state.rawValue), now \(app.state.rawValue)")
    }

    override func tearDown() async throws {
        // Shows what was on the screen when something went wrong.
        if (testRun?.totalFailureCount ?? 0) > 0 { capture("Failure in \(name)") }
    }

    func testTrainingShootsAndSpendsAmmo() {
        tap("TRAINING")
        tap("START", timeout: 40)
        let ammo = app.staticTexts["AMMO"]
        XCTAssertTrue(ammo.waitForExistence(timeout: 5))
        let full = ammo.label
        let trigger = app.buttons["FIRE"].firstMatch
        trigger.tap()
        XCTAssertNotEqual(ammo.label, full, "A short tap must fire")
        let afterTap = Int(ammo.label) ?? 0
        trigger.press(forDuration: 1)
        XCTAssertLessThan(Int(ammo.label) ?? 0, afterTap - 4, "Automatic weapons must keep firing while held")
        capture("Training")
        tap("PAUSE")
        tap("SETTINGS")
        tap("BACK")
        tap("LEAVE")
        XCTAssertTrue(app.buttons["CREATE ROOM"].waitForExistence(timeout: 10))
    }

    func testSimulatedMatchFromLobbyToResults() {
        let version = app.staticTexts["VERSION"]
        XCTAssertTrue(version.waitForExistence(timeout: 20))
        for _ in 0..<5 { version.tap() }
        tap("3 BOTS")
        let start = app.buttons["START MATCH"]
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)], timeout: 10), .completed)
        capture("Lobby")
        tap("PRIMARY")
        tap("TRIAD")
        // For review: the model must have replaced the previous one.
        Thread.sleep(forTimeInterval: 2)
        capture("Armory")
        tap("BACK")
        XCTAssertTrue(app.buttons["PRIMARY"].label.contains("TRIAD"))
        start.tap()
        XCTAssertTrue(app.staticTexts["SIMULATION"].waitForExistence(timeout: 20), "Synthetic players must be labelled")
        XCTAssertTrue(app.staticTexts["AMMO"].waitForExistence(timeout: 30))
        tap("Skeleton")
        capture("Simulated match")
        Thread.sleep(forTimeInterval: 4)
        // For review: the bones must have moved along with the figures.
        capture("Simulated match later")
        tap("Skeleton")
        // The bots shoot back, so standing still ends in an elimination. It is chance, so it is not required.
        if app.staticTexts["ELIMINATED"].waitForExistence(timeout: 45) { capture("Eliminated") }
        tap("PAUSE")
        tap("END MATCH")
        XCTAssertTrue(app.buttons["PLAY AGAIN"].waitForExistence(timeout: 10))
        capture("Results")
        tap("PLAY AGAIN")
        XCTAssertTrue(app.staticTexts["AMMO"].waitForExistence(timeout: 30), "A rematch must start")
        tap("PAUSE")
        tap("END MATCH")
        tap("LOBBY & LOADOUT")
        tap("GUN GAME")
        capture("Gun game lobby")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)], timeout: 10), .completed)
        start.tap()
        XCTAssertTrue(app.staticTexts["K9"].waitForExistence(timeout: 30), "A gun game starts with its first weapon")
        capture("Gun game")
        tap("PAUSE")
        tap("END MATCH")
        tap("MAIN MENU")
        XCTAssertTrue(app.buttons["CREATE ROOM"].waitForExistence(timeout: 10))
    }

    /// Against one bot, up to the first shop.
    private func startDuel() {
        openDeveloperMenu()
        tap("1 BOT")
        tap("DUEL")
        capture("Duel lobby")
        let start = app.buttons["START MATCH"]
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)], timeout: 10), .completed)
        start.tap()
    }

    func testSmokeAndFlashInADuel() {
        for item in ["SMOKE", "FLASH ×2"] {
            app.terminate()
            app.launchArguments = ["-uiTest", "-showMotion"]
            launch()
            startDuel()
            tap("SHOP \(item)", timeout: 30)
            tap("READY")
            // The countdown takes four seconds.
            Thread.sleep(forTimeInterval: 6)
            capture("Throw preview \(item)")
            tap("THROW")
            for i in 10..<20 {
                capture("Thrown \(item) \(i)")
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
    }

    func testDuelShopThrowAndReload() {
        startDuel()
        tap("SHOP FRAG", timeout: 30)
        tap("SHOP ARMOUR")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.buttons["SHOP FRAG"].isSelected)
        capture("Duel shop")
        tap("READY")
        let ammo = app.staticTexts["AMMO"]
        XCTAssertTrue(ammo.waitForExistence(timeout: 10))
        capture("Duel countdown")
        // The countdown takes four seconds.
        Thread.sleep(forTimeInterval: 5)
        let full = ammo.label
        app.buttons["FIRE"].firstMatch.tap()
        XCTAssertNotEqual(ammo.label, full, "The round must have started")
        app.buttons["RELOAD"].firstMatch.tap()
        capture("Duel reload")
        let throwButton = app.buttons["THROW"].firstMatch
        throwButton.press(forDuration: 1)
        for i in 1...8 {
            capture("Duel frag \(i)")
            Thread.sleep(forTimeInterval: 0.2)
        }
        if app.staticTexts["ROUND OVER"].firstMatch.waitForExistence(timeout: 100) { capture("Duel round over") }
        // Against a bot that shoots, the round ends by itself sooner or later. Chance decides, so it is not required.
        if app.buttons["READY"].waitForExistence(timeout: 10) { capture("Duel shop after a round") }
        tap("PAUSE")
        tap("END MATCH")
        XCTAssertTrue(app.buttons["PLAY AGAIN"].waitForExistence(timeout: 10))
        capture("Duel results")
    }

    func testRaidFromSetupToResults() {
        tap("SOLO RAID")
        XCTAssertTrue(app.buttons["START RAID"].waitForExistence(timeout: 10))
        capture("Raid setup")
        tap("THE HIVE")
        tap("START RAID")
        tap("BEGIN", timeout: 60)
        XCTAssertTrue(app.staticTexts["AMMO"].waitForExistence(timeout: 10))
        // Long enough for the first enemies to step out of their rifts.
        Thread.sleep(forTimeInterval: 4)
        capture("Raid first wave")
        app.buttons["FIRE"].firstMatch.press(forDuration: 1)
        capture("Raid shooting")
        for wave in 1...2 {
            tap("SKIP WAVE")
            let boon = app.buttons["BOON"].firstMatch
            XCTAssertTrue(boon.waitForExistence(timeout: 10), "No upgrade after wave \(wave)")
            if wave == 1 { capture("Raid upgrade") }
            boon.tap()
            Thread.sleep(forTimeInterval: 5)
            capture("Raid wave \(wave + 1)")
        }
        tap("PAUSE")
        tap("END RAID")
        XCTAssertTrue(app.buttons["RUN AGAIN"].waitForExistence(timeout: 10))
        capture("Raid results")
        tap("RAIDS")
        tap("BACK")
        XCTAssertTrue(app.buttons["CREATE ROOM"].waitForExistence(timeout: 10))
    }

    func testSurvivalFromScanToResults() {
        tap("ZOMBIE APOCALYPSE")
        XCTAssertTrue(app.buttons["SCAN ROOM"].waitForExistence(timeout: 20))
        capture("Survival setup")
        tap("SCAN ROOM")
        beginOperation()
        Thread.sleep(forTimeInterval: 9)
        capture("Survival first wave")
        app.buttons["FIRE"].firstMatch.press(forDuration: 1)
        tap("RADAR")
        capture("Survival map")
        tap("CLOSE MAP")
        for wave in 1...2 {
            tap("SKIP WAVE")
            Thread.sleep(forTimeInterval: 2)
            capture("Survival after wave \(wave)")
            Thread.sleep(forTimeInterval: wave == 1 ? 16 : 14)
            capture("Survival wave \(wave + 1)")
        }
        // Nobody shoots here, so the infected may have won already.
        if !app.buttons["RUN AGAIN"].exists { endOperation() }
        capture("Survival results")
        tap("RAIDS")
        tap("BACK")
        XCTAssertTrue(app.buttons["CREATE ROOM"].waitForExistence(timeout: 10))
    }

    func testSurvivalBoss() {
        relaunch(with: ["-bossWave", "-showMotion"])
        tap("ZOMBIE APOCALYPSE")
        tap("SCAN ROOM")
        beginOperation()
        XCTAssertTrue(app.descendants(matching: .any)["BOSS"].waitForExistence(timeout: 40), "The boss did not arrive")
        for i in 1...8 {
            Thread.sleep(forTimeInterval: 1.2)
            capture("Survival boss \(i)")
        }
    }

    func testMissions() {
        for mission in ["HOSTAGE RESCUE", "INTEL RECOVERY"] {
            relaunch(with: ["-showMotion"])
            tap("TACTICAL MISSION")
            tap(mission)
            capture("Mission setup \(mission)")
            tap("SCAN ROOM")
            beginOperation()
            XCTAssertTrue(app.staticTexts["MISSION"].waitForExistence(timeout: 10))
            for i in 1...4 {
                Thread.sleep(forTimeInterval: 2)
                capture("Mission \(mission) \(i)")
            }
            tap("RADAR")
            capture("Mission map \(mission)")
            tap("CLOSE MAP")
            endOperation()
            capture("Mission results \(mission)")
        }
    }

    func testCoopWithABot() {
        openDeveloperMenu()
        tap("1 BOT")
        tap("CO-OP")
        capture("Co-op lobby")
        let start = app.buttons["START OPERATION"]
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: start)], timeout: 10), .completed)
        start.tap()
        beginOperation()
        Thread.sleep(forTimeInterval: 8)
        capture("Co-op running")
        tap("PAUSE")
        tap("BACK TO LOBBY")
        XCTAssertTrue(app.buttons["START OPERATION"].waitForExistence(timeout: 15))
    }

    private func openDeveloperMenu() {
        let version = app.staticTexts["VERSION"]
        XCTAssertTrue(version.waitForExistence(timeout: 20))
        for _ in 0..<5 { version.tap() }
    }

    private func relaunch(with extra: [String] = []) {
        app.terminate()
        app.launchArguments = ["-uiTest"] + extra
        launch()
    }

    /// Waits until the made-up flat has been scanned.
    private func beginOperation() {
        let begin = app.buttons["BEGIN"].firstMatch
        XCTAssertTrue(begin.waitForExistence(timeout: 90), "The scan did not open")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == true"), object: begin)], timeout: 60), .completed, "The scan did not finish")
        capture("Scan")
        begin.tap()
        XCTAssertTrue(app.staticTexts["AMMO"].waitForExistence(timeout: 20))
    }

    private func endOperation() {
        tap("PAUSE")
        tap("END OPERATION")
        XCTAssertTrue(app.buttons["RUN AGAIN"].waitForExistence(timeout: 10))
    }

    func testRaidBosses() {
        for (raid, name) in [("SCRAPYARD", "Warden"), ("THE HIVE", "Broodmother")] {
            app.terminate()
            app.launchArguments = ["-uiTest", "-bossWave"]
            launch()
            tap("SOLO RAID")
            tap(raid)
            tap("START RAID")
            tap("BEGIN", timeout: 60)
            XCTAssertTrue(app.descendants(matching: .any)["BOSS"].waitForExistence(timeout: 15), "\(name) did not arrive")
            Thread.sleep(forTimeInterval: 3)
            capture("Boss \(name)")
            app.buttons["FIRE"].firstMatch.press(forDuration: 1.5)
            Thread.sleep(forTimeInterval: 2)
            capture("Boss \(name) later")
        }
    }

    /// Slow motion, for looking at the effects afterwards. Proves only that they run.
    func testMotionOfEnemiesAndEffects() {
        for (name, extra) in [("Motion wave", []), ("Motion boss", ["-bossWave"])] {
            app.terminate()
            app.launchArguments = ["-uiTest", "-showMotion"] + extra
            launch()
            tap("SOLO RAID")
            tap("START RAID")
            tap("BEGIN", timeout: 60)
            // Until the first enemy is out of its rift.
            Thread.sleep(forTimeInterval: extra.isEmpty ? 4.5 : 3)
            for i in 10..<(extra.isEmpty ? 38 : 28) {
                capture("\(name) \(i)")
                Thread.sleep(forTimeInterval: 0.35)
            }
        }
    }

    /// Every kind of sight, seen through.
    func testSights() {
        tap("TRAINING")
        tap("START", timeout: 40)
        XCTAssertTrue(app.staticTexts["AMMO"].waitForExistence(timeout: 10))
        for weapon in ["primary", "secondary"] {
            tap("AIM")
            Thread.sleep(forTimeInterval: 1)
            capture("Sight \(weapon)")
            tap("AIM")
            app.buttons["SWITCH"].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1.2)
        }
    }

    func testArmoryModsSkillsAndPaint() {
        tap("LOADOUT")
        tap("MODS")
        tap("SCOPE")
        tap("SCOPE")
        tap("SUPPRESSOR")
        tap("SUPPRESSOR")
        XCTAssertTrue(app.buttons["SCOPE"].label.contains("in use"), "A bought part must be fitted")
        Thread.sleep(forTimeInterval: 2)
        capture("Armory mods")
        tap("PAINT")
        tap("CRIMSON")
        tap("CRIMSON")
        capture("Armory paint")
        tap("GEAR")
        tap("SMOKE")
        tap("RADAR")
        capture("Armory skill")
        tap("BACK")
        tap("TRAINING")
        tap("START", timeout: 40)
        Thread.sleep(forTimeInterval: 1)
        capture("Training with mods")
        tap("AIM")
        Thread.sleep(forTimeInterval: 1)
        capture("Training aiming with scope")
    }

    func testMenuScreensOpenAndClose() {
        XCTAssertTrue(app.buttons["CREATE ROOM"].waitForExistence(timeout: 20))
        capture("Menu")
        for screen in ["LOADOUT", "CAREER", "SETTINGS", "JOIN ROOM"] {
            tap(screen)
            XCTAssertTrue(app.buttons["BACK"].waitForExistence(timeout: 40), "\(screen) did not open")
            capture(screen)
            tap("BACK")
        }
    }

    func testFirstRunReachesTheMenu() {
        app.terminate()
        app.launchArguments.append("-firstRun")
        app.launch()
        let nickname = app.textFields["NICKNAME"]
        XCTAssertTrue(nickname.waitForExistence(timeout: 20))
        capture("First run 1")
        nickname.tap()
        nickname.typeText("TEST\n")
        for page in 2...4 {
            tap("CONTINUE")
            capture("First run \(page)")
        }
        for action in ["FIRE", "RELOAD", "AIM"] {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", action)).firstMatch.tap()
        }
        tap("ENTER STRIKE AR")
        // Loading the first 3D weapon stops the Simulator for seconds, and a touch in that time is lost.
        XCTAssertTrue(app.staticTexts["WEAPON SHOWN"].waitForExistence(timeout: 120), "The menu did not show the weapon")
        tap("TRAINING")
        XCTAssertTrue(app.buttons["I CONFIRM"].waitForExistence(timeout: 10))
        capture("Safety")
        tap("I CONFIRM")
        tap("LEAVE", timeout: 40)
        // The hangar is loaded again after a game.
        XCTAssertTrue(app.staticTexts["WEAPON SHOWN"].waitForExistence(timeout: 120), "The menu did not come back")
        tap("SETTINGS")
        tap("EDIT BUTTON LAYOUT")
        capture("Button layout")
        tap("DONE")
    }

    private func tap(_ identifier: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: timeout), "No button \(identifier)", file: file, line: line)
        settle(button)
        button.tap()
    }

    /// Panels slide in. A tap that is aimed before they stop lands on the neighbour.
    private func settle(_ button: XCUIElement) {
        var frame = button.frame
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 0.15)
            let next = button.frame
            if next == frame { return }
            frame = next
        }
    }

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
