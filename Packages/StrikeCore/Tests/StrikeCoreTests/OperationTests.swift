import XCTest
@testable import StrikeCore

final class OperationTests: XCTestCase {
    private let me = PlayerID(1), friend = PlayerID(2)
    private let flat = SpaceLayout(map: TestRooms.map(TestRooms.flat))
    private let small = SpaceLayout(map: TestRooms.map(TestRooms.small))
    private let rifle = WeaponCatalog.standard[.vx4]

    private func session(_ mode: OperationMode, _ layout: SpaceLayout? = nil, difficulty: RaidDifficulty = .normal, team: Int = 1, skill: SkillID = .shield, seed: UInt64 = 7, wave: Int = 1,
                         at place: Vec3? = nil) -> OperationSession {
        let layout = layout ?? flat
        var s = OperationSession(config: .init(mode: mode, difficulty: difficulty), team: (0..<team).map { .init(id: PlayerID(UInt8($0 + 1)), name: "P\($0 + 1)", skill: skill) }, layout: layout, seed: seed, firstWave: wave)
        for i in 0..<team { s.move(PlayerID(UInt8(i + 1)), to: (place ?? TestRooms.at(4, 6, y: 1.4)) + Vec3(Double(i) * 0.8, 0, 0), yaw: 0, pitch: 0) }
        return s
    }

    /// Lets time pass and collects what happens.
    @discardableResult
    private func run(_ s: inout OperationSession, _ seconds: Double, step: Double = 1.0 / 30, until stop: (OperationSession, [OperationEvent]) -> Bool = { _, _ in false },
                     each: (inout OperationSession) -> [OperationEvent] = { _ in [] }) -> [OperationEvent] {
        var all: [OperationEvent] = []
        for _ in 0..<Int(seconds / step) {
            let new = each(&s) + s.update(dt: step)
            all += new
            if s.state.isOver || stop(s, new) { break }
        }
        return all
    }

    /// Turns to a point and fires at it.
    private func shoot(_ s: inout OperationSession, at target: Vec3, by id: PlayerID? = nil, silenced: Bool = false) -> [OperationEvent] {
        let id = id ?? me
        guard let o = s.state.operative(id) else { return [] }
        let way = target - o.position
        s.move(id, to: o.position, yaw: way.heading, pitch: atan2(way.y, way.flat.length))
        return s.fire(by: id, ray: Ray(origin: o.position, direction: way), weapon: rifle, isSilenced: silenced).events
    }

    /// Shoots at the nearest foe it can see, about as fast as the rifle fires.
    private func gunner(_ id: PlayerID, every: Int = 4) -> (inout OperationSession) -> [OperationEvent] {
        var frame = 0
        return { s in
            frame += 1
            guard frame.isMultiple(of: every), let o = s.state.operative(id) else { return [] }
            let foe = s.state.foes.filter { $0.isPresent && s.layout.map.isClear(from: o.position, to: $0.chest) }.min { ($0.position - o.position).length < ($1.position - o.position).length }
            guard let foe else { return [] }
            return self.shoot(&s, at: foe.weakPoint?.center ?? foe.chest, by: id)
        }
    }

    // MARK: Survival

    func testInfectedComeThroughRealDoorsAndWindows() {
        var s = session(.survival)
        XCTAssertEqual(s.start(), [.waveStarted(1, boss: nil)])
        let events = run(&s, 25)
        let breaches = events.compactMap { if case .breach(let at, _, _) = $0 { at } else { nil } }
        XCTAssertGreaterThan(breaches.count, 2)
        for place in breaches { XCTAssertTrue(flat.entries.contains { ($0.position - place).length < 0.01 }) }
    }

    func testUITestsCanKeepThePlayerOnTheirFeet() {
        for cannotFall in [false, true] {
            var s = session(.survival)
            s.cannotFall = cannotFall
            _ = s.start()
            let events = run(&s, 240)
            XCTAssertTrue(events.contains { if case .hurt = $0 { true } else { false } })
            XCTAssertEqual(s.state.isOver, !cannotFall)
        }
    }

