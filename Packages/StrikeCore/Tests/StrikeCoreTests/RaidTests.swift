import XCTest
@testable import StrikeCore

final class RaidTests: XCTestCase {
    /// Plays a raid like a decent player: turns to the most urgent enemy, misses now and then, reloads and side-steps.
    private struct Player {
        var raid: RaidSession
        var weapon: WeaponStateMachine
        var position = Vec3(0, 1.4, 0)
        var aim = Vec3(0, 0, -1)
        var now = 100.0
        var events: [RaidEvent] = []
        var accuracy: Double
        var random: SeededGenerator
        var weakest = 100.0

        init(_ map: RaidMap, _ difficulty: RaidDifficulty, seed: UInt64, accuracy: Double, loadout: Loadout = Loadout()) {
            raid = RaidSession(map: map, difficulty: difficulty, skill: loadout.skill, seed: seed)
            weapon = WeaponStateMachine(loadout: loadout, now: 90)
            weapon.update(now: 99)
            random = SeededGenerator(seed: seed &+ 7)
            self.accuracy = accuracy
        }

        mutating func play(limit: TimeInterval) {
            events += raid.start()
            let dt = 1.0 / 60
            while !raid.isOver, now < 100 + limit {
                now += dt
                if case .choosing(let boons) = raid.phase {
                    events += raid.choose(boons[0])
                    weapon.refill()
                }
                let bolt = raid.projectiles.filter { $0.canBeShot && ($0.position - position).length < 1.6 }.first
                let target = bolt?.position ?? raid.monsters.filter { $0.activity != .arriving }.min { urgency($0) < urgency($1) }.map { $0.weakPoint?.center ?? $0.position }
                if let target {
                    // Turning takes time.
                    let wanted = (target - position).normalized, step = (wanted - aim)
                    aim = (aim + step * min(1, 3.2 * dt / max(0.001, step.length))).normalized
                    if step.length < 0.05 {
                        weapon.update(now: now)
                        for case .fired in weapon.fire(now: now) {
                            let miss = Double.random(in: 0...1, using: &random) > accuracy ? 0.35 : 0
                            events += raid.fire(ray: Ray(origin: position, direction: aim + Vec3(miss, miss, 0)), weapon: weapon.definition).events
                        }
                        if weapon.state == .empty { _ = weapon.reload(now: now) }
                    }
                }
                weapon.update(now: now)
                if raid.skillCharge >= 1 { events += raid.useSkill() }
                // Sways a little from side to side.
                position.x = sin(now * 0.9) * 0.15
                events += raid.update(player: position, yaw: atan2(-aim.x, -aim.z), floor: 0, dt: dt)
                weakest = min(weakest, raid.health)
            }
        }

        private func urgency(_ m: Monster) -> Double { (m.position - position).length + (m.kind == .mender ? -1 : 0) + (m.kind.isBoss ? 5 : 0) }
    }

    func testUITestsCanKeepThePlayerOnTheirFeet() {
        for cannotFall in [false, true] {
            var raid = RaidSession(map: .hive, difficulty: .normal, skill: .shield, seed: 3)
            raid.cannotFall = cannotFall
            _ = raid.start()
            var isHurt = false
            for _ in 0..<(120 * 30) where !raid.isOver {
                for case .playerHurt in raid.update(player: Vec3(0, 1.4, 0), yaw: 0, floor: 0, dt: 1.0 / 30) { isHurt = true }
            }
            XCTAssertTrue(isHurt)
            XCTAssertEqual(raid.isOver, !cannotFall)
        }
    }

    func testADecentPlayerClearsTheNormalRaids() {
        for map in [RaidMap.scrapyard, .hive] {
            var wins = 0, coins = 0, seconds = 0.0
            for seed in 1...8 {
                var player = Player(map, .normal, seed: UInt64(seed), accuracy: 0.55)
                player.play(limit: 1200)
                XCTAssertTrue(player.raid.isOver, "\(map) \(seed) stopped in wave \(player.raid.wave)")
                let result = player.raid.result
                wins += result.isCleared ? 1 : 0
                coins += result.isCleared ? result.coins : 0
                seconds += result.duration
                print("\(map) seed \(seed): \(result.isCleared ? "won" : "lost in \(player.raid.wave)"), \(Int(result.duration)) s, \(result.coins) coins, score \(result.score), combo \(result.bestCombo), lowest health \(Int(player.weakest))")
                XCTAssertEqual(player.events.filter { $0 == .won || $0 == .lost }.count, 1)
            }
            XCTAssertGreaterThanOrEqual(wins, 5, "\(map) is too hard")
            XCTAssertTrue((150...350).contains(coins / max(1, wins)), "\(map) pays \(coins / max(1, wins))")
            XCTAssertTrue((120...600).contains(seconds / 8), "\(map) takes \(seconds / 8) s")
        }
    }

