import XCTest
@testable import StrikeCore

final class CoopTests: XCTestCase {
    private let layout = SpaceLayout(map: TestRooms.map(TestRooms.flat))

    private func coopRoom() throws -> LoopbackRoom {
        var room = LoopbackRoom()
        room.join(1)
        room.join(2)
        room.send(2, .setReady(true))
        room.advance(1)
        var config = MatchConfig(mode: .coop)
        config.operation = OperationConfig(mode: .survival, difficulty: .hard)
        room.route(room.host.setConfig(config))
        room.route(try room.host.startMatch(now: room.now))
        room.send(1, .linked([PlayerID(2)]))
        room.send(2, .linked([PlayerID(1)]))
        room.advance(8)
        return room
    }

    func testACoopMatchRunsUntilTheHostEndsIt() throws {
        var room = try coopRoom()
        XCTAssertEqual(room.host.engine?.phase.isActive, true)
        XCTAssertEqual(room.clients[2]?.lobby?.config.operation, OperationConfig(mode: .survival, difficulty: .hard))
        room.advance(400, step: 0.5)
        XCTAssertEqual(room.host.engine?.phase.isActive, true, "The clock of other modes does not apply")
        // Players cannot hurt each other.
        room.shoot(1, at: PlayerID(2), id: 1)
        XCTAssertEqual(room.host.engine?.player(PlayerID(2))?.health, 100)
        // One player leaving does not end it for the other.
        room.send(2, .leave)
        XCTAssertEqual(room.host.engine?.phase.isActive, true)
        room.route(room.host.endMatch(now: room.now))
        XCTAssertEqual(room.clients[1]?.snapshot?.phase, .ended)
    }

    func testGuestsPlayThroughTheRealProtocol() throws {
        var room = try coopRoom()
        var session = OperationSession(config: .init(mode: .survival), team: [.init(id: PlayerID(1), name: "A", skill: .shield), .init(id: PlayerID(2), name: "B", skill: .heal)], layout: layout, seed: 3)
        _ = session.start()
        let loadout = Loadout(primary: .raptor)
        // The guest's phone has another origin.
        let toGuest = SpaceFrame(yaw: 0.8, offset: Vec3(2, 0.1, -3)), here = TestRooms.at(4, 6, y: 1.4)
        let mine = Viewpoint(position: here, yaw: 0.3).mapped(by: toGuest)
        let sent = Viewpoint(position: mine.position, yaw: mine.yaw).mapped(by: toGuest.inverse)
        for output in room.host.receive(room.clients[2]!.outgoing(.operate(.pose(sent.position, yaw: sent.yaw, pitch: 0, isLost: false, isHolding: false))), from: PeerID(2), now: room.now) {
            guard case .operate(let id, let input) = output else { return XCTFail("Input has to reach the rules") }
            XCTAssertEqual(id, PlayerID(2))
            _ = session.receive(input, from: id, loadout: loadout)
        }
        XCTAssertLessThan((session.state.operative(PlayerID(2))!.position - here).length, 0.001)
        XCTAssertEqual(session.state.operative(PlayerID(2))!.yaw, 0.3, accuracy: 0.001)
        for _ in 0..<300 { _ = session.update(dt: 1 / 30) }
        room.route(room.host.broadcast(session.update))
        guard case .operation(let update) = room.events[2]?.last else { return XCTFail("The guest gets the state") }
        XCTAssertEqual(update.state.foes.count, session.state.foes.count)
        XCTAssertNil(room.events[1]?.last { if case .operation = $0 { true } else { false } }, "The host's phone already knows")
        // Weapons the player does not carry do nothing.
        XCTAssertEqual(session.receive(.fire(origin: here, direction: Vec3(0, 0, -1), .atlas, spread: 0, isSteady: false), from: PlayerID(2), loadout: loadout).end, .nothing)
        XCTAssertNotEqual(session.receive(.fire(origin: here, direction: Vec3(0, 0, -1), .raptor, spread: 0, isSteady: false), from: PlayerID(2), loadout: loadout).end, .nothing)
        XCTAssertEqual(session.receive(.fire(origin: here + Vec3(9, 0, 0), direction: Vec3(0, 0, -1), .raptor, spread: 0, isSteady: false), from: PlayerID(2), loadout: loadout).end, .nothing)
    }