    func testDoorwaysBetweenRoomsOpenTowardsThePlayer() {
        for player in [TestRooms.at(2, 1, y: 1.4), TestRooms.at(15, 7, y: 1.4)] {
            var count = 0
            for seed in 1...3 as ClosedRange<UInt64> {
                var s = session(.survival, seed: seed, at: player)
                _ = s.start()
                for case .breach(let at, let facing, _) in run(&s, 20) where abs(at.x - 4.75) < 0.6 {
                    count += 1
                    XCTAssertGreaterThan(facing.x * (player.x - at.x), 0, "Stepped out backwards")
                }
            }
            XCTAssertGreaterThan(count, 0)
        }
    }

    func testInfectedWalkAroundWallsToThePlayer() {
        // The player is in the left room, they come from everywhere.
        var s = session(.survival, at: TestRooms.at(2, 1, y: 1.4))
        _ = s.start()
        var nearest = 99.0
        run(&s, 60, until: { s, _ in
            for f in s.state.foes where f.activity == .walking {
                nearest = min(nearest, (f.position - s.state.operatives[0].position).flat.length)
                if s.layout.map.ground(SpaceMap.cell(at: f.position)) != .free { XCTFail("Walked into \(s.layout.map.ground(SpaceMap.cell(at: f.position)))"); return true }
            }
            return s.state.operatives[0].condition != .up
        })
        XCTAssertLessThan(nearest, 1.2)
        XCTAssertGreaterThan(nearest, 0.85, "Close enough to scare, far enough to be seen")
    }

    func testAloneYouGetUpOnceAndThenLose() {
        var s = session(.survival, at: TestRooms.at(4, 6, y: 1.4))
        _ = s.start()
        let events = run(&s, 600)
        XCTAssertEqual(events.filter { $0 == .down(me) }.count, 2)
        XCTAssertEqual(events.filter { $0 == .revived(me, by: nil) }.count, 1)
        XCTAssertEqual(s.state.phase, .lost(.teamDown))
        XCTAssertGreaterThan(s.result(for: me).duration, 5)
    }

    func testWavesLeadToTheGoliath() {
        var s = session(.survival, difficulty: .normal)
        s.crowdLimit = 14
        _ = s.start()
        let shoot = gunner(me)
        var bosses: [FoeKind] = [], waves = 0
        let events = run(&s, 900, until: { s, _ in s.state.wave == 6 }, each: { s in
            // Always healthy: this is about the course of events.
            s.state.operatives[0].health = 100
            for boon in s.state.operatives[0].offer.prefix(1) { XCTAssertTrue(s.choose(boon, by: self.me)) }
            return shoot(&s)
        })
        for event in events {
            if case .waveStarted(_, let boss) = event {
                waves += 1
                if let boss { bosses.append(boss) }
            }
        }
        XCTAssertEqual(waves, 5, "The first one came with start()")
        XCTAssertEqual(bosses, [.goliath])
        XCTAssertTrue(events.contains { if case .died(_, .goliath, _, _, _) = $0 { true } else { false } })
        XCTAssertTrue(events.contains(.boonsOffered))
        XCTAssertGreaterThan(s.result(for: me).coins, 30)
        XCTAssertEqual(s.result(for: me).wavesCleared, 5)
    }

    func testMatriarchVanishesAndComesBack() {
        var s = session(.survival, wave: 10)
        XCTAssertEqual(s.start(), [.waveStarted(10, boss: .matriarch)])
        var places: Set<Cell> = []
        run(&s, 60, until: { _, _ in places.count >= 3 }, each: { s in
            s.state.operatives[0].health = 100
            if let boss = s.state.boss, boss.activity == .vanished { places.insert(SpaceMap.cell(at: boss.position)) }
            return []
        })
        XCTAssertGreaterThanOrEqual(places.count, 2)
    }

