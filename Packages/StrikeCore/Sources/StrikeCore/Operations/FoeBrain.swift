import Foundation

/// What a foe remembers and plans. Never leaves the phone that runs the game.
struct Mind: Sendable {
    var nextAttack: TimeInterval = 0
    /// Sprinters and flankers drift to one side.
    var side = 1.0
    var entrance: (from: Vec3, to: Vec3)?
    var legDamage = 0.0
    var nextGrowl: TimeInterval = 0
    var chargeWay = Vec3.zero
    var bossPhase = 1
    var plan = 0
    var isCommander = false
    // Soldiers
    var route: [Vec3] = []
    var routeIndex = 0
    var waitUntil: TimeInterval = 0
    /// 0...1: how sure it is that someone is there.
    var suspicion = 0.0
    var lastSeen: Vec3?
    var lastSeenAt: TimeInterval = -99
    var fightingFor: TimeInterval = 0
    var path: [Vec3] = []
    var pathGoal: Vec3?
    var pathAt: TimeInterval = -9
    var cover: CoverSpot?
    var roundsLeft = 0
    var nextRound: TimeInterval = 0
    var isFlanker = false
    var quarry: PlayerID?
    var searchUntil: TimeInterval = 0
}

extension OperationSession {
    // MARK: Arrivals

    @discardableResult
    mutating func add(_ kind: FoeKind, at place: Vec3, route: [Vec3] = [], isCommander: Bool = false) -> Int {
        let isElite = !kind.isBoss && Double.random(in: 0...1, using: &generator) < difficulty.eliteChance
        let bossGrowth = kind.isBoss ? 1 + 0.4 * Double(max(0, state.wave / 5 - 1)) + 0.45 * Double(max(0, state.operatives.count - 1)) : depth
        let health = kind.traits.health * difficulty.health * bossGrowth * (isElite ? 1.7 : 1) * (isCommander ? 1.6 : 1)
        let id = takeID()
        var foe = Foe(id: id, kind: kind, health: health, maxHealth: health, position: Vec3(place.x, floor, place.z), yaw: Double.random(in: -3...3, using: &generator))
        foe.isElite = isElite || isCommander
        foe.isCrawling = kind == .crawler
        foe.activity = .walking
        var mind = Mind()
        mind.nextAttack = time + kind.traits.attackEvery * Double.random(in: 0.3...0.8, using: &generator)
        mind.side = Bool.random(using: &generator) ? 1 : -1
        mind.nextGrowl = time + Double.random(in: 0.5...5, using: &generator)
        mind.route = route
        mind.isCommander = isCommander
        mind.isFlanker = id.isMultiple(of: 3)
        state.foes.append(foe)
        minds[id] = mind
        return id
    }

    mutating func spawnDue() -> [OperationEvent] {
        guard state.phase == .fighting, time >= nextSpawn, let kind = queue.first else { return [] }
        let alive = state.foes.count { $0.isAlive }
        guard alive < min(crowdLimit, 4 + max(1, state.wave) + 2 * state.operatives.count) else { return [] }
        queue.removeFirst()
        let isRush = state.isIncident(.stampede) || state.config.mode != .survival
        nextSpawn = time + (isRush ? 0.5 : max(0.45, 1.7 - Double(state.wave) * 0.06)) * Double.random(in: 0.7...1.4, using: &generator)
        return arrive(kind)
    }

    /// Lets one in through a real opening, or out of the floor when there is none.
    mutating func arrive(_ kind: FoeKind) -> [OperationEvent] {
        guard let (feature, inside) = entry(for: kind) else {
            guard let spot = openSpot(from: 2.4, to: 5) ?? openSpot(from: 1.2, to: 6) else { return [] }
            let id = add(kind, at: spot)
            guard let i = state.foes.firstIndex(where: { $0.id == id }) else { return [] }
            begin(i, .arriving, for: kind.isBoss ? 2.2 : 1.6)
            if let someone = state.operatives.first { state.foes[i].yaw = (someone.position - spot).heading }
            let below = Vec3(spot.x, floor - kind.traits.height, spot.z)
            minds[id]?.entrance = (below, spot)
            state.foes[i].position.y = floor - kind.traits.height
            return [.arrived(id: id, kind: kind, at: spot)]
        }
        let id = add(kind, at: inside)
        guard let i = state.foes.firstIndex(where: { $0.id == id }) else { return [] }
        let isWindow = feature.kind == .window
        let outside = Vec3(feature.position.x, floor + (isWindow ? 0.9 : 0), feature.position.z) - feature.facing * (isWindow ? 0.45 : 0.7)
        begin(i, .arriving, for: isWindow ? 1.9 : kind.isBoss ? 1.8 : 1.1)
        state.foes[i].yaw = feature.facing.heading
        state.foes[i].position = outside
        minds[id]?.entrance = (outside, inside)
        var events: [OperationEvent] = [.arrived(id: id, kind: kind, at: inside)]
        if feature.kind != .opening { events.append(.breach(at: feature.position, facing: feature.facing, isWindow: isWindow)) }
        return events
    }

