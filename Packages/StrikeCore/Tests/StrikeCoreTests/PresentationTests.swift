#if canImport(CoreGraphics)
import CoreGraphics
#endif
import XCTest
@testable import StrikeCore

final class PresentationTests: XCTestCase {
    private func run(fps: Double, seconds: Double) -> ViewModelPose {
        var animator = WeaponAnimator(definition: WeaponCatalog.standard[.vx4])
        var pose = ViewModelPose()
        for i in 0..<Int(2 * fps) { pose = animator.update(.init(state: .idle), now: Double(i) / fps, dt: 1 / fps) }
        animator.fire(reducedMotion: false)
        for i in 0..<Int((seconds * fps).rounded()) { pose = animator.update(.init(state: .firing(until: 9)), now: 2 + Double(i) / fps, dt: 1 / fps) }
        return pose
    }

    func testAnimationIsFrameRateIndependent() {
        let slow = run(fps: 30, seconds: 0.1), fast = run(fps: 120, seconds: 0.1)
        XCTAssertEqual(slow.position.z, fast.position.z, accuracy: 0.0005)
        XCTAssertEqual(slow.pitch, fast.pitch, accuracy: 0.003)
    }

    func testRecoilPeaksNearProfileAndSettles() {
        let rest = run(fps: 60, seconds: 3).position.z
        let peak = stride(from: 0.02, to: 0.2, by: 0.01).map { run(fps: 240, seconds: $0).position.z - rest }.max() ?? 0
        let kick = WeaponCatalog.standard[.vx4].recoil.kickBack
        XCTAssertGreaterThan(peak, kick * 0.7)
        XCTAssertLessThan(peak, kick * 1.4)
    }

    func testAimCentersWeaponAndReloadMovesMagazine() {
        var animator = WeaponAnimator(definition: WeaponCatalog.standard[.vx4])
        var pose = ViewModelPose()
        for i in 0..<120 { pose = animator.update(.init(state: .idle, isAiming: true), now: Double(i) / 60, dt: 1 / 60) }
        XCTAssertEqual(pose.aim, 1)
        XCTAssertEqual(pose.position.x, 0, accuracy: 0.005)
        let reload = WeaponState.reloading(started: 0, until: 2)
        XCTAssertFalse(animator.update(.init(state: reload), now: 0.8, dt: 0.016).isMagazineVisible)
        let end = animator.update(.init(state: reload), now: 2, dt: 0.016)
        XCTAssertTrue(end.isMagazineVisible)
        XCTAssertEqual(end.magazineDrop, 0, accuracy: 1e-9)
    }

    func testEveryCueIsAudibleAndUnclipped() {
        let synth = SoundSynth()
        for cue in SoundCue.all where cue.recordings.isEmpty {
            let samples = synth.render(cue)
            let peak = samples.map(abs).max() ?? 0
            XCTAssertGreaterThan(peak, 0.1, "\(cue)")
            XCTAssertLessThanOrEqual(peak, 0.9, "\(cue)")
            XCTAssertLessThan(abs(samples.last ?? 1), 0.02, "\(cue) must not end with a pop")
            XCTAssertLessThan(Double(samples.count) / synth.sampleRate, 2, "\(cue)")
        }
    }