    func testWavesGrowAndHoldEnoughKinds() {
        var generator = SeededGenerator(seed: 3)
        func cost(_ list: [FoeKind]) -> Int { list.reduce(0) { $0 + $1.traits.cost } }
        let first = OperationSession.composition(wave: 1, difficulty: .normal, team: 1, using: &generator)
        let ninth = OperationSession.composition(wave: 9, difficulty: .normal, team: 1, using: &generator)
        let together = OperationSession.composition(wave: 9, difficulty: .normal, team: 2, using: &generator)
        XCTAssertLessThan(cost(first), cost(ninth))
        XCTAssertLessThan(cost(ninth), cost(together))
        XCTAssertTrue(Set(first).isSubset(of: [.shambler, .mourner]))
        XCTAssertGreaterThanOrEqual(Set(ninth).count, 4)
        XCTAssertFalse(ninth.contains(where: \.isSoldier))
    }

    func testIncidentsHappen() {
        var kinds: Set<Incident.Kind> = []
        for seed in 1...10 {
            var s = session(.survival, seed: UInt64(seed), wave: 3)
            _ = s.start()
            for event in run(&s, 14, each: { s in s.state.operatives[0].health = 100; return [] }) { if case .incident(let kind) = event { kinds.insert(kind) } }
        }
        XCTAssertGreaterThanOrEqual(kinds.count, 2)
    }

    // MARK: Shooting

    private func alone(_ kind: FoeKind, at place: Vec3, facing: Vec3? = nil) -> OperationSession {
        var s = session(.survival)
        _ = s.start()
        s.queue = []
        s.state.phase = .fighting
        let id = s.add(kind, at: place)
        let i = s.state.foes.firstIndex { $0.id == id } ?? 0
        s.state.foes[i].yaw = (facing ?? (s.state.operatives[0].position - place)).heading
        return s
    }

    func testRealFurnitureStopsShots() {
        // Behind the wall between the rooms.
        var s = alone(.shambler, at: TestRooms.at(11, 6))
        let (end, events) = s.fire(by: me, ray: Ray(origin: TestRooms.at(4, 6, y: 1.4), direction: Vec3(1, -0.05, 0)), weapon: rifle)
        guard case .surface(let point) = end else { return XCTFail("Went through the wall") }
        XCTAssertEqual(point.x, 4.5, accuracy: 0.15)
        XCTAssertTrue(events.isEmpty)
    }

    func testHeadsCountMoreAndArmourProtectsTheFront() {
        func damage(_ kind: FoeKind, _ zone: (Foe) -> Vec3, facing: Vec3? = nil) -> (Int, Foe.Zone)? {
            var s = alone(kind, at: TestRooms.at(7, 2), facing: facing)
            for event in shoot(&s, at: zone(s.state.foes[0])) { if case .hit(_, _, let d, let z, _, _) = event { return (d, z) } }
            return nil
        }
        let body = damage(.shambler) { $0.chest }, head = damage(.shambler) { $0.head }
        XCTAssertEqual(body?.1, .body)
        XCTAssertEqual(head?.1, .head)
        XCTAssertGreaterThan(head?.0 ?? 0, (body?.0 ?? 0) * 2)
        let front = damage(.riot) { $0.chest }, back = damage(.riot, { $0.chest }, facing: Vec3(0, 0, -1))
        XCTAssertGreaterThan(back?.0 ?? 0, (front?.0 ?? 99) * 2)
        XCTAssertEqual(damage(.goliath) { $0.weakPoint?.center ?? .zero }?.1, .weakPoint)
        XCTAssertEqual(damage(.shambler) { $0.position + Vec3(0, 0.4, 0) }?.1, .legs)
    }

    func testLegShotsMakeThemCrawl() {
        // Not across the table, which would stop the shots.
        var s = alone(.shambler, at: TestRooms.at(7, 2))
        var events: [OperationEvent] = []
        for _ in 0..<4 where s.state.foes[0].isAlive && !s.state.foes[0].isCrawling { events += shoot(&s, at: s.state.foes[0].position + Vec3(0, 0.35, 0)) }
        XCTAssertTrue(s.state.foes[0].isCrawling)
        XCTAssertTrue(events.contains { if case .crippled = $0 { true } else { false } })
        XCTAssertTrue(s.state.foes[0].isAlive)
    }