    /// A way in that is neither on top of a player nor at the other end of the flat.
    mutating func entry(for kind: FoeKind) -> (feature: SpaceFeature, inside: Vec3)? {
        let isLarge = kind.isBoss
        var options: [(SpaceFeature, Vec3, Double)] = []
        for known in (stampedeEntry.map { [$0] } ?? layout.entries) {
            var e = known
            if e.kind == .window, isLarge || kind.isSoldier { continue }
            guard var inside = layout.nearestWalkable(to: Vec3(e.position.x, floor, e.position.z) + e.facing * 0.55, within: 0.8) else { continue }
            // A doorway between two rooms opens towards whoever is being hunted, or they would step out backwards.
            if e.kind == .door, let chase, let other = layout.nearestWalkable(to: Vec3(e.position.x, floor, e.position.z) - e.facing * 0.55, within: 0.3),
               let there = chase.distance(from: other), there < (chase.distance(from: inside) ?? .infinity) {
                e.facing = e.facing * -1
                inside = other
            }
            let near = nearestOperative(to: inside)
            guard near > 1.3, let walk = chase?.distance(from: inside) ?? (chase == nil ? near : nil), walk < 18 else { continue }
            // Real doors and windows are worth more than the end of the scan.
            let kindWeight = e.kind == .window ? 1.6 : e.kind == .door ? 1.4 : 0.8
            options.append((e, inside, kindWeight / (1 + abs(walk - 4) * 0.35)))
        }
        guard !options.isEmpty else {
            stampedeEntry = nil
            return nil
        }
        var left = Double.random(in: 0..<options.reduce(0) { $0 + $1.2 }, using: &generator)
        for option in options {
            left -= option.2
            if left < 0 { return (option.0, option.1) }
        }
        return options.last.map { ($0.0, $0.1) }
    }

    // MARK: Helpers

    mutating func begin(_ i: Int, _ activity: Foe.Activity, for duration: TimeInterval = 0) {
        state.foes[i].activity = activity
        state.foes[i].since = time
        state.foes[i].until = time + duration
    }

    mutating func stun(_ i: Int, for duration: TimeInterval) {
        guard state.foes[i].isPresent, state.foes[i].activity != .arriving else { return }
        begin(i, .stunned, for: duration)
        minds[state.foes[i].id]?.roundsLeft = 0
    }

    func turnStep(from yaw: Double, to goal: Double, limit: Double) -> Double { min(limit, max(-limit, remainder(goal - yaw, 2 * .pi))) }

    /// Along the shared field, or straight on when there is none.
    func chaseDirection(from p: Vec3, to goal: Vec3) -> Vec3? {
        if layout.canWalkStraight(from: p, to: goal) { return (goal - p).flat.normalized }
        return chase?.direction(at: p) ?? (goal - p).flat.normalized
    }

    /// Moves without entering walls or furniture.
    func slide(from a: Vec3, to b: Vec3) -> Vec3 {
        if layout.isWalkable(b) || !layout.isWalkable(a) { return b }
        let x = Vec3(b.x, b.y, a.z), z = Vec3(a.x, b.y, b.z)
        if layout.isWalkable(x) { return x }
        if layout.isWalkable(z) { return z }
        return a
    }

    /// Turns and walks one step, keeping clear of the others and of real people.
    mutating func step(_ i: Int, towards way: Vec3?, speed: Double, turning: Double = 4.5, _ dt: Double, facing: Double? = nil) {
        var f = state.foes[i]
        var push = Vec3.zero
        for other in state.foes where other.id != f.id && other.isPresent {
            let gap = (f.position - other.position).flat, reach = f.kind.traits.radius + other.kind.traits.radius + 0.14
            if gap.length < reach { push = push + (gap.length > 0.01 ? gap.normalized : Vec3(heading: Double(f.id))) * (1 - gap.length / reach) }
        }
        var retreat = Vec3.zero
        for o in state.operatives where !o.isLost {
            // Never walks into a real person, and stays far enough away to be seen: it leans forward by a head's length.
            let gap = (f.position - o.position).flat, reach = f.kind.traits.radius + 0.85
            if gap.length < reach, gap.length > 0.01 { retreat = retreat + gap.normalized * (1 - gap.length / reach) }
        }
        let wanted = way == nil ? 0 : speed
        f.pace += (wanted - f.pace) * min(1, (f.kind == .sprinter ? 7 : 4) * dt)
        if let goal = facing ?? way?.heading { f.yaw = remainder(f.yaw + turnStep(from: f.yaw, to: goal, limit: turning * dt), 2 * .pi) }
        // Walks where it looks, except when it keeps its eyes on someone.
        let along = facing == nil ? Vec3(heading: f.yaw) : way ?? .zero
        let move = along * (f.pace * dt) + push * (0.9 * dt) + retreat * (2.2 * dt)
        f.position = slide(from: f.position, to: f.position + move)
        f.position.y = floor
        f.stride += f.pace * dt
        state.foes[i] = f
    }

    // MARK: Every frame