    func testTheFloorPlanArrivesInPieces() throws {
        var rows = [String](repeating: "#" + String(repeating: ".t#D", count: 24) + "#", count: 96)
        for i in rows.indices where i.isMultiple(of: 2) { rows[i] = String(rows[i].reversed()) }
        let map = TestRooms.map(rows), marks = [SpaceFeature(kind: .door, position: .zero, facing: Vec3(1, 0, 0), width: 0.9)]
        let pieces = LayoutPiece.split(map, marks: marks, revision: 4)
        XCTAssertGreaterThan(pieces.count, 1)
        var assembler = LayoutPiece.Assembler(), result: (map: SpaceMap, marks: [SpaceFeature])?
        XCTAssertNil(assembler.add(LayoutPiece.split(SpaceMap(), marks: [], revision: 3)[0]).flatMap { $0.map.isEmpty ? nil : $0.map })
        for piece in pieces.shuffled() {
            // Every piece fits into a frame.
            XCTAssertNoThrow(try FrameCodec.encode(Envelope(matchID: 1, sender: 0, sequence: 1, message: .layout(piece))))
            result = assembler.add(piece) ?? result
        }
        XCTAssertEqual(result?.map, map)
        XCTAssertEqual(result?.marks, marks)
        XCTAssertNil(assembler.add(LayoutPiece.split(SpaceMap(), marks: [], revision: 2)[0]), "Old plans are ignored")
    }

    func testTheMirrorFollowsTheHostSmoothly() {
        var host = OperationSession(config: .init(mode: .survival), team: [.init(id: PlayerID(1), name: "A", skill: .shield)], layout: layout, seed: 3)
        host.move(PlayerID(1), to: TestRooms.at(4, 6, y: 1.4), yaw: 0, pitch: 0)
        _ = host.start()
        var mirror = OperationMirror(config: host.state.config), worst = 0.0, gap = 0.0, last: [Int: Vec3] = [:]
        for i in 0..<1500 {
            host.state.operatives[0].health = 100
            _ = host.update(dt: 1 / 60)
            // Fifteen messages a second.
            if i.isMultiple(of: 4) { mirror.receive(host.state) }
            mirror.advance(1 / 60)
            for foe in mirror.state.foes where foe.isPresent && foe.activity != .arriving {
                if let before = last[foe.id] { worst = max(worst, (foe.position - before).length) }
                if let real = host.state.foes.first(where: { $0.id == foe.id }) { gap = max(gap, (real.position - foe.position).length) }
            }
            last = Dictionary(uniqueKeysWithValues: mirror.state.foes.map { ($0.id, $0.position) })
        }
        XCTAssertFalse(last.isEmpty)
        XCTAssertLessThan(worst, 0.12)
        XCTAssertLessThan(gap, 0.25)
        // Nothing runs away while messages are missing.
        let before = mirror.state.time
        for _ in 0..<600 { mirror.advance(1 / 60) }
        XCTAssertLessThan(mirror.state.time - before, 0.6)
    }

    func testBlocksCoverEverythingOnce() {
        for map in [TestRooms.map(TestRooms.flat), SpaceMap.practice] {
            let blocks = map.blocks()
            XCTAssertLessThan(blocks.count, 60)
            var area = 0.0
            map.forEachKnown { cell, ground, _ in
                guard case .blocked(let height) = ground else { return }
                area += 0.01
                let p = map.center(of: cell)
                let hits = blocks.filter { abs($0.position.x - p.x) < $0.size.x / 2 && abs($0.position.z - p.z) < $0.size.z / 2 }
                XCTAssertEqual(hits.count, 1)
                XCTAssertEqual(hits.first?.size.y ?? 0, height, accuracy: 0.2)
            }
            XCTAssertEqual(blocks.reduce(0) { $0 + $1.size.x * $1.size.z }, area, accuracy: 0.001)
        }
    }

    func testThePracticeRoomCanBePlayed() {
        let layout = SpaceLayout(map: .practice)
        XCTAssertEqual(layout.rooms.count, 2)
        XCTAssertGreaterThanOrEqual(layout.entries.filter { $0.kind != .opening }.count, 3)
        XCTAssertTrue(layout.isWalkable(.zero), "The player starts at the origin")
        XCTAssertGreaterThan(layout.map.freeArea, MissionPlan.minimumArea)
    }

