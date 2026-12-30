import Foundation

/// Rules of a solo raid: waves of enemies around the player, boons between them and a boss.
///
/// Everything lives in world space in metres. The session keeps its own clock, which only runs while
/// `update` is called, so pausing needs nothing more than not calling it.
public struct RaidSession: Sendable {
    public enum Phase: Equatable, Sendable {
        case ready
        case fighting
        case breather(until: TimeInterval)
        case choosing([Boon])
        case won
        case lost
    }

    public let map: RaidMap
    public let difficulty: RaidDifficulty
    public let skill: SkillID
    public private(set) var phase = Phase.ready
    public private(set) var time: TimeInterval = 0
    public private(set) var wave = 0
    public private(set) var monsters: [Monster] = []
    public private(set) var projectiles: [RaidProjectile] = []
    public private(set) var boons: [Boon: Int] = [:]
    // Player
    public private(set) var health = 100.0
    /// For UI tests, where nobody fights back: hits still count, but the last point of health stays.
    public var cannotFall = false
    public private(set) var shield = 0.0
    public private(set) var skillCharge = 0.5
    public private(set) var skillUntil: TimeInterval = 0
    // Score
    public private(set) var score = 0
    public private(set) var coins = 0
    public private(set) var combo = 0
    public private(set) var kills = 0
    private var bestCombo = 0
    private var lastKill: TimeInterval = -.infinity
    private var shots = 0
    private var hits = 0
    private var fightTime: TimeInterval = 0

    private var queue: [MonsterKind] = []
    private var nextSpawn: TimeInterval = 0
    private var pending: [(at: TimeInterval, monster: Int, aim: Double)] = []
    private var secondWinds: Int
    private var nextID = 1
    private var player = Vec3.zero
    private var floor = -1.4
    private var generator: SeededGenerator

    /// - Parameter firstWave: later than 1 only in tests.
    public init(map: RaidMap, difficulty: RaidDifficulty = .normal, skill: SkillID, seed: UInt64, firstWave: Int = 1) {
        wave = firstWave - 1
        self.map = map
        self.difficulty = difficulty
        self.skill = skill
        secondWinds = difficulty.secondWinds
        generator = SeededGenerator(seed: seed)
    }

    // MARK: Queries

    public var maximumHealth: Double { 100 + 25 * Double(level(.vitality)) }
    public func level(_ boon: Boon) -> Int { boons[boon] ?? 0 }
    public var isOver: Bool { phase == .won || phase == .lost }
    /// Enemies still to beat in this wave.
    public var remaining: Int { queue.count + monsters.filter { $0.kind != .pylon }.count }
    public var boss: Monster? { monsters.first { $0.kind.isBoss } }
    public var isBossShielded: Bool { monsters.contains { $0.kind == .pylon } }
    public func isUsing(_ id: SkillID) -> Bool { skill == id && time < skillUntil }
    public var isComboRunning: Bool { time - lastKill <= Self.comboWindow }

    public var result: RaidResult {
        let cleared = phase == .won
        let done = isOver && !cleared || phase == .fighting ? max(0, wave - 1) : wave
        let bonus = Double(done * 5 + (cleared ? 60 : 0)) * difficulty.coins
        return RaidResult(map: map, difficulty: difficulty, isCleared: cleared, wavesCleared: done, kills: kills, shots: shots, hits: hits,
                          bestCombo: bestCombo, score: score + done * 200 + (cleared ? 2000 : 0), coins: coins + Int(bonus.rounded()),
                          duration: fightTime)
    }

    /// Where enemies are relative to the view.
    public func bearings(from view: Viewpoint) -> [(id: Int, bearing: Bearing, isWindingUp: Bool)] {
        monsters.map { ($0.id, view.bearing(to: $0.position), $0.activity == .windingUp || $0.activity == .lunging) }
    }

    static let comboWindow: TimeInterval = 4

    // MARK: Flow

    public mutating func start() -> [RaidEvent] {
        guard phase == .ready else { return [] }
        return beginWave()
    }

    public mutating func choose(_ boon: Boon) -> [RaidEvent] {
        guard case .choosing(let offered) = phase, offered.contains(boon) else { return [] }
        boons[boon, default: 0] += 1
        if boon == .vitality { health = min(maximumHealth, health + 25) }
        return beginWave()
    }