    mutating func moveFoes(_ dt: Double) -> [OperationEvent] {
        var events: [OperationEvent] = []
        let attacking = state.foes.count { ($0.activity == .windingUp || $0.activity == .shooting) && !$0.kind.isBoss }
        var tokens = difficulty.attackers + state.operatives.count - 1 - attacking
        for id in state.foes.map(\.id) {
            guard let i = state.foes.firstIndex(where: { $0.id == id }), state.foes[i].isAlive, var mind = minds[id] else { continue }
            let f = state.foes[i]
            switch f.activity {
            case .arriving:
                if let (from, to) = mind.entrance {
                    let t = f.progress(at: time)
                    // Over the sill first, then down.
                    let along = Ease.smooth(t), y = from.y > floor ? from.y + (to.y - from.y) * Ease.into(t) + sin(t * .pi) * 0.12 : from.y + (to.y - from.y) * Ease.smooth(t)
                    state.foes[i].position = Vec3(from.x + (to.x - from.x) * along, y, from.z + (to.z - from.z) * along)
                    state.foes[i].pace = (to - from).flat.length / max(0.1, f.until - f.since)
                    state.foes[i].stride += state.foes[i].pace * dt
                }
                if time >= f.until {
                    state.foes[i].position.y = floor
                    begin(i, .walking)
                }
                continue
            case .stunned:
                state.foes[i].pace = 0
                if time >= f.until { begin(i, .walking) }
                continue
            case .dead: continue
            default: break
            }
            if f.kind.isSoldier {
                events += driveSoldier(i, &mind, dt, &tokens)
            } else if f.kind == .goliath {
                events += driveGoliath(i, &mind, dt)
            } else if f.kind == .matriarch {
                events += driveMatriarch(i, &mind, dt)
            } else {
                events += driveInfected(i, &mind, dt, &tokens)
            }
            minds[id] = mind
        }
        return events
    }

    func quarry(of f: Foe) -> Operative? {
        targets.min { ($0.position - f.position).flat.length < ($1.position - f.position).flat.length }
    }

    // MARK: Infected

    private mutating func driveInfected(_ i: Int, _ mind: inout Mind, _ dt: Double, _ tokens: inout Int) -> [OperationEvent] {
        let f = state.foes[i], t = f.kind.traits
        var events: [OperationEvent] = []
        if time > mind.nextGrowl {
            mind.nextGrowl = time + Double.random(in: 4...10, using: &generator)
            events.append(.growl(kind: f.kind, at: f.head))
        }
        guard let prey = quarry(of: f) else {
            // Nobody to smell: sways where it stands.
            if f.activity != .idle { begin(i, .idle) }
            step(i, towards: nil, speed: 0, dt)
            return events
        }
        let gap = (prey.position - f.position).flat, away = gap.length

        switch f.activity {
        case .windingUp:
            step(i, towards: nil, speed: 0, turning: 2.2, dt, facing: gap.heading)
            guard time >= f.until else { return events }
            state.foes[i].attacks += 1
            if mind.plan == 1 {
                mind.plan = 0
                events.append(spit(from: f.head, at: prey, count: 1, spread: 0))
                begin(i, .striking, for: 0.4)
            } else {
                events.append(.swing(at: f.head))
                if away < t.reach + 0.28 { events += hurt(prey.id, t.damage * f.scale, from: f.head) }
                begin(i, .striking, for: 0.35)
            }
            mind.nextAttack = time + t.attackEvery * Double.random(in: 0.8...1.3, using: &generator) * (f.isFrenzied ? 0.7 : 1)
            return events
        case .striking:
            step(i, towards: nil, speed: 0, dt)
            if time >= f.until { begin(i, .walking) }
            return events
        case .screaming:
            step(i, towards: nil, speed: 0, dt, facing: gap.heading)
            guard time >= f.until else { return events }
            events.append(.scream(at: f.head))
            for j in state.foes.indices where state.foes[j].kind.isInfected && state.foes[j].isPresent && j != i && (state.foes[j].position - f.position).length < 6 { state.foes[j].isFrenzied = true }
            queue.append(contentsOf: [.mourner, .shambler].prefix(state.foes.count < crowdLimit ? 2 : 0))
            mind.nextAttack = time + t.attackEvery
            begin(i, .walking)
            return events
        default:
            if f.activity != .walking { begin(i, .walking) }
        }

        // What it feels like doing now.
        if away < t.reach, time >= mind.nextAttack, tokens > 0, layout.map.isClear(from: f.position + Vec3(0, 1, 0), to: prey.position) {
            tokens -= 1
            state.foes[i].attack = .swing
            begin(i, .windingUp, for: t.windUp * (f.isFrenzied ? 0.8 : 1))
            events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
            return events
        }
        if f.kind == .bloater, away > 1.6, away < 5, time >= mind.nextAttack, tokens > 0, layout.map.isClear(from: f.head, to: prey.position) {
            tokens -= 1
            mind.plan = 1
            state.foes[i].attack = .throwing
            begin(i, .windingUp, for: t.windUp)
            events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
            return events
        }
        if f.kind == .screamer, away < 6, time >= mind.nextAttack {
            begin(i, .screaming, for: t.windUp)
            events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
            return events
        }

        var way = away > t.reach * 0.82 ? chaseDirection(from: f.position, to: prey.position) : nil
        // The screamer lets others go first.
        if f.kind == .screamer, away < 2.6, state.foes.count(where: { $0.isPresent }) > 2 { way = layout.isWalkable(f.position - gap.normalized * 0.5) ? gap.normalized * -1 : nil }
        if let straight = way {
            if f.kind == .sprinter, away > 1.5 {
                let sway = sin(time * 3.4 + Double(f.id)) * 0.75 * mind.side
                let turned = Vec3(heading: straight.heading + sway)
                if layout.isWalkable(f.position + turned * 0.4) { way = turned }
            } else if away > 2 {
                way = Vec3(heading: straight.heading + sin(time * 0.7 + Double(f.id) * 1.7) * 0.22)
            }
        }
        step(i, towards: way, speed: speed(of: f, at: time), turning: f.kind == .sprinter ? 7 : 3.2, dt, facing: way == nil ? gap.heading : nil)
        return events
    }