    func testOperationsAreRecorded() throws {
        var s = OperationSession(config: .init(mode: .survival, difficulty: .hard), team: [.init(id: PlayerID(1), name: "A", skill: .shield)], layout: layout, seed: 3, firstWave: 8)
        _ = s.start()
        var progress = PlayerProgress()
        let result = s.result(for: PlayerID(1))
        XCTAssertTrue(progress.record(result))
        XCTAssertFalse(progress.record(result))
        XCTAssertEqual(progress.bestWave, 7)
        XCTAssertEqual(progress.bestScore(.init(mode: .survival, difficulty: .hard)), result.score)
        XCTAssertNil(progress.bestScore(.init(mode: .survival)))
        XCTAssertEqual(PlayerProgress.decode(try JSONEncoder().encode(progress)).bestWave, 7)
    }

    // MARK: Safety

    func testWarnsBeforeTheWall() {
        func walk(from: Vec3, velocity: Vec3, seconds: Double) -> (SafetyMonitor.Warning, Vec3)? {
            var monitor = SafetyMonitor(), p = from, now = 0.0
            while now < seconds {
                now += 1 / 60
                p += velocity * (1 / 60)
                if let warning = monitor.update(position: p, map: layout.map, now: now, dt: 1 / 60) { return (warning, p) }
            }
            return nil
        }
        let start = TestRooms.at(2, 7, y: 1.4)
        // Towards the inner wall, whose near side is at 4.5 m.
        let wall = walk(from: start, velocity: Vec3(1, 0, 0), seconds: 4)
        XCTAssertEqual(wall?.0, .obstacle)
        XCTAssertGreaterThan(4.5 - (wall?.1.x ?? 9), 0.5)
        XCTAssertNil(walk(from: start, velocity: Vec3(0.2, 0, 0), seconds: 4), "Standing and leaning is fine")
        XCTAssertEqual(walk(from: start, velocity: Vec3(2.6, 0, 0), seconds: 1)?.0, .tooFast)
        XCTAssertNil(walk(from: start, velocity: Vec3(20, 0, 0), seconds: 0.2), "A leap is not a walk")
    }

    // MARK: Radar

    func testFogLiftsOnlyWhereSomeoneCanSee() {
        var fog = FogOfWar()
        fog.reveal(from: Viewpoint(position: TestRooms.at(2, 2, y: 1.4), yaw: -.pi / 2), in: layout.map)
        XCTAssertTrue(fog.isSeen(TestRooms.at(3, 2)))
        XCTAssertTrue(fog.isSeen(TestRooms.at(7, 2)))
        XCTAssertFalse(fog.isSeen(TestRooms.at(14, 2)), "Behind the wall")
        let before = fog.revision
        fog.reveal(from: Viewpoint(position: TestRooms.at(12, 4, y: 1.4), yaw: 0), in: layout.map)
        XCTAssertGreaterThan(fog.revision, before)
        XCTAssertTrue(fog.isSeen(TestRooms.at(12, 2)))
    }

    func testMotionTrackerFindsOnlyWhatMovesWhenThePulsePasses() {
        var radar = Radar(style: .motion)
        let view = Viewpoint(position: Vec3(0, 1.5, 0))
        let near = Radar.Contact(RadarBlip(id: "a", kind: .foe, position: Vec3(0, 0, -2)))
        let still = Radar.Contact(RadarBlip(id: "b", kind: .foe, position: Vec3(1, 0, -1)), isMoving: false)
        let friend = Radar.Contact(RadarBlip(id: "c", kind: .teammate, position: Vec3(3, 0, 0)), isKnown: true)
        var seenAt: [Double] = [], pulses = 0
        for i in 0..<240 {
            let now = Double(i) / 60 + 0.001
            if radar.update([near, still, friend], view: view, now: now) { pulses += 1 }
            XCTAssertTrue(radar.blips.contains { $0.id == "c" })
            XCTAssertFalse(radar.blips.contains { $0.id == "b" })
            if radar.blips.contains(where: { $0.id == "a" && $0.strength > 0.99 }) { seenAt.append(radar.phase) }
        }
        XCTAssertEqual(pulses, 2)
        XCTAssertFalse(seenAt.isEmpty)
        for phase in seenAt { XCTAssertEqual(phase, 2.0 / 6, accuracy: 0.04) }
        XCTAssertEqual(radar.nearest ?? 0, 2, accuracy: 1e-9)
        XCTAssertNotNil(radar.alarm(now: 5))
        XCTAssertNil(radar.alarm(now: 5.1), "Not all the time")
        // A boss is always on the map, and it warns like the others.
        radar.update([Radar.Contact(RadarBlip(id: "d", kind: .boss, position: Vec3(0, 0, -1)), isKnown: true), near, friend], view: view, now: 6)
        XCTAssertEqual(radar.nearest ?? 0, 1, accuracy: 1e-9)
    }