    /// Ends the wave at once. For tests of what comes after it.
    public mutating func clearWave() {
        guard phase == .fighting else { return }
        queue = []
        monsters = []
    }

    private mutating func beginWave() -> [RaidEvent] {
        wave += 1
        phase = .fighting
        queue = composition(of: wave)
        nextSpawn = time + 1.2
        return [.waveStarted(wave, isBoss: queue.contains(where: \.isBoss))]
    }

    private mutating func composition(of wave: Int) -> [MonsterKind] {
        if map != .endless {
            return RaidMap.waves(map)[wave - 1].flatMap { kind, count in
                Array(repeating: kind, count: kind.isBoss ? 1 : Int((Double(count) * difficulty.count).rounded()))
            }.shuffled(using: &generator)
        }
        if wave.isMultiple(of: 5) { return [wave.isMultiple(of: 10) ? .broodmother : .warden] }
        // Heavier enemies cost more of a budget that grows with every wave.
        let costs: [(MonsterKind, Int, Int)] = [(.drone, 2, 1), (.crawler, 1, 1), (.wisp, 1, 2), (.spitter, 3, 3), (.mender, 3, 4), (.brute, 6, 4)]
        var budget = Int(Double(6 + wave * 2) * difficulty.count), list: [MonsterKind] = []
        while budget > 0 {
            let options = costs.filter { $0.1 <= budget && $0.2 <= wave }
            guard let pick = options.randomElement(using: &generator) else { break }
            if pick.0 == .mender, list.filter({ $0 == .mender }).count >= 2 { continue }
            list.append(pick.0)
            budget -= pick.1
        }
        return list
    }

    /// Health of everything grows in an endless raid.
    private var depth: Double { map == .endless ? 1 + 0.08 * Double(wave - 1) : 1 }

    // MARK: Time

    /// - Parameter floor: height of the floor in the same space as `player`, the camera position.
    public mutating func update(player: Vec3, yaw: Double, floor: Double, dt rawDelta: Double) -> [RaidEvent] {
        self.player = player
        self.floor = floor
        let dt = min(max(0, rawDelta), 0.1)
        var events: [RaidEvent] = []
        switch phase {
        case .breather(let until):
            time += dt
            if time >= until {
                let offer = Array(Boon.allCases.filter { level($0) < Boon.maximumLevel }.shuffled(using: &generator).prefix(3))
                phase = .choosing(offer)
                events.append(.boonsOffered(offer))
            }
            return events
        case .fighting:
            time += dt
            fightTime += dt
        case .ready, .choosing, .won, .lost:
            return []
        }

        if combo > 0, !isComboRunning { combo = 0 }
        advanceSkill(dt)
        if !isUsing(.jammer) {
            events += spawnDue(yaw: yaw)
            events += moveMonsters(dt)
            events += runAttacks()
            events += moveProjectiles(dt)
        }
        if health <= 0 {
            if secondWinds > 0 {
                secondWinds -= 1
                health = 45
                projectiles = []
                events.append(.secondWind)
            } else {
                phase = .lost
                events.append(.lost)
            }
        } else if queue.isEmpty, monsters.isEmpty {
            projectiles = []
            pending = []
            events.append(.waveCleared(wave))
            if wave == map.waveCount {
                phase = .won
                events.append(.won)
            } else {
                let healed = min(20, maximumHealth - health)
                health += healed
                if healed >= 1 { events.append(.healed(Int(healed))) }
                phase = .breather(until: time + 1.6)
            }
        }
        return events
    }

    // MARK: Skill

    private mutating func advanceSkill(_ dt: Double) {
        guard time >= skillUntil else {
            if skill == .heal { health = min(maximumHealth, health + dt * Double(SkillID.healAmount) / skill.raidDuration) }
            return
        }
        shield = 0
        skillCharge = min(1, skillCharge + dt / skill.chargeTime * chargeRate)
    }

    private var chargeRate: Double { 1 + 0.4 * Double(level(.quickCharge)) }