    func testBloaterTakesItsNeighboursAlong() {
        var s = alone(.bloater, at: TestRooms.at(4, 1))
        s.add(.shambler, at: TestRooms.at(5, 1))
        var events: [OperationEvent] = []
        for _ in 0..<40 where s.state.foes.contains(where: { $0.kind == .bloater && $0.isAlive }) { events += shoot(&s, at: s.state.foes[0].chest) }
        XCTAssertTrue(events.contains { if case .died(_, .shambler, _, _, _) = $0 { true } else { false } })
        XCTAssertEqual(s.state.hazards.first?.kind, .poison)
    }

    func testBossesWarnBeforeTheyStrikeAndCanBeDodged() {
        var s = alone(.goliath, at: TestRooms.at(4, 2))
        var warnedAt: TimeInterval?, hurtAt: TimeInterval?
        run(&s, 20, until: { s, events in
            for e in events {
                if case .windUp = e, warnedAt == nil { warnedAt = s.state.time }
                if case .hurt = e, hurtAt == nil { hurtAt = s.state.time }
            }
            return hurtAt != nil
        })
        XCTAssertGreaterThan((hurtAt ?? 0) - (warnedAt ?? 99), 0.7)
    }

    // MARK: Team

    func testAFriendHelpsYouUp() {
        var s = session(.survival, team: 2)
        _ = s.start()
        s.queue = [.shambler]
        s.nextSpawn = 1e6
        s.state.operatives[0].health = 0
        XCTAssertTrue(s.update(dt: 0.03).contains(.down(me)))
        XCTAssertEqual(s.state.phase, .fighting)
        s.hold(friend, true)
        let events = run(&s, 6, until: { s, _ in s.state.operatives[0].condition == .up })
        XCTAssertTrue(events.contains(.revived(me, by: friend)))
        XCTAssertEqual(s.state.operatives[0].health, 45)
        XCTAssertEqual(s.result(for: friend).revives, 1)
    }

    func testWithoutHelpYouAreOutUntilTheNextWave() {
        var s = session(.survival, team: 2)
        _ = s.start()
        s.queue = [.shambler]
        s.nextSpawn = 1e6
        s.state.operatives[0].health = 0
        XCTAssertTrue(run(&s, 40).contains(.out(me)))
        s.queue = []
        XCTAssertTrue(run(&s, 1).contains(.revived(me, by: nil)))
        XCTAssertEqual(s.state.operatives[0].condition, .up)
    }

    func testTheTeamLosesWhenNobodyIsLeft() {
        var s = session(.survival, team: 2)
        _ = s.start()
        s.state.operatives[0].health = 0
        s.state.operatives[1].health = 0
        XCTAssertTrue(s.update(dt: 0.03).contains(.lost(.teamDown)))
    }

    func testNobodyAttacksSomeoneWhosePhoneIsLost() {
        var s = session(.survival)
        _ = s.start()
        let events = run(&s, 40, each: { s in s.move(self.me, to: .zero, yaw: 0, pitch: 0, isLost: true); return [] })
        XCTAssertFalse(events.contains { if case .hurt = $0 { true } else { false } })
    }

    func testSuppliesArePickedUpByWalkingOrReaching() {
        var s = session(.survival)
        _ = s.start()
        s.queue = [.shambler]
        s.nextSpawn = 1e6
        s.state.operatives[0].health = 40
        s.state.supplies = [Supply(id: 900, kind: .medkit, position: TestRooms.at(4, 6), expiresAt: 99), Supply(id: 901, kind: .ammo, position: TestRooms.at(4, 3), expiresAt: 99)]
        XCTAssertTrue(s.update(dt: 0.03).contains(.taken(me, .medkit)))
        XCTAssertEqual(s.state.operatives[0].health, 85)
        XCTAssertEqual(s.state.operatives[0].interaction?.kind, .take)
        s.hold(me, true)
        XCTAssertTrue(run(&s, 1).contains(.taken(me, .ammo)))
    }