    func testBlipsAreWhereThePlayerWouldLook() {
        let radar = Radar(style: .tactical)
        // Looking left, along -X.
        let view = Viewpoint(position: Vec3(1, 1.5, 1), yaw: .pi / 2)
        let ahead = radar.place(Vec3(-2, 0, 1), from: view)
        XCTAssertEqual(ahead.right, 0, accuracy: 1e-9)
        XCTAssertEqual(ahead.ahead, 3, accuracy: 1e-9)
        let right = radar.place(Vec3(1, 0, -1), from: view)
        XCTAssertEqual(right.right, 2, accuracy: 1e-9)
        let far = radar.place(Vec3(1, 0, 41), from: view)
        XCTAssertTrue(far.isOutside)
        XCTAssertEqual(far.right, -6, accuracy: 1e-9)
    }

    func testTacticalMapShowsOnlySpottedHostiles() {
        var s = OperationSession(config: .init(mode: .mission(.eliminate)), team: [.init(id: PlayerID(1), name: "A", skill: .radar)], layout: layout, seed: 5)
        s.move(PlayerID(1), to: TestRooms.at(2, 7, y: 1.4), yaw: .pi, pitch: 0)
        _ = s.start()
        XCTAssertFalse(s.state.foes.isEmpty)
        for i in s.state.foes.indices { s.state.foes[i].spottedUntil = -1 }
        func foes() -> Int { Radar.contacts(s.state, for: PlayerID(1), layout: layout).filter { Radar.isFoe($0.blip.kind) }.count }
        XCTAssertEqual(foes(), 0)
        s.state.foes[0].spottedUntil = s.state.time + 5
        XCTAssertEqual(foes(), 1)
        s.state.operatives[0].skillCharge = 1
        _ = s.useSkill(PlayerID(1))
        XCTAssertEqual(foes(), s.state.foes.filter(\.isPresent).count)
    }

    // MARK: Bodies

    /// Roughly a grown-up; the same proportions as the model files.
    static let rig = HumanoidRig(rest: [
        Vec3(0, 0.941, -0.007), Vec3(0, 1.028, 0.025), Vec3(0, 1.094, 0.02), Vec3(0, 1.151, 0.049), Vec3(0, 1.484, -0.009), Vec3(0, 1.568, -0.036), Vec3(0, 1.586, -0.018),
        Vec3(-0.023, 1.406, -0.028), Vec3(-0.179, 1.381, -0.008), Vec3(-0.34, 1.208, -0.023), Vec3(-0.455, 1.1, -0.184),
        Vec3(0.023, 1.406, -0.028), Vec3(0.179, 1.381, -0.008), Vec3(0.34, 1.208, -0.023), Vec3(0.455, 1.1, -0.184),
        Vec3(-0.118, 0.909, 0.004), Vec3(-0.154, 0.53, -0.027), Vec3(-0.173, 0.068, 0.003), Vec3(-0.176, 0.01, -0.126),
        Vec3(0.118, 0.909, 0.004), Vec3(0.154, 0.53, -0.027), Vec3(0.173, 0.068, 0.003), Vec3(0.176, 0.01, -0.126)
    ])!

    func testBodiesStandOnTheFloorInEveryActivity() {
        let animator = HumanoidAnimator(rig: Self.rig)
        for manner in [HumanoidAnimator.Manner.shambler, .mourner, .sprinter, .bloater, .screamer, .riot, .goliath, .matriarch, .armed, .hostage] {
            for activity in [Foe.Activity.idle, .walking, .windingUp, .striking, .screaming, .charging, .stunned, .hiding, .shooting, .dead] {
                for step in 0..<12 {
                    var input = HumanoidAnimator.Input(manner: manner)
                    input.activity = activity
                    input.stride = Double(step) * 0.17
                    input.pace = 0.8
                    input.time = Double(step) * 0.3
                    input.age = Double(step) * 0.2
                    input.progress = Double(step) / 11
                    let pose = animator.pose(input)
                    let low = HumanoidJoint.allCases.map { pose.world($0, Self.rig).position }
                    XCTAssertTrue(low.allSatisfy(\.isFinite), "\(manner) \(activity)")
                    XCTAssertGreaterThan(low.map(\.y).min() ?? -1, -0.03, "\(manner) \(activity) is in the floor")
                    XCTAssertLessThan(low.map(\.y).min() ?? 9, 0.12, "\(manner) \(activity) floats")
                    if activity == .dead, step == 11 { XCTAssertLessThan(pose.world(.head, Self.rig).position.y, 0.5) }
                }
            }
        }
    }