    public mutating func useSkill() -> [RaidEvent] {
        guard phase == .fighting, skillCharge >= 1, time >= skillUntil else { return [] }
        skillCharge = 0
        skillUntil = time + skill.raidDuration
        if skill == .shield { shield = Double(SkillID.shieldStrength) }
        return [.skillUsed(skill)]
    }

    // MARK: Arrivals

    private mutating func spawnDue(yaw: Double) -> [RaidEvent] {
        let limit = map == .endless ? min(9, 5 + wave / 3) : 6 + (difficulty == .normal ? 0 : 1)
        guard time >= nextSpawn, let kind = queue.first, monsters.count < limit else { return [] }
        queue.removeFirst()
        nextSpawn = time + Double.random(in: 0.7...1.5, using: &generator)
        // The first waves stay in front; later ones make the player turn.
        let half = kind.isBoss ? 0.2 : min(1.9, 0.55 + 0.18 * Double(wave))
        return [spawn(kind, angle: yaw + Double.random(in: -half...half, using: &generator))]
    }

    private mutating func spawn(_ kind: MonsterKind, angle: Double, at origin: Vec3? = nil) -> RaidEvent {
        let t = kind.traits
        let isElite = !kind.isBoss && kind != .pylon && kind != .wisp && Double.random(in: 0...1, using: &generator) < difficulty.eliteChance + (map == .endless ? 0.02 * Double(wave) : 0)
        let maximum = t.health * difficulty.health * depth * (isElite ? 1.9 : 1)
        let height = t.standing == nil ? kind == .warden ? 0.15 : Double.random(in: -0.3...0.45, using: &generator) : 0
        let distance = max(2.2, t.distance + 0.7)
        var position = origin ?? player + Vec3(-sin(angle) * distance, height, -cos(angle) * distance)
        if let standing = t.standing { position.y = floor + standing * (isElite ? 1.25 : 1) }
        var monster = Monster(id: nextID, kind: kind, isElite: isElite, maxHealth: maximum, health: maximum, position: position, angle: angle,
                              drift: (Bool.random(using: &generator) ? 1 : -1) * Double.random(in: 0.05...0.16, using: &generator), height: height,
                              nextAttack: time + 1 + Double.random(in: 0.6...1.4, using: &generator) * min(3, t.attackEvery) * 0.7)
        nextID += 1
        monster.facing = horizontal(player - position)
        monster.activitySince = time
        monster.activityUntil = time + (kind.isBoss ? 2 : 0.9)
        monsters.append(monster)
        return .arrived(id: monster.id, kind: kind, at: position)
    }

    private func horizontal(_ v: Vec3) -> Vec3 {
        let flat = Vec3(v.x, 0, v.z)
        return flat.length > 1e-6 ? flat.normalized : Vec3(0, 0, 1)
    }

    // MARK: Movement