    func testStandingStillLoses() {
        for difficulty in RaidDifficulty.allCases {
            var raid = RaidSession(map: .scrapyard, difficulty: difficulty, skill: .shield, seed: 3)
            _ = raid.start()
            var events: [RaidEvent] = []
            for _ in 0..<(60 * 240) where !raid.isOver { events += raid.update(player: Vec3(0, 1.4, 0), yaw: 0, floor: 0, dt: 1.0 / 60) }
            XCTAssertEqual(raid.phase, .lost)
            XCTAssertEqual(events.contains(.secondWind), difficulty != .nightmare)
            XCTAssertFalse(raid.result.isCleared)
            XCTAssertEqual(raid.result.wavesCleared, 0)
        }
    }

    func testEndlessKeepsGrowing() {
        var player = Player(.endless, .normal, seed: 5, accuracy: 0.9, loadout: Loadout(primary: .atlas))
        player.play(limit: 900)
        XCTAssertGreaterThan(player.raid.wave, 5)
        XCTAssertTrue(player.events.contains { if case .waveStarted(5, isBoss: true) = $0 { true } else { false } })
        print("endless reached wave \(player.raid.wave) in \(Int(player.now - 100)) s with \(player.raid.boons)")
    }

    func testEverythingStaysInReach() {
        for map in RaidMap.allCases {
            var raid = RaidSession(map: map, difficulty: .nightmare, skill: .shield, seed: 11)
            _ = raid.start()
            let eye = Vec3(1, 1.5, -2)
            for i in 0..<(60 * 60) where !raid.isOver {
                _ = raid.update(player: eye, yaw: 0, floor: 0.1, dt: 1.0 / 60)
                for m in raid.monsters {
                    XCTAssertTrue(m.position.isFinite)
                    XCTAssertLessThan((m.position - eye).length, 6.5, "\(m.kind) strayed after \(i) frames")
                    XCTAssertGreaterThan(m.position.y, 0.1, "\(m.kind) went through the floor")
                }
            }
        }
    }

    /// One enemy of the wanted kind, already past its arrival.
    private func facing(_ kind: MonsterKind, _ map: RaidMap = .hive, skill: SkillID = .radar) -> (RaidSession, Monster) {
        for seed in 1...40 as ClosedRange<UInt64> {
            var raid = RaidSession(map: map, skill: skill, seed: seed)
            _ = raid.start()
            var steps = 0
            while !raid.isOver, steps < 60 * 240 {
                steps += 1
                if case .choosing(let boons) = raid.phase { _ = raid.choose(boons[0]) }
                _ = raid.update(player: .zero, yaw: 0, floor: -1.4, dt: 1.0 / 60)
                if let m = raid.monsters.first(where: { $0.kind == kind && $0.activity == .roaming }) { return (raid, m) }
                for m in raid.monsters where m.kind != kind && m.activity != .arriving {
                    _ = raid.fire(ray: Ray(origin: .zero, direction: m.position), weapon: WeaponCatalog.standard[.raptor])
                }
            }
        }
        fatalError("No \(kind) turned up")
    }

    func testWeakPointsMatter() {
        var (raid, brute) = facing(.brute)
        let vx4 = WeaponCatalog.standard[.vx4]
        guard let weak = brute.weakPoint else { return XCTFail("The brute needs a weak point") }
        let core = raid.fire(ray: Ray(origin: .zero, direction: weak.center), weapon: vx4)
        guard case .hit(_, _, let strong, true)? = core.events.first(where: { if case .hit = $0 { true } else { false } }) else { return XCTFail("Missed the core: \(core)") }
        brute = raid.monsters.first { $0.id == brute.id } ?? brute
        let legs = raid.fire(ray: Ray(origin: .zero, direction: brute.position + Vec3(0, -0.3, 0)), weapon: vx4)
        guard case .hit(_, _, let light, false)? = legs.events.first(where: { if case .hit = $0 { true } else { false } }) else { return XCTFail("Missed the legs: \(legs)") }
        XCTAssertGreaterThan(strong, light * 3)
    }