    func testBodiesMoveWithoutJumping() {
        let animator = HumanoidAnimator(rig: Self.rig)
        for manner in [HumanoidAnimator.Manner.shambler, .sprinter, .goliath, .armed] {
            var last: HumanoidPose?
            for i in 0..<240 {
                var input = HumanoidAnimator.Input(manner: manner)
                input.time = Double(i) / 60
                input.pace = manner == .sprinter ? 1.9 : 0.6
                input.stride = input.time * input.pace
                input.activity = .walking
                let pose = animator.pose(input)
                if let last {
                    for joint in HumanoidJoint.allCases {
                        XCTAssertLessThan((pose.world(joint, Self.rig).position - last.world(joint, Self.rig).position).length, 0.11, "\(manner) \(joint) at \(i)")
                    }
                }
                last = pose
            }
        }
    }

    func testHandsHoldTheWeapon() throws {
        let animator = HumanoidAnimator(rig: Self.rig)
        for (aims, pitch) in [(true, 0.0), (true, 0.5), (false, 0)] {
            var input = HumanoidAnimator.Input(manner: .armed)
            input.isAiming = aims
            input.aimPitch = pitch
            let pose = animator.pose(input), weapon = try XCTUnwrap(pose.weapon)
            for hand in [HumanoidJoint.handL, .handR] {
                XCTAssertLessThan((pose.world(hand, Self.rig).position - weapon.position).length, 0.30)
            }
            if aims { XCTAssertEqual(weapon.turn.act(Vec3(0, 0, -1)).y, sin(pitch), accuracy: 0.001) }
        }
    }

    // MARK: Sights

    func testSightsMatchTheirWeapons() {
        let catalog = WeaponCatalog.standard
        XCTAssertEqual(catalog.all.filter { $0.sight == .scope }.map(\.id).sorted { $0.rawValue < $1.rawValue }, [.lynx, .raptor])
        for weapon in catalog.all {
            XCTAssertEqual(weapon.lens != nil, weapon.sight == .scope)
            XCTAssertEqual(weapon.aimZoom > 1, weapon.sight == .scope)
            let scoped = weapon.fitted(with: Fitting([.scope]))
            XCTAssertEqual(scoped.sight, .scope)
            XCTAssertGreaterThanOrEqual(scoped.aimZoom, 2.5)
            XCTAssertLessThanOrEqual(scoped.aimZoom, 6)
            let quick = weapon.fitted(with: Fitting([.quickSight]))
            XCTAssertNotEqual(quick.sight, .iron)
            XCTAssertLessThan(quick.aimDuration, weapon.aimDuration)
            for w in [weapon, scoped, quick] {
                guard let lens = w.lens else { continue }
                // The eye is behind the lens, and the lens fills a good part of the screen but not all of it.
                let distance = w.eyeDistance - lens.offset
                XCTAssertGreaterThan(distance, 0.03, w.name)
                XCTAssertTrue((0.12...0.30).contains(lens.radius / distance), "\(w.name): \(lens.radius / distance)")
            }
        }
    }

    func testAimingPutsTheSightsInTheMiddle() {
        for weapon in WeaponCatalog.standard.all {
            var animator = WeaponAnimator(definition: weapon), pose = ViewModelPose()
            for i in 0..<240 { pose = animator.update(.init(state: .idle, isAiming: true), now: Double(i) / 60, dt: 1 / 60) }
            XCTAssertEqual(pose.position.x, 0, accuracy: 0.0008)
            XCTAssertEqual(pose.position.y, 0, accuracy: 0.0008)
            XCTAssertEqual(pose.position.z, -weapon.eyeDistance, accuracy: 0.002)
            XCTAssertEqual(pose.pitch, 0, accuracy: 0.004)
            XCTAssertEqual(pose.yaw, 0, accuracy: 0.004)
        }
    }
}