    private mutating func moveMonsters(_ dt: Double) -> [RaidEvent] {
        var events: [RaidEvent] = []
        for i in monsters.indices {
            var m = monsters[i]
            let t = m.kind.traits
            if time >= m.activityUntil, m.activity == .arriving || m.activity == .recovering { set(&m, .roaming) }
            guard m.activity != .arriving else {
                monsters[i] = m
                continue
            }
            m.facing = horizontal(player - m.position)
            if m.activity == .lunging {
                m.position = m.position + m.velocity * dt
                monsters[i] = m
                continue
            }
            m.angle += m.drift * dt
            // Wander within reach of the preferred spot instead of circling the player for ever.
            if Double.random(in: 0...1, using: &generator) < 0.12 * dt { m.drift = -m.drift }
            var goal = player + Vec3(-sin(m.angle) * t.distance, m.height, -cos(m.angle) * t.distance)
            switch m.kind {
            case .wisp:
                let side = Vec3(m.facing.z, 0, -m.facing.x), away = (player - m.position).length
                goal = player + Vec3(0, -0.15, 0) + side * (sin(time * 2.2 + Double(m.id)) * min(0.7, away * 0.3)) + Vec3(0, cos(time * 1.7 + Double(m.id)) * min(0.35, away * 0.15), 0)
            case .pylon:
                // Circles the boss.
                if let boss {
                    let a = time * 0.7 + Double(m.id) * 2 * .pi / 3
                    goal = boss.position + Vec3(cos(a) * 1.05, 0.35 + sin(time + Double(m.id)) * 0.15, sin(a) * 0.5)
                }
            default:
                if t.standing == nil { goal.y += sin(time * 1.4 + Double(m.id)) * 0.08 }
            }
            if let standing = t.standing { goal.y = floor + standing * (m.isElite ? 1.25 : 1) }
            for other in monsters where other.id != m.id && m.kind != .wisp && m.kind != .pylon {
                let gap = m.position - other.position, reach = m.radius + other.radius + 0.12
                if gap.length < reach, gap.length > 0.001 { goal = goal + horizontal(gap) * (reach - gap.length) * 3 }
            }
            let way = goal - m.position
            let speed = t.speed * (m.activity == .windingUp ? 0.15 : m.activity == .recovering ? 0.3 : 1)
            let wanted = way.normalized * min(speed, way.length * 2)
            m.velocity = m.velocity + (wanted - m.velocity) * min(1, 5 * dt)
            m.position = m.position + m.velocity * dt
            if let standing = t.standing { m.position.y = floor + standing * (m.isElite ? 1.25 : 1) }
            monsters[i] = m
        }
        // Wisps go off when they reach the player.
        for m in monsters where m.kind == .wisp && m.activity != .arriving && (m.position - player).length < 0.55 {
            monsters.removeAll { $0.id == m.id }
            events.append(.explosion(at: m.position, radius: 0.9))
            events += hurt(14 * difficulty.damage, from: m.position)
        }
        repair(dt)
        return events
    }

    private mutating func repair(_ dt: Double) {
        for i in monsters.indices where monsters[i].kind == .mender {
            monsters[i].repairs = nil
            guard monsters[i].activity == .roaming else { continue }
            let position = monsters[i].position
            let target = monsters.indices.filter { j in
                let other = monsters[j]
                return j != i && other.kind != .mender && other.kind != .pylon && other.fraction < 0.98 && other.activity != .arriving && (other.position - position).length < 4.5
            }.min { monsters[$0].fraction < monsters[$1].fraction }
            guard let target else { continue }
            monsters[target].health = min(monsters[target].maxHealth, monsters[target].health + 16 * dt * difficulty.health)
            monsters[i].repairs = monsters[target].id
        }
    }

    private func set(_ m: inout Monster, _ activity: Monster.Activity, for duration: TimeInterval = 0) {
        m.activity = activity
        m.activitySince = time
        m.activityUntil = time + duration
    }

    // MARK: Attacks

    private mutating func runAttacks() -> [RaidEvent] {
        var events: [RaidEvent] = []
        for shot in pending where shot.at <= time {
            guard let m = monsters.first(where: { $0.id == shot.monster }) else { continue }
            events.append(launch(.bolt, from: muzzle(of: m), turn: shot.aim))
        }
        pending.removeAll { $0.at <= time }

        let busy = monsters.filter { $0.activity == .windingUp && !$0.kind.isBoss }.count
        var free = difficulty.attackers - busy
        for id in monsters.map(\.id) {
            guard let i = monsters.firstIndex(where: { $0.id == id }) else { continue }
            let m = monsters[i], t = m.kind.traits
            switch m.activity {
            case .roaming where time >= m.nextAttack && !isUsing(.cloak):
                guard m.kind.isBoss || free > 0, let attack = nextAttack(of: m) else { continue }
                // Crawlers only leap from close by.
                if attack == .lunge, (m.position - player).length > 2.8 { continue }
                free -= m.kind.isBoss ? 0 : 1
                monsters[i].attack = attack
                monsters[i].attackCount += 1
                set(&monsters[i], .windingUp, for: t.windUp)
                events.append(.windUp(id: id, kind: m.kind))
            case .windingUp where time >= m.activityUntil:
                events += perform(m.attack ?? .heavy, by: i)
            case .lunging where time >= m.activityUntil:
                if horizontalDistance(m.position, player) < 0.6 { events += hurt(10 * difficulty.damage * (m.isElite ? 1.4 : 1), from: m.position) }
                monsters[i].velocity = m.facing * -1.4
                rest(i)
            default:
                break
            }
        }
        return events
    }