    func testBoltsCanBeShotDown() {
        var (raid, _) = facing(.drone, .scrapyard)
        var steps = 0
        while raid.projectiles.isEmpty, steps < 2000 {
            _ = raid.update(player: .zero, yaw: 0, floor: -1.4, dt: 1.0 / 60)
            steps += 1
        }
        guard let bolt = raid.projectiles.first else { return XCTFail("Nobody fired") }
        let shot = raid.fire(ray: Ray(origin: .zero, direction: bolt.position), weapon: WeaponCatalog.standard[.vx4])
        XCTAssertTrue(shot.events.contains { if case .projectileDestroyed = $0 { true } else { false } })
        XCTAssertFalse(raid.projectiles.contains { $0.id == bolt.id })
    }

    func testBossIsShieldedByPylons() {
        var (raid, boss) = facing(.warden, .scrapyard)
        let raptor = WeaponCatalog.standard[.raptor], step = 1.0 / 60
        var events: [RaidEvent] = []
        var steps = 0
        while !events.contains(.bossPhase(2)), steps < 6000, !raid.isOver {
            steps += 1
            events += raid.update(player: .zero, yaw: 0, floor: -1.4, dt: step)
            boss = raid.boss ?? boss
            events += raid.fire(ray: Ray(origin: .zero, direction: boss.position), weapon: raptor).events
        }
        XCTAssertTrue(raid.isBossShielded)
        for _ in 0..<70 { _ = raid.update(player: .zero, yaw: 0, floor: -1.4, dt: step) }
        boss = raid.boss ?? boss
        var ownRay: [RaidEvent] = []
        for m in raid.monsters where m.kind.isBoss { ownRay += raid.fire(ray: Ray(origin: .zero, direction: m.weakPoint?.center ?? m.position), weapon: WeaponCatalog.standard[.lynx]).events }
        XCTAssertTrue(ownRay.contains { if case .blocked = $0 { true } else { false } } || ownRay.contains { if case .hit = $0 { true } else { false } })
        XCTAssertEqual(raid.boss?.health, boss.health, "Nothing gets through the shield")
        for pylon in raid.monsters where pylon.kind == .pylon {
            while let p = raid.monsters.first(where: { $0.id == pylon.id }), !raid.isOver { _ = raid.fire(ray: Ray(origin: .zero, direction: p.position), weapon: raptor) }
        }
        XCTAssertFalse(raid.isBossShielded)
    }

    func testSkillsWorkAgainstMachines() {
        for skill in SkillID.allCases {
            var (raid, _) = facing(.drone, .scrapyard, skill: skill)
            while raid.skillCharge < 1, !raid.isOver { _ = raid.update(player: Vec3(sin(raid.time) * 2, 0, 0), yaw: 0, floor: -1.4, dt: 1.0 / 60) }
            guard raid.phase == .fighting else { continue }
            XCTAssertEqual(raid.useSkill(), [.skillUsed(skill)])
            XCTAssertEqual(raid.useSkill(), [])
            let before = raid.monsters.map(\.position)
            let events = raid.update(player: .zero, yaw: 0, floor: -1.4, dt: 1.0 / 60)
            if skill == .jammer { XCTAssertEqual(raid.monsters.map(\.position), before) }
            if skill == .cloak { XCTAssertFalse(events.contains { if case .windUp = $0 { true } else { false } }) }
            if skill == .shield { XCTAssertEqual(raid.shield, 50) }
        }
    }

    func testWispsBlowUpTheirNeighbours() {
        var raid = RaidSession(map: .endless, skill: .shield, seed: 1)
        XCTAssertEqual(raid.useSkill(), [], "Nothing works before the start")
        XCTAssertEqual(raid.fire(ray: Ray(origin: .zero, direction: Vec3(0, 0, -1)), weapon: WeaponCatalog.standard[.vx4]).events, [])
        var (hive, wisp) = facing(.wisp)
        raid = hive
        let result = hive.fire(ray: Ray(origin: .zero, direction: wisp.position), weapon: WeaponCatalog.standard[.raptor])
        XCTAssertTrue(result.events.contains { if case .explosion = $0 { true } else { false } })
        wisp = hive.monsters.first ?? wisp
    }

    func testBoonsAreOfferedAndStack() {
        var player = Player(.scrapyard, .normal, seed: 2, accuracy: 1)
        player.play(limit: 1200)
        XCTAssertEqual(player.raid.boons.values.reduce(0, +), 6, "One after every wave but the last")
        XCTAssertTrue(player.raid.boons.values.allSatisfy { $0 <= Boon.maximumLevel })
        var raid = RaidSession(map: .hive, skill: .shield, seed: 1)
        XCTAssertEqual(raid.choose(.vitality), [], "Not offered")
        XCTAssertEqual(raid.wave, 0)
    }
}