    func speed(of f: Foe, at time: TimeInterval) -> Double {
        var speed = f.isCrawling && f.kind != .crawler ? 0.32 : f.kind.traits.speed
        speed *= min(1.3, 1 + 0.015 * Double(max(0, state.wave - 1))) * (f.isFrenzied ? 1.45 : 1) * (0.88 + 0.24 * Double(f.id % 7) / 6)
        // Lurches: every step pulls it forward and stops it again.
        if f.kind == .shambler || f.kind == .mourner { speed *= 1 + 0.45 * sin(f.stride * (f.kind == .mourner ? 7 : 9)) }
        // A hit takes the drive out of it for a moment.
        if time - f.hitAt < 0.35, !f.kind.isBoss { speed *= 0.3 }
        if state.hazards.contains(where: { $0.kind == .smoke && ($0.center - f.position).flat.length < $0.radius }) { speed *= 0.5 }
        return speed
    }

    /// Poison in an arc that lands where the player stands now.
    private mutating func spit(from origin: Vec3, at prey: Operative, count: Int, spread: Double, kind: FoeShot.Kind = .spit) -> OperationEvent {
        let target = prey.position + Vec3(0, -0.25, 0)
        let slow = pow(0.8, Double(prey.level(.slowField)))
        for n in 0..<count {
            let turn = (Double(n) - Double(count - 1) / 2) * spread
            let way = target - origin
            let aimed = Vec3(way.x * cos(turn) + way.z * sin(turn), way.y, way.z * cos(turn) - way.x * sin(turn))
            let flight = max(0.75, way.length / 3.4) / slow
            var velocity = aimed * (1 / flight)
            velocity.y += 0.5 * 3.2 * flight
            state.shots.append(FoeShot(id: takeID(), kind: kind, position: origin, velocity: velocity, damage: kind == .debris ? 24 : 14))
        }
        return .spat(from: origin)
    }

    // MARK: Bosses

    private mutating func driveGoliath(_ i: Int, _ mind: inout Mind, _ dt: Double) -> [OperationEvent] {
        let f = state.foes[i], t = f.kind.traits
        var events: [OperationEvent] = bossPhase(i, &mind)
        guard let prey = quarry(of: f) else {
            step(i, towards: nil, speed: 0, dt)
            return events
        }
        let gap = (prey.position - f.position).flat, away = gap.length
        switch f.activity {
        case .windingUp:
            let isCharge = mind.plan == 1
            // Aims until shortly before it starts; then one step aside is enough.
            step(i, towards: nil, speed: 0, turning: f.progress(at: time) < 0.75 ? 3 : 0, dt, facing: gap.heading)
            guard time >= f.until else { return events }
            state.foes[i].attacks += 1
            if isCharge {
                mind.chargeWay = state.foes[i].facing
                begin(i, .charging, for: 1.5)
            } else if mind.plan == 2 {
                events.append(spit(from: f.head + f.facing * 0.3, at: prey, count: 1 + mind.bossPhase / 2, spread: 0.3, kind: .debris))
                begin(i, .striking, for: 0.7)
                mind.nextAttack = time + 2.4
            } else {
                let center = f.position + f.facing * 0.7
                events.append(.slam(at: center, radius: 1.5))
                for o in state.operatives where o.condition == .up && (o.position - center).flat.length < 1.5 { events += hurt(o.id, t.damage, from: center) }
                begin(i, .striking, for: 0.9)
                mind.nextAttack = time + t.attackEvery
            }
        case .charging:
            let next = f.position + mind.chargeWay * (3.1 * dt)
            state.foes[i].pace = 3.1
            state.foes[i].stride += 3.1 * dt
            if let victim = targets.first(where: { ($0.position - next).flat.length < 0.85 }) {
                events += hurt(victim.id, t.damage * 1.1, from: f.head)
                events.append(.slam(at: next, radius: 0.8))
                rest(i, &mind, 1.6)
            } else if !layout.isWalkable(next) || time >= f.until {
                // Runs into a real wall and has to collect itself.
                let isWall = !layout.isWalkable(next)
                if isWall { events.append(.slam(at: next, radius: 0.8)) }
                rest(i, &mind, isWall ? 2.8 : 1.4)
            } else {
                state.foes[i].position = next
            }
        case .striking:
            step(i, towards: nil, speed: 0, dt)
            if time >= f.until { begin(i, .walking) }
        default:
            if f.activity != .walking { begin(i, .walking) }
            if time >= mind.nextAttack {
                let canSee = layout.map.isClear(from: f.head, to: prey.position)
                if away < t.reach + 0.3 {
                    mind.plan = 0
                } else if canSee, away > 1.8 {
                    mind.plan = f.attacks.isMultiple(of: 2) && layout.canWalkStraight(from: f.position, to: f.position + gap.normalized * min(1.2, away)) ? 1 : 2
                } else {
                    mind.plan = -1
                }
                if mind.plan >= 0 {
                    state.foes[i].attack = mind.plan == 1 ? .charge : mind.plan == 2 ? .throwing : .swing
                    begin(i, .windingUp, for: t.windUp + (mind.plan == 1 ? 0.35 : 0))
                    events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
                    return events
                }
            }
            step(i, towards: away > t.reach ? chaseDirection(from: f.position, to: prey.position) : nil, speed: t.speed * (1 + 0.15 * Double(mind.bossPhase - 1)), turning: 2, dt, facing: away > t.reach ? nil : gap.heading)
        }
        return events
    }