    private func horizontalDistance(_ a: Vec3, _ b: Vec3) -> Double { Vec3(a.x - b.x, 0, a.z - b.z).length }

    private func nextAttack(of m: Monster) -> MonsterAttack? {
        switch m.kind {
        case .drone: .bolts(m.isElite ? 3 : 1, fan: 0.16)
        case .crawler: .lunge
        case .spitter: .globs(m.isElite ? 3 : 2)
        case .brute: .heavy
        case .warden: [.bolts(5, fan: 0.17), .burst(5), .summon(m.bossPhase == 1 ? .drone : .wisp, 1 + m.bossPhase)][m.attackCount % 3]
        case .broodmother: [.globs(4), .summon(.crawler, 1 + m.bossPhase), .bolts(5, fan: 0.2)][m.attackCount % 3]
        case .wisp, .mender, .pylon: nil
        }
    }

    private mutating func rest(_ i: Int) {
        let kind = monsters[i].kind
        monsters[i].nextAttack = time + kind.traits.attackEvery * Double.random(in: 0.8...1.3, using: &generator) + (kind.isBoss ? 2 : 0)
        set(&monsters[i], kind.isBoss ? .recovering : .roaming, for: kind.isBoss ? 2 : 0)
    }

    private func muzzle(of m: Monster) -> Vec3 {
        if let weak = m.weakPoint { return weak.center }
        return m.position + m.facing * m.radius
    }

    private mutating func perform(_ attack: MonsterAttack, by i: Int) -> [RaidEvent] {
        var events: [RaidEvent] = []
        let m = monsters[i], origin = muzzle(of: m)
        switch attack {
        case .bolts(let count, let fan):
            for n in 0..<count { events.append(launch(.bolt, from: origin, turn: (Double(n) - Double(count - 1) / 2) * fan)) }
        case .burst(let count):
            pending += (0..<count).map { (time + Double($0) * 0.28, m.id, 0) }
        case .globs(let count):
            for n in 0..<count { events.append(launch(.glob, from: origin, turn: (Double(n) - Double(count - 1) / 2) * 0.24)) }
        case .heavy:
            events.append(launch(.heavy, from: origin, turn: 0))
        case .lunge:
            let target = player + m.facing * 0.35 * -1 + Vec3(0, -0.45, 0)
            monsters[i].velocity = (target - m.position) * (1 / 0.42)
            set(&monsters[i], .lunging, for: 0.42)
            return events
        case .summon(let kind, let count):
            // Never more than the player can keep track of.
            for n in 0..<min(count, max(0, 7 - monsters.count)) {
                let side = (Double(n) - Double(count - 1) / 2) * 0.5
                events.append(spawn(kind, angle: m.angle + side, at: m.position + Vec3(cos(m.angle) * side * 1.6, 0.1, -sin(m.angle) * side * 1.6)))
            }
        }
        rest(i)
        return events
    }

    private mutating func launch(_ kind: RaidProjectile.Kind, from origin: Vec3, turn: Double) -> RaidEvent {
        let slow = pow(0.8, Double(level(.slowField)))
        let target = player + Vec3(0, -0.18, 0)
        let way = target - origin
        let aimed = Vec3(way.x * cos(turn) + way.z * sin(turn), way.y, -way.x * sin(turn) + way.z * cos(turn))
        var velocity: Vec3
        let damage: Double
        switch kind {
        case .bolt: (velocity, damage) = (aimed.normalized * 2.7 * slow, 9)
        case .heavy: (velocity, damage) = (aimed.normalized * 2.3 * slow, 22)
        case .glob:
            let flight = max(0.9, way.length / 2.1)
            velocity = aimed * (1 / flight)
            velocity.y += 0.5 * 2.2 * flight
            damage = 11
        }
        projectiles.append(RaidProjectile(id: nextID, kind: kind, position: origin, velocity: velocity, damage: damage * difficulty.damage))
        nextID += 1
        return .fired(kind, from: origin)
    }