    // MARK: Missions

    /// Walks to every objective and does what it asks for, without shooting anyone.
    private func complete(_ kind: MissionKind, _ layout: SpaceLayout, seed: UInt64, start: Vec3) -> (OperationState.Phase, String) {
        var s = session(.mission(kind), layout, seed: seed, at: start)
        _ = s.start()
        var route: [Vec3] = [], goal: Vec3?
        run(&s, 900, step: 0.05, each: { s in
            s.state.operatives[0].health = 100
            // The guards are taken out from afar; this is about whether every place can be reached.
            for i in s.state.foes.indices where s.state.foes[i].isPresent { _ = s.wound(s.state.foes[i].id, damage: 9999, at: .zero, zone: .legs, from: Vec3(1, 0, 0), by: self.me) }
            guard let mission = s.state.mission, let next = mission.objectives.first(where: { !$0.isDone && $0.position != nil }), let place = next.position else { return [] }
            var o = s.state.operatives[0].position
            if goal != place {
                guard let path = s.layout.path(from: o, to: place) else {
                    XCTFail("\(kind) \(seed): no way to \(next.kind)")
                    return []
                }
                route = path
                goal = place
            }
            if let way = route.first {
                let gap = (way - o).flat
                if gap.length < 0.1 { route.removeFirst() } else { o = o + gap.normalized * min(gap.length, 0.05 * 1.2) }
            }
            // Never so far ahead that the hostage loses touch.
            s.move(self.me, to: o, yaw: 0, pitch: 0)
            s.hold(self.me, true)
            return []
        })
        return (s.state.phase, "\(s.state.mission.map { "\($0.stage) \($0.title) \($0.objectives)" } ?? "")")
    }

    private func completeEverywhere(_ kinds: [MissionKind]) {
        let open = SpaceLayout(map: .openField(around: Vec3(0, 1.4, 0), floor: 0, radius: 2))
        for kind in kinds {
            for (layout, start) in [(flat, TestRooms.at(4, 6, y: 1.4)), (small, TestRooms.at(3, 3, y: 1.4)), (open, Vec3(0, 1.4, 0))] {
                for seed in [1, 2] as [UInt64] {
                    let (phase, state) = complete(kind, layout, seed: seed, start: start)
                    XCTAssertEqual(phase, .won, "\(kind) seed \(seed): \(state)")
                }
            }
        }
    }

    // One test each, so they run side by side.
    func testRescueCanBeCompletedInEveryRoom() { completeEverywhere([.rescue, .stealth]) }
    func testHuntsCanBeCompletedInEveryRoom() { completeEverywhere([.eliminate, .intel]) }
    func testRunsCanBeCompletedInEveryRoom() { completeEverywhere([.evacuate, .salvage]) }
    func testUplinkCanBeCompletedInEveryRoom() { completeEverywhere([.defend]) }
    func testCampaignCanBeCompletedInEveryRoom() { completeEverywhere([.campaign]) }

    func testMissionsDifferFromRunToRun() {
        func plan(_ seed: UInt64) -> MissionPlan {
            var generator = SeededGenerator(seed: seed)
            return MissionPlan(kind: .campaign, difficulty: .normal, layout: flat, start: TestRooms.at(4, 6), using: &generator)
        }
        XCTAssertEqual(plan(4), plan(4))
        XCTAssertEqual(Set((1...12).map { plan($0).stages.map(\.kind).map(\.rawValue).joined() }).count > 3, true)
        XCTAssertNotEqual(plan(4).stages.first?.objectives.first?.position, plan(5).stages.first?.objectives.first?.position)
        for seed in 1...12 as ClosedRange<UInt64> { XCTAssertGreaterThanOrEqual(plan(seed).stages.count, 3) }
    }