    private mutating func rest(_ i: Int, _ mind: inout Mind, _ duration: TimeInterval) {
        state.foes[i].pace = 0
        begin(i, .stunned, for: duration)
        mind.nextAttack = time + duration + 1.6
    }

    private mutating func driveMatriarch(_ i: Int, _ mind: inout Mind, _ dt: Double) -> [OperationEvent] {
        let f = state.foes[i], t = f.kind.traits
        var events: [OperationEvent] = bossPhase(i, &mind)
        guard let prey = quarry(of: f) else {
            if f.activity == .vanished, time >= f.until { begin(i, .walking) }
            step(i, towards: nil, speed: 0, dt)
            return events
        }
        let gap = (prey.position - f.position).flat, away = gap.length
        switch f.activity {
        case .vanished:
            guard time >= f.until else { return events }
            // Prefers a way in the player is not looking at.
            let doors = layout.entries.compactMap { e in layout.nearestWalkable(to: Vec3(e.position.x, floor, e.position.z) + e.facing * 0.55, within: 0.8) }
                .filter { ($0 - prey.position).flat.length > 1.5 && chase?.distance(from: $0) != nil }
            let spot = doors.max { a, b in
                abs(remainder((a - prey.position).heading - prey.yaw, 2 * .pi)) < abs(remainder((b - prey.position).heading - prey.yaw, 2 * .pi))
            } ?? openSpot(from: 1.8, to: 4) ?? f.position
            state.foes[i].position = Vec3(spot.x, floor, spot.z)
            state.foes[i].yaw = (prey.position - spot).heading
            mind.entrance = (Vec3(spot.x, floor - 1.9, spot.z), spot)
            begin(i, .arriving, for: 0.9)
            mind.nextAttack = time + 1.3
            events.append(.arrived(id: f.id, kind: f.kind, at: spot))
        case .windingUp:
            step(i, towards: nil, speed: 0, turning: 2.6, dt, facing: gap.heading)
            guard time >= f.until else { return events }
            state.foes[i].attacks += 1
            switch mind.plan {
            case 1:
                events.append(spit(from: f.head, at: prey, count: 2 + mind.bossPhase, spread: 0.26))
                begin(i, .striking, for: 0.5)
            default:
                events.append(.swing(at: f.head))
                if away < t.reach + 0.3 { events += hurt(prey.id, t.damage, from: f.head) }
                begin(i, .striking, for: 0.45)
            }
            mind.nextAttack = time + t.attackEvery
        case .screaming:
            guard time >= f.until else { return events }
            events.append(.scream(at: f.head))
            queue += Array(repeating: .crawler, count: 1 + mind.bossPhase)
            begin(i, .vanished, for: 2.2)
            events.append(.burst(at: f.chest))
        case .striking:
            step(i, towards: nil, speed: 0, dt)
            // Every other attack she is gone again.
            if time >= f.until {
                if f.attacks.isMultiple(of: 2) {
                    begin(i, .vanished, for: 1.8)
                    events.append(.burst(at: f.chest))
                } else {
                    begin(i, .walking)
                }
            }
        default:
            if f.activity != .walking { begin(i, .walking) }
            if time >= mind.nextAttack {
                if away < t.reach {
                    mind.plan = 0
                    state.foes[i].attack = .swing
                    begin(i, .windingUp, for: t.windUp)
                } else if f.attacks % 5 == 4, state.foes.count(where: { $0.isAlive }) < 5 {
                    state.foes[i].attacks += 1
                    begin(i, .screaming, for: 1.3)
                } else if away > 1.8, layout.map.isClear(from: f.head, to: prey.position) {
                    mind.plan = 1
                    state.foes[i].attack = .throwing
                    begin(i, .windingUp, for: t.windUp)
                }
                if state.foes[i].activity != .walking {
                    events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
                    return events
                }
            }
            step(i, towards: away > t.reach * 0.85 ? chaseDirection(from: f.position, to: prey.position) : nil, speed: t.speed, turning: 4, dt, facing: away > t.reach * 0.85 ? nil : gap.heading)
        }
        return events
    }

    /// At two thirds and one third of its health a boss calls for help.
    private mutating func bossPhase(_ i: Int, _ mind: inout Mind) -> [OperationEvent] {
        guard state.foes[i].fraction <= 1 - Double(mind.bossPhase) / 3, mind.bossPhase < 3 else { return [] }
        mind.bossPhase += 1
        queue += state.foes[i].kind == .goliath ? [.shambler, .shambler, .sprinter] : [.mourner, .crawler, .crawler]
        nextSpawn = min(nextSpawn, time + 0.5)
        return [.growl(kind: state.foes[i].kind, at: state.foes[i].head)]
    }

    // MARK: Soldiers