    private mutating func moveProjectiles(_ dt: Double) -> [RaidEvent] {
        var events: [RaidEvent] = []
        var kept: [RaidProjectile] = []
        for var p in projectiles {
            p.age += dt
            p.velocity.y -= p.gravity * dt
            p.position = p.position + p.velocity * dt
            // The player is a short upright line below the phone.
            let y = min(player.y + 0.05, max(player.y - 0.5, p.position.y))
            let gap = (p.position - Vec3(player.x, y, player.z)).length
            if gap < p.radius + 0.16 {
                events += hurt(p.damage, from: p.position - p.velocity)
                continue
            }
            let isLeaving = p.velocity.dot(player - p.position) < 0
            if isLeaving, !p.hasPassed {
                p.hasPassed = true
                if gap < 0.7 { events.append(.nearMiss(from: p.position)) }
            }
            if p.position.y < floor {
                events.append(.projectileDestroyed(at: p.position))
                continue
            }
            if p.age < 6 { kept.append(p) }
        }
        projectiles = kept
        return events
    }

    private mutating func hurt(_ raw: Double, from origin: Vec3) -> [RaidEvent] {
        guard health > 0 else { return [] }
        let amount = raw * pow(0.85, Double(level(.plating)))
        let absorbed = min(shield, amount)
        shield -= absorbed
        guard amount > absorbed else { return [.shieldHeld(from: origin)] }
        health = max(cannotFall ? 1 : -.infinity, health - (amount - absorbed))
        return [.playerHurt(amount: Int((amount - absorbed).rounded()), from: origin)]
    }

    // MARK: Shooting

    /// Fires along the reticle. `spread` is the weapon's current spread, 0...1.
    /// Returns where the shot ends, or nil when it goes past everything.
    public mutating func fire(ray: Ray, weapon: WeaponDefinition, spread: Double = 0, isSteady: Bool = false) -> (end: Vec3?, events: [RaidEvent]) {
        guard phase == .fighting else { return (nil, []) }
        shots += 1
        let isShotgun = weapon.aimTolerance >= 0.3
        let margin = weapon.aimTolerance * 0.3 * (1 - 0.7 * spread)

        struct Candidate {
            var distance: Double
            var isWeak = false
            var share = 1.0
            var monster: Int?
            var projectile: Int?
        }
        var candidates: [Candidate] = []
        for p in projectiles where p.canBeShot {
            if let d = ray.distance(toSphereAt: p.position, radius: p.radius + 0.05 + margin) { candidates.append(Candidate(distance: d, projectile: p.id)) }
        }
        for m in monsters where m.activity != .arriving {
            // Only visible from the front.
            if let weak = m.weakPoint, m.facing.dot(ray.direction) < 0.1, let d = ray.distance(toSphereAt: weak.center, radius: weak.radius + 0.02) {
                candidates.append(Candidate(distance: d, isWeak: true, monster: m.id))
            } else if let d = ray.distance(toSphereAt: m.position, radius: m.radius + margin) {
                candidates.append(Candidate(distance: d, monster: m.id))
            } else if isShotgun, let d = ray.distance(toSphereAt: m.position, radius: m.radius + 0.14 * (m.position - ray.origin).length) {
                candidates.append(Candidate(distance: d, share: 0.6, monster: m.id))
            }
        }
        candidates.sort { $0.distance < $1.distance }
        guard let first = candidates.first(where: { $0.share == 1 }) ?? candidates.first else { return (nil, []) }
        let struck = weapon.pierces == true ? candidates : isShotgun ? candidates.filter { $0.projectile == nil || $0.distance <= first.distance } : [first]

        hits += 1
        var events: [RaidEvent] = []
        for hit in struck {
            let point = ray.origin + ray.direction * hit.distance
            if let id = hit.projectile {
                projectiles.removeAll { $0.id == id }
                events.append(.projectileDestroyed(at: point))
                score += 20
            } else if let id = hit.monster {
                var damage = Double(weapon.damage(zone: .torso, distance: hit.distance, isSteady: isSteady)) * hit.share
                damage *= 1 + 0.2 * Double(level(.sharpRounds))
                if isUsing(.radar) { damage *= 1.4 }
                events += strike(id, damage: damage, at: point, isWeak: hit.isWeak)
            }
        }
        if hits.isMultiple(of: 5), level(.arcRounds) > 0, let id = struck.first(where: { $0.monster != nil })?.monster {
            let from = ray.origin + ray.direction * first.distance
            let near = monsters.filter { $0.id != id && $0.activity != .arriving && ($0.position - from).length < 2.5 }
                .sorted { ($0.position - from).length < ($1.position - from).length }.prefix(2)
            for other in near {
                events.append(.arc(from: from, to: other.position))
                events += strike(other.id, damage: 30 * Double(level(.arcRounds)), at: other.position, isWeak: false)
            }
        }
        return (ray.origin + ray.direction * first.distance, events)
    }