    func testTimedMissionFailsWhenTimeRunsOut() {
        var s = session(.mission(.evacuate))
        _ = s.start()
        XCTAssertNotNil(s.state.mission?.deadline)
        run(&s, 400, step: 0.1, each: { s in s.state.operatives[0].health = 100; return [] })
        XCTAssertEqual(s.state.phase, .lost(.timeUp))
    }

    func testShootingTheHostageLosesTheMission() {
        var s = session(.mission(.rescue))
        _ = s.start()
        s.state.foes = []
        s.state.mission?.hostage?.position = TestRooms.at(4, 2)
        for _ in 0..<3 { XCTAssertEqual(shoot(&s, at: TestRooms.at(4, 2, y: 0.7)), [.hostageHurt]) }
        XCTAssertTrue(s.update(dt: 0.03).contains(.lost(.hostageLost)))
    }

    // MARK: Soldiers

    private func guarded(at place: Vec3, facing: Vec3, kind: FoeKind = .vanta, player: Vec3) -> OperationSession {
        var s = session(.mission(.stealth), difficulty: .hard, at: player)
        _ = s.start()
        s.state.foes = []
        s.minds = [:]
        s.add(kind, at: place, route: [])
        s.state.foes[0].yaw = facing.heading
        return s
    }

    func testSoldiersDoNotSeeThroughWallsOrBehindThem() {
        // Behind its back.
        var s = guarded(at: TestRooms.at(4, 2), facing: Vec3(0, 0, -1), player: TestRooms.at(4, 7, y: 1.4))
        run(&s, 5)
        XCTAssertEqual(s.state.foes[0].awareness, .calm)
        // In the next room, looking at the wall.
        s = guarded(at: TestRooms.at(12, 7), facing: Vec3(-1, 0, 0), player: TestRooms.at(4, 7, y: 1.4))
        run(&s, 5)
        XCTAssertEqual(s.state.foes[0].awareness, .calm)
        // Right in front.
        s = guarded(at: TestRooms.at(4, 2), facing: Vec3(0, 0, 1), player: TestRooms.at(4, 7, y: 1.4))
        let events = run(&s, 8, each: { s in s.state.operatives[0].health = 100; return [] })
        XCTAssertTrue(events.contains { if case .spotted = $0 { true } else { false } })
        XCTAssertTrue(events.contains(.alarm))
        XCTAssertTrue(events.contains { if case .gunshot = $0 { true } else { false } })
        XCTAssertEqual(s.state.mission?.isSilent, false)
    }

    func testNoiseBringsThemAndQuietWeaponsDoNot() {
        for (silenced, expected) in [(true, Foe.Awareness.calm), (false, .curious)] {
            var s = guarded(at: TestRooms.at(12, 7), facing: Vec3(1, 0, 0), player: TestRooms.at(2, 7, y: 1.4))
            _ = shoot(&s, at: TestRooms.at(2, 1), silenced: silenced)
            run(&s, 0.3)
            XCTAssertEqual(s.state.foes[0].awareness, expected)
        }
    }

    func testTheyLoseTrackAndCalmDownAgain() {
        var s = guarded(at: TestRooms.at(4, 2), facing: Vec3(0, 0, 1), player: TestRooms.at(4, 6, y: 1.4))
        run(&s, 10, until: { s, _ in s.state.foes[0].awareness == .fighting })
        XCTAssertEqual(s.state.foes[0].awareness, .fighting)
        // Gone without a trace.
        var seen: Set<Foe.Awareness> = []
        run(&s, 60, until: { s, _ in s.state.foes.isEmpty || seen.contains(.calm) }, each: { s in
            s.reinforceAt = nil
            s.state.operatives[0].isLost = true
            seen.insert(s.state.foes[0].awareness)
            return []
        })
        XCTAssertTrue(seen.isSuperset(of: [.searching, .calm]))
    }