    func testSettingsSurviveMissingKeysAndGarbage() throws {
        XCTAssertEqual(GameSettings.decode(nil), GameSettings())
        XCTAssertEqual(GameSettings.decode(Data("nope".utf8)), GameSettings())
        XCTAssertTrue(GameSettings.decode(Data(#"{"leftHanded":true}"#.utf8)).leftHanded)
        var settings = GameSettings()
        settings.hud.move(.fire, toX: 0.2, y: 0.5, leftHanded: true)
        settings.reticleStyle = .dot
        XCTAssertEqual(GameSettings.decode(try JSONEncoder().encode(settings)), settings)
    }

    func testHUDKeepsAimingAreaClear() {
        var layout = HUDLayout.standard
        layout.move(.fire, toX: 0.5, y: 0.5, leftHanded: false)
        XCTAssertEqual(layout.placement(for: .fire, leftHanded: false).x, 0.66)
        XCTAssertEqual(layout.placement(for: .fire, leftHanded: true).x, 0.34, accuracy: 1e-9)
        for (element, placement) in [HUDLayout.standard, .tablet].flatMap(\.placements) {
            XCTAssertEqual(placement, placement.constrained(), "\(element)")
        }
    }

    func testLayoutScaleFitsEveryScreen() {
        // Landscape width and height in points: every size sold since iOS 18's oldest devices.
        let phones: [(Double, Double)] = [(667, 375), (736, 414), (812, 375), (844, 390), (852, 393), (874, 402), (896, 414), (912, 420), (932, 430), (956, 440)]
        let tablets: [(Double, Double)] = [(1024, 768), (1080, 810), (1112, 834), (1133, 744), (1180, 820), (1194, 834), (1210, 834), (1366, 1024), (1376, 1032)]
        for (w, h) in phones {
            let layout = ScreenLayout(width: w, height: h)
            XCTAssertFalse(layout.isTall)
            XCTAssertLessThanOrEqual(layout.scale, 1)
            XCTAssertGreaterThanOrEqual(w / layout.scale, 780, "\(w)")
            XCTAssertGreaterThanOrEqual(h / layout.scale, 375, "\(w)")
        }
        for (w, h) in tablets {
            let layout = ScreenLayout(width: h, height: w)
            XCTAssertTrue(layout.isTall)
            XCTAssertGreaterThan(layout.scale, 1.15)
            XCTAssertGreaterThanOrEqual(w / layout.scale, 844, "\(w)")
            assertControlsDoNotOverlap(.tablet, width: w, height: h - 25, scale: layout.scale)
        }
        assertControlsDoNotOverlap(.standard, width: 844 - 94, height: 390 - 21, scale: 1)
        assertControlsDoNotOverlap(.standard, width: 667, height: 375, scale: 0.85)
    }

    private func assertControlsDoNotOverlap(_ hud: HUDLayout, width: Double, height: Double, scale: Double) {
        let all = HUDElement.allCases.map { (id: $0, p: hud.placement(for: $0, leftHanded: false), r: ($0 == .fire ? 42 : 29) * scale) }
        for (i, a) in all.enumerated() {
            for b in all[(i + 1)...] {
                let dx = (a.p.x - b.p.x) * width, dy = (a.p.y - b.p.y) * height
                XCTAssertGreaterThan((dx * dx + dy * dy).squareRoot(), a.r + b.r, "\(a.id) \(b.id) at \(width)")
            }
        }
    }

    func testHUDAdoptsScreenShapeUnlessEdited() {
        var hud = HUDLayout.standard
        hud.adopt(isTall: true)
        XCTAssertEqual(hud, .tablet)
        hud.move(.fire, toX: 0.8, y: 0.5, leftHanded: false)
        let edited = hud
        hud.adopt(isTall: false)
        XCTAssertEqual(hud, edited)
    }

    func testFrameGateLimitsRateAndDropsWhileBusy() {
        var gate = FrameGate(rate: 12)
        var accepted = 0
        for i in 0..<60 where gate.tryBegin(at: Double(i) / 60) { accepted += 1; gate.finish() }
        XCTAssertEqual(accepted, 12)
        XCTAssertTrue(gate.tryBegin(at: 2))
        XCTAssertFalse(gate.tryBegin(at: 3))
        XCTAssertEqual(gate.skippedWhileBusy, 1)
        gate.finish()
        XCTAssertTrue(gate.tryBegin(at: 3.01))
    }

    func testThermalPolicy() {
        XCTAssertEqual(PerformanceProfile.resolve(quality: .auto, thermal: .serious), .preset(.low))
        XCTAssertEqual(PerformanceProfile.resolve(quality: .ultra, thermal: .serious), .preset(.ultra))
        XCTAssertEqual(PerformanceProfile.resolve(quality: .ultra, thermal: .critical), .preset(.low))
    }
}

final class SimulationTests: XCTestCase {
    func testProjectionDirections() throws {
        let camera = SimulatedCamera(position: .zero)
        let ahead = try XCTUnwrap(camera.project(Vec3(0, 0, -3), aspect: 1.5))
        XCTAssertEqual(Double(ahead.x), 0.75, accuracy: 1e-9)
        XCTAssertEqual(Double(ahead.y), 0.5, accuracy: 1e-9)
        XCTAssertGreaterThan(try XCTUnwrap(camera.project(Vec3(1, 0, -3), aspect: 1.5)).x, 0.75)
        XCTAssertLessThan(try XCTUnwrap(camera.project(Vec3(0, 1, -3), aspect: 1.5)).y, 0.5)
        XCTAssertNil(camera.project(Vec3(0, 0, 3), aspect: 1.5))
        var left = camera
        left.yaw = 0.3
        XCTAssertEqual(Double(try XCTUnwrap(left.project(Vec3(-sin(0.3), 0, -cos(0.3)), aspect: 1.5)).x), 0.75, accuracy: 1e-9)
        var up = camera
        up.pitch = 0.3
        XCTAssertEqual(Double(try XCTUnwrap(up.project(Vec3(0, sin(0.3), -cos(0.3)), aspect: 1.5)).y), 0.5, accuracy: 1e-9)
    }

    func testSimulatedPlayersAreHittableAndBystanderIsNot() {
        var world = SimulatedWorld()
        world.setPlayers([PlayerID(2)])
        var tracker = PlayerTracker()
        tracker.register(players: [PlayerID(1), PlayerID(2)], localPlayer: PlayerID(1))
        var snapshot = TrackingSnapshot.empty
        for i in 0..<10 {
            let seen = world.observe(camera: SimulatedCamera(), aspect: 4.0 / 3, time: Double(i) / 12)
            snapshot = tracker.update(detections: seen.detections, phones: seen.phones, timestamp: Double(i) / 12)
        }
        XCTAssertEqual(snapshot.people.count, 2)
        var outcomes: [ShotResolution] = []
        for person in snapshot.people {
            guard let center = person.pose.torsoCenter else { return XCTFail() }
            outcomes.append(HitResolver().resolve(reticle: center, snapshot: snapshot, now: snapshot.timestamp))
        }
        XCTAssertEqual(outcomes.filter { if case .hit(let c) = $0 { c.target == PlayerID(2) } else { false } }.count, 1)
        XCTAssertEqual(outcomes.filter { $0 == .unidentifiedTarget }.count, 1)
    }

    func testBotsPlayAFullMatchThroughTheRealProtocol() throws {
        var now = 0.0
        var host = HostCoordinator(roomName: "Bots", roomCode: "ABC234", config: MatchConfig(duration: 120, scoreLimit: 3))
        var bots: [Int: BotClient] = [:]
        var rejections: [ShotRejection] = []
        func deliver(_ outputs: [HostOutput]) {
            for case .send(let peer, let envelope) in outputs {
                if case .events(let events) = envelope.message {
                    for case .shotRejected(_, _, let reason) in events { rejections.append(reason) }
                }
                bots[peer.rawValue]?.receive(envelope, now: now)
            }
        }
        for i in 1...3 {
            bots[i] = BotClient(seed: UInt64(i), now: now)
            let join = bots[i]!.join(roomCode: "ABC234", nickname: "BOT \(i)")
            deliver(host.receive(join, from: PeerID(i), now: now))
        }
        var started = false
        while now < 200, host.engine?.phase != .ended {
            now += 0.05
            for i in 1...3 { for envelope in bots[i]!.update(now: now) { deliver(host.receive(envelope, from: PeerID(i), now: now)) } }
            if !started, host.startProblem() == nil { deliver(try host.startMatch(now: now)); started = true }
            deliver(host.tick(now: now))
        }
        let result = try XCTUnwrap(host.engine?.result)
        XCTAssertGreaterThan(result.ranking.map(\.stats.damageDealt).reduce(0, +), 0)
        XCTAssertEqual(result.ranking.map(\.stats.damageDealt).reduce(0, +), result.ranking.map(\.stats.damageReceived).reduce(0, +))
        XCTAssertTrue(Set(rejections).isSubset(of: [.targetProtected, .targetEliminated]), "\(rejections)")
    }
}

final class WeaponCharacterAnimationTests: XCTestCase {
    private func poses(_ id: WeaponID, seconds: Double, prepare: (inout WeaponStateMachine) -> Void) -> [ViewModelPose] {
        var weapon = WeaponStateMachine(loadout: Loadout(primary: id), now: 0)
        weapon.update(now: 5)
        prepare(&weapon)
        var animator = WeaponAnimator(definition: weapon.definition)
        for _ in 0..<120 { _ = animator.update(.init(state: .idle), now: 9, dt: 1.0 / 60) }
        if case .firing = weapon.state { animator.fire(reducedMotion: false) }
        return (0..<Int(seconds * 60)).map { i in
            let now = 10 + Double(i) / 60
            weapon.update(now: now)
            return animator.update(.init(state: weapon.state), now: now, dt: 1.0 / 60)
        }
    }

    func testBoltIsWorkedAfterTheShot() {
        let raptor = poses(.raptor, seconds: 1.2) { _ = $0.fire(now: 10) }
        let peak = raptor.indices.max { raptor[$0].boltTravel < raptor[$1].boltTravel } ?? 0
        XCTAssertGreaterThan(Double(peak) / 60, 0.4)
        XCTAssertGreaterThan(raptor[peak].boltTravel, 0.95)
        XCTAssertLessThan(raptor[5].boltTravel, 0.1, "Not right away")
        let vx4 = poses(.vx4, seconds: 0.3) { _ = $0.fire(now: 10) }
        XCTAssertGreaterThan(vx4[2].boltTravel, 0.5)
    }

    func testBreachStaysTiltedWhileLoading() {
        let breach = poses(.breach, seconds: 4) { weapon in
            for i in 0..<6 { _ = weapon.fire(now: 5 + Double(i) * 0.81) }
            weapon.update(now: 9.99)
            _ = weapon.reload(now: 10)
        }
        XCTAssertTrue(breach[40..<150].allSatisfy { $0.roll > 0.25 && $0.isMagazineVisible })
        XCTAssertLessThan(abs(breach.last?.roll ?? 1), 0.05)
    }
}

final class MotionTests: XCTestCase {
    func testCurvesStartAtZeroAndEndAtOne() {
        for curve in [Ease.smooth(_:), Ease.out, Ease.into, Ease.overshoot] {
            XCTAssertEqual(curve(-1), 0, accuracy: 1e-9)
            XCTAssertEqual(curve(0), 0, accuracy: 1e-9)
            XCTAssertEqual(curve(1), 1, accuracy: 1e-9)
            XCTAssertEqual(curve(2), 1, accuracy: 1e-9)
        }
        let peak = stride(from: 0, through: 1, by: 0.01).map { Ease.overshoot($0) }.max() ?? 0
        XCTAssertTrue((1.03...1.2).contains(peak), "\(peak)")
        XCTAssertEqual(Ease.openAndClose(0), 0, accuracy: 1e-9)
        XCTAssertEqual(Ease.openAndClose(0.5), 1, accuracy: 1e-9)
        XCTAssertEqual(Ease.openAndClose(1), 0, accuracy: 1e-9)
    }

    func testSpritesHaveNoVisibleBorder() {
        for shape in SpriteShape.allCases {
            var peak = 0.0
            for i in 0...64 {
                let a = Double(i) / 32 - 1
                for (x, y) in [(a, 1.0), (a, -1), (1, a), (-1, a)] { XCTAssertLessThan(shape.opacity(x: x, y: y), 0.01, "\(shape)") }
                for j in 0...64 {
                    let value = shape.opacity(x: a, y: Double(j) / 32 - 1)
                    XCTAssertTrue((0...1).contains(value), "\(shape)")
                    peak = max(peak, value)
                }
            }
            XCTAssertGreaterThan(peak, 0.55, "\(shape) is too faint")
        }
    }

    func testReloadIsFeltAndEverythingComesToRest() {
        func rolls(reducedMotion: Bool) -> [Double] {
            var animator = WeaponAnimator(definition: WeaponCatalog.standard[.vx4])
            for _ in 0..<180 { _ = animator.update(.init(state: .idle, reducedMotion: reducedMotion), now: 0, dt: 1.0 / 60) }
            animator.knock(1, reducedMotion: reducedMotion)
            return (0..<120).map { _ in animator.update(.init(state: .idle, reducedMotion: reducedMotion), now: 0, dt: 1.0 / 60).roll }
        }
        let full = rolls(reducedMotion: false), calm = rolls(reducedMotion: true)
        XCTAssertGreaterThan(full.max() ?? 0, 0.05)
        XCTAssertLessThan(calm.max() ?? 1, (full.max() ?? 0) * 0.4)
        XCTAssertEqual(full.last ?? 1, 0, accuracy: 0.002)
    }
}