    private mutating func strike(_ id: Int, damage raw: Double, at point: Vec3, isWeak: Bool) -> [RaidEvent] {
        guard let i = monsters.firstIndex(where: { $0.id == id }) else { return [] }
        let kind = monsters[i].kind
        guard !kind.isBoss || !isBossShielded else { return [.blocked(id: id, at: point)] }
        var damage = raw * (isWeak ? 1.8 + 0.5 * Double(level(.criticalEye)) : kind.traits.armor)
        if kind.isBoss, monsters[i].activity == .recovering { damage *= 1.3 }
        monsters[i].health -= damage
        if time >= skillUntil { skillCharge = min(1, skillCharge + min(damage, 150) / 1200 * chargeRate) }
        var events: [RaidEvent] = [.hit(id: id, at: point, damage: Int(damage.rounded()), isWeakPoint: isWeak)]
        if monsters[i].health <= 0 {
            events += kill(i)
        } else if kind.isBoss, monsters[i].fraction <= 1 - Double(monsters[i].bossPhase) / 3 {
            events += nextBossPhase(i)
        }
        return events
    }

    private mutating func nextBossPhase(_ i: Int) -> [RaidEvent] {
        monsters[i].bossPhase += 1
        monsters[i].nextAttack = time + 2.5
        set(&monsters[i], .roaming)
        let boss = monsters[i]
        var events: [RaidEvent] = [.bossPhase(boss.bossPhase)]
        for n in 0..<3 {
            let side = Double(n - 1)
            events.append(spawn(.pylon, angle: boss.angle + side * 0.35, at: boss.position + Vec3(cos(boss.angle) * side, 0.4, -sin(boss.angle) * side)))
        }
        return events
    }

    private mutating func kill(_ i: Int) -> [RaidEvent] {
        let m = monsters.remove(at: i), t = m.kind.traits
        kills += 1
        combo = isComboRunning ? combo + 1 : 1
        bestCombo = max(bestCombo, combo)
        lastKill = time
        score += Int(Double(t.score) * (m.isElite ? 2 : 1) * (1 + 0.1 * Double(min(20, combo - 1))))
        let worth = Int((Double(t.coins) * (m.isElite ? 2 : 1) * difficulty.coins).rounded())
        coins += worth
        var events: [RaidEvent] = [.died(m.kind, at: m.position, isElite: m.isElite, coins: worth)]
        if level(.leech) > 0 { health = min(maximumHealth, health + 3 * Double(level(.leech))) }
        // Short of health, enemies leave some behind now and then.
        if health < maximumHealth * 0.6, Double.random(in: 0...1, using: &generator) < 0.15 {
            health = min(maximumHealth, health + 12)
            events.append(.healed(12))
        }
        if m.kind.isBoss {
            for other in monsters { events.append(.died(other.kind, at: other.position, isElite: other.isElite, coins: 0)) }
            monsters = []
            queue = []
            projectiles = []
            pending = []
            return events
        }
        if m.kind == .wisp { events += explode(at: m.position, radius: 1.1, damage: 70) }
        if level(.blastRounds) > 0 { events += explode(at: m.position, radius: 0.9 + 0.1 * Double(level(.blastRounds)), damage: 40 * Double(level(.blastRounds))) }
        return events
    }

    /// Hurts enemies only.
    private mutating func explode(at center: Vec3, radius: Double, damage: Double) -> [RaidEvent] {
        var events: [RaidEvent] = [.explosion(at: center, radius: radius)]
        let reached = monsters.filter { $0.activity != .arriving && ($0.position - center).length < radius + $0.radius }
        for m in reached { events += strike(m.id, damage: damage, at: m.position, isWeak: false) }
        return events
    }
}