    func testSoldiersUseRealCoverApartFromEachOther() {
        var s = session(.mission(.eliminate), difficulty: .hard, at: TestRooms.at(1, 7, y: 1.4))
        _ = s.start()
        s.state.foes = []
        s.minds = [:]
        for x in [6, 7, 8] { s.add(.vanta, at: TestRooms.at(x, 1)) }
        for i in s.state.foes.indices { s.alert(i, to: s.state.operatives[0].position) }
        var hidden = 0, apart = true
        run(&s, 40, each: { s in
            s.state.operatives[0].health = 100
            let now = s.time
            for id in s.state.foes.map(\.id) { s.minds[id]?.suspicion = 1; s.minds[id]?.lastSeenAt = now }
            let hiding = s.state.foes.filter { $0.activity == .hiding }
            hidden += hiding.count
            for a in hiding { for b in hiding where a.id < b.id && (a.position - b.position).length < 0.3 { apart = false } }
            return []
        })
        XCTAssertGreaterThan(hidden, 30)
        XCTAssertTrue(apart)
    }

    func testRealWallsStopTheirShots() {
        var s = session(.survival, at: TestRooms.at(4, 6, y: 1.4))
        _ = s.start()
        s.queue = [.shambler]
        s.nextSpawn = 1e6
        s.state.shots = [FoeShot(id: 1, kind: .round, position: TestRooms.at(12, 6, y: 1.3), velocity: Vec3(-8, 0, 0), damage: 20)]
        let events = run(&s, 2)
        XCTAssertEqual(s.state.operatives[0].health, 100)
        XCTAssertTrue(events.contains { if case .impact = $0 { true } else { false } })
        s.state.shots = [FoeShot(id: 2, kind: .round, position: TestRooms.at(7, 6, y: 1.3), velocity: Vec3(-8, 0, 0), damage: 20)]
        XCTAssertTrue(run(&s, 1).contains { if case .hurt = $0 { true } else { false } })
    }

    // MARK: Safety

    func testNonsenseFromTheNetworkIsIgnored() {
        var s = session(.survival)
        _ = s.start()
        s.move(me, to: Vec3(.nan, 0, 0), yaw: 0, pitch: 0)
        XCTAssertTrue(s.state.operatives[0].position.isFinite)
        XCTAssertTrue(s.throwGadget(.frag, by: me, origin: Vec3(50, 0, 0), velocity: .zero).isEmpty)
        XCTAssertTrue(s.throwGadget(.frag, by: me, origin: s.state.operatives[0].position, velocity: Vec3(500, 0, 0)).isEmpty)
        XCTAssertFalse(s.choose(.leech, by: me))
        XCTAssertEqual(s.fire(by: PlayerID(9), ray: Ray(origin: .zero, direction: Vec3(1, 0, 0)), weapon: rifle).end, .nothing)
        XCTAssertTrue(s.update(dt: .nan).isEmpty)
    }

    func testStateFitsIntoAMessageAndSurvivesTheTrip() throws {
        var s = session(.survival, difficulty: .nightmare, team: 4, wave: 14)
        s.crowdLimit = 16
        _ = s.start()
        run(&s, 20, each: { s in for i in 0..<4 { s.state.operatives[i].health = 100 }; return [] })
        XCTAssertGreaterThan(s.state.foes.count, 8)
        let data = try JSONEncoder().encode(s.state)
        XCTAssertLessThan(data.count, 40_000)
        // Positions lose digits nobody can see, but only once.
        let received = try JSONDecoder().decode(OperationState.self, from: data)
        XCTAssertEqual(try JSONDecoder().decode(OperationState.self, from: JSONEncoder().encode(received)), received)
        XCTAssertEqual(received.foes.map(\.id), s.state.foes.map(\.id))
        for (a, b) in zip(received.foes, s.state.foes) { XCTAssertLessThan((a.position - b.position).length, 0.0001) }
    }

    func testAllKindsAreReachableByTheRules() {
        for kind in FoeKind.allCases {
            let t = kind.traits
            XCTAssertFalse(t.name.isEmpty)
            XCTAssertGreaterThan(t.health, 0)
            XCTAssertGreaterThan(t.windUp, 0.3, "Every attack is announced")
        }
    }
}