    /// Whether a soldier could see someone from where it stands.
    private func canSee(_ f: Foe, _ o: Operative, from eye: Vec3? = nil) -> Bool {
        let eye = eye ?? f.position + Vec3(0, f.kind.traits.height * 0.92, 0)
        // Someone behind a table is seen by the head only, which is about where the phone is.
        guard layout.map.isClear(from: eye, to: o.position) else { return false }
        return !state.hazards.contains { hazard in
            guard hazard.kind == .smoke else { return false }
            return SmokeCloud(center: hazard.center + Vec3(0, 0.9, 0), startedAt: hazard.since).hides(o.position, from: eye, now: time)
        }
    }

    /// Tells a soldier that something is going on.
    mutating func alert(_ i: Int, to place: Vec3?) {
        guard let place = place ?? targets.min(by: { ($0.position - state.foes[i].position).length < ($1.position - state.foes[i].position).length })?.position else { return }
        let id = state.foes[i].id
        minds[id]?.lastSeen = place
        let old = minds[id]?.suspicion ?? 0
        minds[id]?.suspicion = max(old, 0.7)
        if state.foes[i].awareness == .calm { state.foes[i].awareness = .curious }
    }

    /// Everyone near enough hears a shot.
    mutating func hear(_ place: Vec3, radius: Double) {
        for i in state.foes.indices where state.foes[i].kind.isSoldier && state.foes[i].isAlive && (state.foes[i].position - place).flat.length < radius { alert(i, to: place) }
    }

    private mutating func walk(_ i: Int, _ mind: inout Mind, to goal: Vec3, speed: Double, _ dt: Double, facing: Double? = nil) -> Bool {
        let here = state.foes[i].position
        if (goal - here).flat.length < 0.22 {
            step(i, towards: nil, speed: 0, dt, facing: facing)
            return true
        }
        if mind.pathGoal.map({ ($0 - goal).length > 0.3 }) ?? true || time - mind.pathAt > 4 {
            mind.path = Array((layout.path(from: here, to: goal) ?? [here, goal]).dropFirst())
            mind.pathGoal = goal
            mind.pathAt = time
        }
        while let next = mind.path.first, (next - here).flat.length < 0.2 { mind.path.removeFirst() }
        guard let next = mind.path.first else {
            step(i, towards: nil, speed: 0, dt, facing: facing)
            return true
        }
        step(i, towards: (next - here).flat.normalized, speed: speed, turning: 6, dt, facing: facing)
        return false
    }

    private mutating func driveSoldier(_ i: Int, _ mind: inout Mind, _ dt: Double, _ tokens: inout Int) -> [OperationEvent] {
        var events: [OperationEvent] = []
        let f = state.foes[i], t = f.kind.traits, before = f.awareness
        // Looking around.
        var seen: Operative?
        for o in targets.sorted(by: { ($0.position - f.position).length < ($1.position - f.position).length }) {
            let way = o.position - f.position, away = way.flat.length
            let isAlert = f.awareness == .fighting || f.awareness == .searching
            guard away < (isAlert ? 12 : 7), abs(remainder(way.heading - f.yaw, 2 * .pi)) < (isAlert ? 1.6 : 0.95) || away < 0.9, canSee(f, o) else { continue }
            seen = o
            // Close up it is a matter of moments, across the room it takes a while.
            let easy = difficulty == .normal ? 0.75 : difficulty == .hard ? 1 : 1.35
            mind.suspicion = min(1, mind.suspicion + dt * easy * (isAlert ? 4 : 0.35 + 1.5 * max(0, 1 - away / 5)))
            if mind.suspicion > 0.3 {
                mind.lastSeen = o.position
                mind.lastSeenAt = time
                mind.quarry = o.id
            }
            break
        }
        if seen == nil { mind.suspicion = max(0, mind.suspicion - dt * 0.1) }

        switch f.awareness {
        case .calm, .curious, .searching:
            if mind.suspicion >= 1 {
                state.foes[i].awareness = .fighting
                mind.searchUntil = 0
                mind.fightingFor = 0
                mind.nextAttack = max(mind.nextAttack, time + 0.6)
            } else if f.awareness == .calm, mind.suspicion > 0.4 {
                state.foes[i].awareness = .curious
            }
        case .fighting:
            mind.fightingFor += dt
            if time - mind.lastSeenAt > 4 {
                state.foes[i].awareness = .searching
                mind.searchUntil = time + 14
                mind.cover = nil
                mind.path = []
            }
        }
        if before != .fighting, state.foes[i].awareness == .fighting {
            events.append(.spotted(id: f.id, at: f.head))
            // A shout: those nearby know where to look.
            for j in state.foes.indices where j != i && state.foes[j].kind.isSoldier && state.foes[j].isAlive && (state.foes[j].position - f.position).length < 5 { alert(j, to: mind.lastSeen) }
        }

        switch state.foes[i].awareness {
        case .calm:
            if f.activity != .walking && f.activity != .idle { begin(i, .walking) }
            guard !mind.route.isEmpty else {
                step(i, towards: nil, speed: 0, dt)
                return events
            }
            if time < mind.waitUntil {
                if f.activity != .idle { begin(i, .idle) }
                // Looks left and right while waiting.
                step(i, towards: nil, speed: 0, turning: 1, dt, facing: f.yaw + sin(time * 0.9 + Double(f.id)) * 0.5)
            } else {
                if f.activity != .walking { begin(i, .walking) }
                if walk(i, &mind, to: mind.route[mind.routeIndex % mind.route.count], speed: t.speed * 0.5, dt) {
                    mind.routeIndex += 1
                    mind.waitUntil = time + Double.random(in: 1.5...4, using: &generator)
                }
            }
        case .curious:
            if f.activity != .walking { begin(i, .walking) }
            guard let place = mind.lastSeen else {
                state.foes[i].awareness = .calm
                return events
            }
            // Stops, turns, then goes to look.
            if time - f.since < 1.1 {
                step(i, towards: nil, speed: 0, turning: 3, dt, facing: (place - f.position).heading)
            } else if walk(i, &mind, to: layout.nearestWalkable(to: place) ?? place, speed: t.speed * 0.6, dt) || time - f.since > 12 {
                state.foes[i].awareness = .searching
                mind.searchUntil = time + 8
                mind.lastSeen = nil
            }
        case .searching:
            if f.activity != .walking { begin(i, .walking) }
            if time > mind.searchUntil {
                state.foes[i].awareness = .calm
                mind.suspicion = 0
                mind.lastSeen = nil
                return events
            }
            let goal: Vec3
            if let place = mind.lastSeen { goal = place } else {
                goal = mind.pathGoal ?? openSpot(from: 0.8, to: 3.5) ?? f.position
            }
            if walk(i, &mind, to: layout.nearestWalkable(to: goal) ?? goal, speed: t.speed * 0.8, dt) {
                mind.lastSeen = nil
                mind.pathGoal = openSpot(from: 0.8, to: 4)
                mind.pathAt = -9
            }
        case .fighting:
            events += fight(i, &mind, dt, seen, &tokens)
        }
        return events
    }

    private mutating func fight(_ i: Int, _ mind: inout Mind, _ dt: Double, _ seen: Operative?, _ tokens: inout Int) -> [OperationEvent] {
        var events: [OperationEvent] = []
        let f = state.foes[i], t = f.kind.traits
        let place = seen?.position ?? mind.lastSeen ?? f.position
        let gap = (place - f.position).flat
        state.foes[i].aimPitch = atan2(place.y - 0.25 - (f.position.y + f.headHeight * 0.85), max(0.3, gap.length))

        switch f.activity {
        case .windingUp:
            step(i, towards: nil, speed: 0, turning: f.kind == .marksman ? (f.progress(at: time) < 0.8 ? 2.4 : 0) : 5, dt, facing: gap.heading)
            if time >= f.until {
                begin(i, .shooting, for: 3)
                mind.roundsLeft = f.kind == .marksman ? 1 : f.kind == .vanguard ? 7 : 3
                mind.nextRound = time
            }
            return events
        case .shooting:
            step(i, towards: nil, speed: 0, turning: 2.5, dt, facing: gap.heading)
            if mind.roundsLeft > 0, time >= mind.nextRound {
                mind.roundsLeft -= 1
                mind.nextRound = time + (f.kind == .vanguard ? 0.13 : 0.16)
                events.append(shoot(state.foes[i], at: place, isSeen: seen != nil))
            }
            if mind.roundsLeft == 0, time >= mind.nextRound {
                mind.nextAttack = time + t.attackEvery * Double.random(in: 0.7...1.3, using: &generator)
                // Changes position after a while instead of peeking at the same spot for ever.
                state.foes[i].attacks += 1
                if state.foes[i].attacks.isMultiple(of: 2) { mind.cover = nil }
                begin(i, mind.cover == nil ? .walking : .hiding)
            }
            return events
        default: break
        }

        if mind.cover == nil, f.kind != .vanguard, time - mind.pathAt > 0.5 || mind.pathGoal == nil {
            mind.cover = pickCover(for: f, against: place, isFlanker: mind.isFlanker)
            mind.pathAt = -9
        }
        let canShoot = seen != nil && time >= mind.nextAttack && gap.length < 10
        if let cover = mind.cover {
            let isThere = (cover.position - f.position).flat.length < 0.25
            if isThere {
                if f.activity != .hiding { begin(i, .hiding) }
                step(i, towards: nil, speed: 0, dt, facing: gap.heading)
                // Comes up only to shoot, and only when someone else is not already doing so.
                if time >= mind.nextAttack, tokens > 0, let prey = targets.min(by: { ($0.position - f.position).length < ($1.position - f.position).length }), canSee(f, prey) {
                    tokens -= 1
                    mind.quarry = prey.id
                    mind.lastSeen = prey.position
                    mind.lastSeenAt = time
                    begin(i, .windingUp, for: t.windUp)
                    events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
                } else if time - f.since > 7 {
                    mind.cover = nil
                    mind.lastSeenAt = min(mind.lastSeenAt, time - 2)
                }
                return events
            }
            if f.activity != .walking { begin(i, .walking) }
            _ = walk(i, &mind, to: cover.position, speed: t.speed * 1.25, dt, facing: seen == nil ? nil : gap.heading)
            // Under way it still shoots when the chance is good.
            if canShoot, tokens > 0, gap.length < 3 {
                tokens -= 1
                begin(i, .windingUp, for: t.windUp * 1.2)
                events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
            }
            return events
        }
        if canShoot, tokens > 0 {
            tokens -= 1
            begin(i, .windingUp, for: t.windUp)
            events.append(.windUp(id: f.id, kind: f.kind, at: f.head))
            return events
        }
        if f.activity != .walking { begin(i, .walking) }
        // The heavy one walks straight at you; the others keep a distance.
        let wanted = f.kind == .vanguard ? 2.0 : 3.2
        if seen == nil || gap.length > wanted + 0.6 {
            _ = walk(i, &mind, to: layout.nearestWalkable(to: place) ?? place, speed: t.speed, dt, facing: seen == nil ? nil : gap.heading)
        } else {
            let side = Vec3(heading: gap.heading + .pi / 2 * mind.side)
            let goal = f.position + side * 0.4
            if !layout.isWalkable(goal) { mind.side = -mind.side }
            step(i, towards: gap.length < 1.4 ? gap.normalized * -1 : layout.isWalkable(goal) ? side : nil, speed: t.speed * 0.45, dt, facing: gap.heading)
        }
        return events
    }

    /// Out of sight for the body, but with a view when standing up. Everyone takes a different place.
    private func pickCover(for f: Foe, against enemy: Vec3, isFlanker: Bool) -> CoverSpot? {
        let taken = minds.compactMap { $0.key != f.id ? $0.value.cover?.position : nil }
        let angle = (f.position - enemy).heading
        var best: (CoverSpot, Double)?
        for spot in layout.cover {
            let walk = (spot.position - f.position).flat.length, range = (spot.position - enemy).flat.length
            guard walk < 5, range > 1.4, range < 9, !taken.contains(where: { ($0 - spot.position).length < 0.7 }) else { continue }
            let toEnemy = (enemy - spot.position).flat.normalized
            // The furniture has to be on the side of the danger.
            guard spot.towards.dot(toEnemy) > 0.45, spot.isLow else { continue }
            let turn = abs(remainder((spot.position - enemy).heading - angle, 2 * .pi))
            let score = 3 - walk * 0.7 - abs(range - 3.2) * 0.35 + (isFlanker ? turn * 1.2 : 0)
            if score > best?.1 ?? 0 { best = (spot, score) }
        }
        guard let best, layout.path(from: f.position, to: best.0.position) != nil else { return nil }
        return best.0
    }

    /// Fast, but not faster than one can step aside, and stopped by real walls.
    private mutating func shoot(_ f: Foe, at place: Vec3, isSeen: Bool) -> OperationEvent {
        let muzzle = f.position + f.facing * 0.55 + Vec3(0, f.headHeight * 0.86, 0)
        let target = place + Vec3(0, -0.2, 0), way = target - muzzle
        let isHeavy = f.kind == .marksman
        // Steadier the harder it gets; worse against someone it cannot see.
        let error = (isHeavy ? 0.012 : 0.055) * (difficulty == .normal ? 1.35 : difficulty == .hard ? 1 : 0.7) * (isSeen ? 1 : 2.4)
        let yaw = f.yaw + turnStep(from: f.yaw, to: way.heading, limit: 0.12) + Double.random(in: -error...error, using: &generator)
        let rise = way.y / max(0.3, way.flat.length) + Double.random(in: -error...error, using: &generator)
        let slow = targets.map { pow(0.85, Double($0.level(.slowField))) }.min() ?? 1
        let velocity = (Vec3(heading: yaw) + Vec3(0, rise, 0)).normalized * ((isHeavy ? 17 : 8) * slow)
        state.shots.append(FoeShot(id: takeID(), kind: isHeavy ? .heavyRound : .round, position: muzzle, velocity: velocity, damage: f.kind.traits.damage * f.scale))
        return .gunshot(from: muzzle, heavy: isHeavy)
    }

    // MARK: Shots in the air

    mutating func moveShots(_ dt: Double) -> [OperationEvent] {
        var events: [OperationEvent] = [], kept: [FoeShot] = []
        for var s in state.shots {
            s.age += dt
            s.velocity.y -= s.gravity * dt
            let old = s.position, way = s.velocity * dt
            s.position = old + way
            var isGone = false
            for o in state.operatives where o.condition == .up && !o.isLost {
                // The body below the phone as an upright line; the nearest point of the way there counts.
                let t = way.length > 0 ? min(1, max(0, (o.position - old).flat.dot(way.flat) / max(1e-9, way.flat.dot(way.flat)))) : 0
                let p = old + way * t
                let y = min(o.position.y + 0.08, max(o.position.y - 0.75, p.y))
                let gap = (p - Vec3(o.position.x, y, o.position.z)).length
                if gap < s.radius + 0.17 {
                    events += hurt(o.id, s.damage, from: old - s.velocity.normalized * 2)
                    if s.kind == .spit { events.append(.burst(at: p)) }
                    isGone = true
                    break
                }
                if gap < 0.7, !s.hasPassed, (o.position - s.position).dot(s.velocity) < 0 {
                    s.hasPassed = true
                    events.append(.nearMiss(o.id, from: s.position))
                }
            }
            if isGone { continue }
            let hitsWall = way.length > 0 && !layout.map.isClear(from: old, to: s.position + way.normalized * 0.13)
            if hitsWall || s.position.y <= floor {
                let p = Vec3(old.x, max(floor + 0.02, old.y), old.z)
                if s.kind == .spit {
                    events.append(.burst(at: p))
                    if s.position.y <= floor + 0.1 { addHazard(.poison, at: p, radius: 0.5, for: 4) }
                } else if s.kind == .debris {
                    events.append(.slam(at: p, radius: 0.5))
                } else {
                    events.append(.impact(at: p))
                }
                continue
            }
            if s.age < 5 { kept.append(s) }
        }
        state.shots = kept
        return events
    }
}
