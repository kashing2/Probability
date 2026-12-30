import Foundation

/// Rules of the survival mode and of the missions, for one player or a team.
///
/// Runs on one phone, whose coordinates everything is in. The clock only advances with `update`, so pausing
/// means not calling it.
public struct OperationSession: Sendable {
    public struct Member: Equatable, Sendable {
        public var id: PlayerID
        public var name: String
        public var skill: SkillID

        public init(id: PlayerID, name: String, skill: SkillID) {
            self.id = id
            self.name = name
            self.skill = skill
        }
    }

    public internal(set) var state: OperationState
    public private(set) var layout: SpaceLayout
    /// How many foes may be around at once; the weaker the phone, the fewer.
    public var crowdLimit = 10
    /// For UI tests, where nobody fights back: hits still count, but the last point of health stays.
    public var cannotFall = false
    public private(set) var plan: MissionPlan?

    // What only the simulation needs to know.
    var minds: [Int: Mind] = [:]
    var queue: [FoeKind] = []
    var nextSpawn: TimeInterval = 0
    var chase: FlowField?
    private var chaseAt: TimeInterval = -1
    private var lookAt: TimeInterval = -1
    var nextID = 1
    var generator: SeededGenerator
    private var holding: Set<PlayerID> = []
    private var throwsInAir: [(at: TimeInterval, gadget: GadgetID, by: PlayerID, end: Vec3)] = []
    private var fightTime: TimeInterval = 0
    private var stageStartedAt: TimeInterval = 0
    var reinforceAt: TimeInterval?
    private var extractionSince: TimeInterval?
    private var poisonAt: [PlayerID: TimeInterval] = [:]
    /// The only place the current stampede comes from.
    var stampedeEntry: SpaceFeature?
    private var incidentAt: TimeInterval?
    private var nextUplinkSquad: TimeInterval = 0

    /// - Parameter firstWave: later than 1 only in tests.
    public init(config: OperationConfig, team: [Member], layout: SpaceLayout, seed: UInt64, firstWave: Int = 1) {
        self.layout = layout
        generator = SeededGenerator(seed: seed)
        state = OperationState(config: config)
        state.wave = firstWave - 1
        state.operatives = team.prefix(OperationConfig.maximumTeam).map {
            Operative(id: $0.id, name: $0.name, skill: $0.skill, position: Vec3(0, layout.map.floor + 1.4, 0), secondWinds: config.difficulty.secondWinds)
        }
    }

    // MARK: Queries

    var time: TimeInterval { state.time }
    var difficulty: RaidDifficulty { state.config.difficulty }
    var floor: Double { layout.map.floor }
    var isFrozen: Bool { state.operatives.contains { $0.skill == .jammer && time < $0.skillUntil } }
    func isUsing(_ skill: SkillID, _ o: Operative) -> Bool { o.skill == skill && time < o.skillUntil }
    /// Whom foes go for.
    var targets: [Operative] { state.operatives.filter { $0.condition == .up && !$0.isLost && !isUsing(.cloak, $0) } }

    public func result(for id: PlayerID) -> OperationResult {
        let me = state.operative(id), cleared = state.phase == .won
        let waves = state.config.mode.isSurvival ? max(0, state.phase == .fighting || state.isOver ? state.wave - 1 : state.wave) : state.mission.map { cleared ? $0.stageCount : $0.stage } ?? 0
        let isSilent = state.mission?.isSilent ?? false
        let bonus = Double(waves * 8 + (cleared ? 70 : 0) + (cleared && isSilent ? 40 : 0)) * difficulty.coins
        return OperationResult(config: state.config, isCleared: cleared, wavesCleared: waves, kills: me?.kills ?? 0, shots: me?.shots ?? 0, hits: me?.hits ?? 0, revives: me?.revives ?? 0,
                               score: state.operatives.reduce(0) { $0 + $1.score } + waves * 250 + (cleared ? 2500 : 0) + (cleared && isSilent ? 1500 : 0),
                               coins: (me?.coins ?? 0) + Int(bonus.rounded()), duration: fightTime, isSilent: isSilent)
    }

    // MARK: Input

    /// The scan goes on while playing.
    public mutating func setLayout(_ new: SpaceLayout) {
        layout = new
        chaseAt = -1
        for i in state.foes.indices { state.foes[i].position.y = state.foes[i].activity == .arriving ? state.foes[i].position.y : new.map.floor }
    }

    public mutating func move(_ id: PlayerID, to position: Vec3, yaw: Double, pitch: Double, isLost: Bool = false) {
        guard position.isFinite, yaw.isFinite, pitch.isFinite, let i = index(id) else { return }
        state.operatives[i].isLost = isLost
        guard !isLost else { return }
        state.operatives[i].position = position
        state.operatives[i].yaw = yaw
        state.operatives[i].pitch = pitch
    }

    /// Whether the action button is held down.
    public mutating func hold(_ id: PlayerID, _ isHolding: Bool) {
        if isHolding { holding.insert(id) } else { holding.remove(id) }
    }

    /// A player's phone has left the game.
    public mutating func leave(_ id: PlayerID) {
        state.operatives.removeAll { $0.id == id }
        holding.remove(id)
        if state.mission?.hostage?.follows == id { state.mission?.hostage?.follows = nil }
    }

    public mutating func mark(by id: PlayerID, at position: Vec3) -> [OperationEvent] {
        guard position.isFinite, index(id) != nil else { return [] }
        // One mark each; pointing at a foe reveals it.
        state.marks.removeAll { $0.by == id }
        let foe = state.foes.indices.filter { state.foes[$0].isPresent }.min { (state.foes[$0].chest - position).length < (state.foes[$1].chest - position).length }
        let isDanger = foe.map { (state.foes[$0].chest - position).length < 0.9 } ?? false
        if isDanger, let foe { state.foes[foe].spottedUntil = time + 10 }
        state.marks.append(TeamMark(id: takeID(), by: id, position: position, isDanger: isDanger, until: time + 12))
        return [.marked(by: id, at: position, isDanger: isDanger)]
    }

    public mutating func choose(_ boon: Boon, by id: PlayerID) -> Bool {
        guard let i = index(id), state.operatives[i].offer.contains(boon) else { return false }
        state.operatives[i].boons[boon, default: 0] += 1
        state.operatives[i].offer = []
        if boon == .vitality { state.operatives[i].health = min(state.operatives[i].maximumHealth, state.operatives[i].health + 25) }
        return true
    }

    public mutating func useSkill(_ id: PlayerID) -> [OperationEvent] {
        guard let i = index(id), !state.isOver, state.phase != .ready else { return [] }
        let o = state.operatives[i]
        guard o.condition == .up, o.skillCharge >= 1, time >= o.skillUntil else { return [] }
        state.operatives[i].skillCharge = 0
        state.operatives[i].skillUntil = time + o.skill.raidDuration
        if o.skill == .shield { state.operatives[i].shield = Double(SkillID.shieldStrength) }
        if o.skill == .radar { for f in state.foes.indices { state.foes[f].spottedUntil = max(state.foes[f].spottedUntil, time + o.skill.raidDuration) } }
        return [.skillUsed(id, o.skill)]
    }

    public mutating func throwGadget(_ gadget: GadgetID, by id: PlayerID, origin: Vec3, velocity: Vec3) -> [OperationEvent] {
        guard origin.isFinite, velocity.isFinite, velocity.length < 12, let o = state.operative(id), o.condition == .up, (origin - o.position).length < 2, !state.isOver else { return [] }
        let flight = GadgetFlight(origin: origin, velocity: velocity, floor: floor, duration: gadget.fuse, map: layout.map)
        throwsInAir.append((time + gadget.fuse, gadget, id, flight.end))
        return [.thrown(gadget, by: id, origin: origin, velocity: velocity)]
    }

    // MARK: Flow

    public mutating func start() -> [OperationEvent] {
        guard state.phase == .ready else { return [] }
        switch state.config.mode {
        case .survival:
            return beginWave()
        case .mission(let kind):
            let start = state.operatives.first?.position ?? .zero
            let plan = MissionPlan(kind: kind, difficulty: difficulty, layout: layout, start: start, teamSize: state.operatives.count, using: &generator)
            self.plan = plan
            state.mission = MissionState(stageCount: plan.stages.count, title: "", detail: "")
            state.phase = .fighting
            for _ in 0..<(2 + state.operatives.count) { dropSupply() }
            return beginStage(0)
        }
    }

    public mutating func update(dt rawDelta: Double) -> [OperationEvent] {
        guard rawDelta.isFinite else { return [] }
        let dt = min(max(0, rawDelta), 0.1)
        switch state.phase {
        case .ready, .won, .lost: return []
        case .fighting, .breather: break
        }
        state.time += dt
        fightTime += dt
        var events: [OperationEvent] = []

        refreshChase()
        events += advancePlayers(dt)
        if !isFrozen {
            events += spawnDue()
            events += moveFoes(dt)
            events += moveShots(dt)
            events += moveHostage(dt)
        }
        look()
        events += landThrows()
        events += advanceHazards()
        let now = time
        state.foes.removeAll { $0.activity == .dead && now >= $0.until }
        minds = minds.filter { id, _ in state.foes.contains { $0.id == id } }
        state.supplies.removeAll { now >= $0.expiresAt }
        state.marks.removeAll { now >= $0.until }
        if let incident = state.incident, time >= incident.until { state.incident = nil }

        events += checkTeam()
        guard !state.isOver else { return events }
        events += state.config.mode.isSurvival ? advanceSurvival() : advanceMission(dt)
        return events
    }

    /// Ends the current wave or stage at once. For UI tests, which cannot aim.
    public mutating func skip() {
        guard state.phase == .fighting else { return }
        queue = []
        reinforceAt = nil
        state.foes = []
        state.shots = []
        guard var mission = state.mission else { return }
        if mission.hostage != nil { mission.hostage?.isFree = true }
        for i in mission.objectives.indices { mission.objectives[i].isDone = true }
        state.mission = mission
    }

    // MARK: Survival

    private mutating func beginWave() -> [OperationEvent] {
        state.wave += 1
        state.phase = .fighting
        stampedeEntry = nil
        for i in state.operatives.indices {
            // Nobody waits longer than one wave.
            if state.operatives[i].condition != .up { stand(i, health: 60) }
            if let pick = state.operatives[i].offer.randomElement(using: &generator) { _ = choose(pick, by: state.operatives[i].id) }
        }
        let boss: FoeKind? = state.wave.isMultiple(of: 5) ? (state.wave.isMultiple(of: 10) ? .matriarch : .goliath) : nil
        queue = Self.composition(wave: state.wave, difficulty: difficulty, team: state.operatives.count, using: &generator)
        nextSpawn = time + 1.5
        incidentAt = boss == nil && state.wave >= 3 && Double.random(in: 0...1, using: &generator) < 0.55 ? time + Double.random(in: 4...9, using: &generator) : nil
        return [.waveStarted(state.wave, boss: boss)]
    }

    static func composition(wave: Int, difficulty: RaidDifficulty, team: Int, using generator: inout SeededGenerator) -> [FoeKind] {
        let crew = 0.7 + 0.3 * Double(max(1, team))
        var budget = Int(((4 + Double(wave) * 2.1) * difficulty.count * crew).rounded())
        var list: [FoeKind] = []
        if wave.isMultiple(of: 5) {
            list = [wave.isMultiple(of: 10) ? .matriarch : .goliath]
            budget /= 3
            // From the twentieth wave on they do not come alone.
            if wave >= 20 { list.append(wave.isMultiple(of: 10) ? .goliath : .matriarch) }
        }
        let options = FoeKind.allCases.filter { $0.isInfected && !$0.isBoss }
        while budget > 0 {
            let open = options.filter { kind in
                let t = kind.traits
                return t.cost <= budget && t.fromWave <= wave && !(kind == .screamer && list.filter { $0 == .screamer }.count >= 1 + wave / 10)
            }
            // The simple ones stay the majority, the special ones make the difference.
            guard let pick = open.max(by: { weight($0, wave) < weight($1, wave) }).flatMap({ _ in draw(open, wave, &generator) }) else { break }
            list.append(pick)
            budget -= pick.traits.cost
        }
        let bosses = list.filter(\.isBoss), rest = list.filter { !$0.isBoss }.shuffled(using: &generator)
        return bosses + rest
    }

    private static func weight(_ kind: FoeKind, _ wave: Int) -> Double {
        switch kind {
        case .shambler: 5
        case .mourner: 3.5
        case .sprinter: min(4, 1 + Double(wave) * 0.3)
        case .crawler: 1.6
        case .bloater: 1
        case .screamer: 0.7
        default: min(1.4, 0.4 + Double(wave) * 0.06)
        }
    }

    private static func draw(_ open: [FoeKind], _ wave: Int, _ generator: inout SeededGenerator) -> FoeKind? {
        var left = Double.random(in: 0..<open.reduce(0) { $0 + weight($1, wave) }, using: &generator)
        for kind in open {
            left -= weight(kind, wave)
            if left < 0 { return kind }
        }
        return open.last
    }

    /// Everything grows a little with every wave.
    var depth: Double { state.config.mode.isSurvival ? 1 + 0.06 * Double(max(0, state.wave - 1)) : 1 }

    private mutating func advanceSurvival() -> [OperationEvent] {
        var events: [OperationEvent] = []
        state.remaining = queue.count + state.foes.count { $0.isAlive }
        switch state.phase {
        case .fighting:
            if let at = incidentAt, time >= at {
                incidentAt = nil
                events += beginIncident([.blackout, .stampede, .leak].randomElement(using: &generator) ?? .blackout)
            }
            guard state.remaining == 0 else { return events }
            state.shots = []
            state.phase = .breather(until: time + 25)
            events.append(.waveCleared(state.wave))
            for i in state.operatives.indices {
                if state.operatives[i].condition != .up {
                    stand(i, health: 50)
                    events.append(.revived(state.operatives[i].id, by: nil))
                }
                events += heal(i, 15)
                state.operatives[i].offer = Array(Boon.allCases.filter { state.operatives[i].level($0) < Boon.maximumLevel }.shuffled(using: &generator).prefix(3))
            }
            events.append(.boonsOffered)
            let isDrop = state.wave % 5 == 4 || Double.random(in: 0...1, using: &generator) < 0.2
            for _ in 0..<(1 + state.operatives.count + (isDrop ? 3 : 0)) { dropSupply() }
            if isDrop { events += beginIncident(.airdrop) }
        case .breather(let until):
            // Eight seconds to pick things up, and no longer than needed once everyone has chosen.
            if time >= until || time >= until - 17 && state.operatives.allSatisfy(\.offer.isEmpty) { events += beginWave() }
        default: break
        }
        return events
    }

    private mutating func beginIncident(_ kind: Incident.Kind) -> [OperationEvent] {
        let duration: TimeInterval = switch kind { case .blackout: 22; case .stampede: 10; case .leak: 18; case .airdrop: 8 }
        state.incident = Incident(kind: kind, since: time, until: time + duration)
        switch kind {
        case .stampede:
            stampedeEntry = entry(for: .sprinter)?.feature
            queue.insert(contentsOf: Array(repeating: .sprinter, count: 2 + state.operatives.count) + [.mourner, .mourner], at: 0)
            nextSpawn = time + 1.5
        case .leak:
            for _ in 0..<2 {
                guard let spot = openSpot(from: 1.4, to: 4) else { continue }
                state.hazards.append(Hazard(id: takeID(), kind: .poison, center: spot, radius: 0.9, since: time, until: time + duration))
            }
        case .blackout, .airdrop: break
        }
        return [.incident(kind)]
    }

    // MARK: Missions

    private mutating func beginStage(_ number: Int) -> [OperationEvent] {
        guard let plan, plan.stages.indices.contains(number), var mission = state.mission else { return [] }
        let stage = plan.stages[number]
        mission.stage = number
        mission.title = stage.title
        mission.detail = stage.detail
        mission.objectives = stage.objectives
        mission.deadline = stage.limit.map { time + $0 }
        mission.isAlarmed = false
        if let spot = stage.hostage { mission.hostage = Hostage(position: spot, yaw: Double.random(in: -3...3, using: &generator)) }
        state.mission = mission
        stageStartedAt = time
        reinforceAt = nil
        extractionSince = nil
        for i in state.operatives.indices where state.operatives[i].condition == .out { stand(i, health: 60) }
        for post in stage.guards {
            var route = post.route
            // Not right in front of anyone.
            if let far = route.max(by: { nearestOperative(to: $0) < nearestOperative(to: $1) }), let i = route.firstIndex(of: far) { route = Array(route[i...] + route[..<i]) }
            add(post.kind, at: route.first ?? plan.extraction, route: route, isCommander: post.isCommander)
        }
        if number > 0 { for _ in 0..<2 { dropSupply() } }
        return [.stageStarted(title: stage.title, detail: stage.detail)]
    }

    private mutating func advanceMission(_ dt: Double) -> [OperationEvent] {
        guard var mission = state.mission, let plan else { return [] }
        var events: [OperationEvent] = []
        state.remaining = state.foes.count { $0.isAlive }
        if let hostage = mission.hostage, !hostage.isAlive { return lose(.hostageLost) }
        if let deadline = mission.deadline, time >= deadline { return lose(.timeUp) }

        // The first one who has seen enough calls the others.
        if !mission.isAlarmed, state.foes.contains(where: { $0.isPresent && $0.kind.isSoldier && $0.awareness == .fighting && (minds[$0.id]?.fightingFor ?? 0) > 1.4 }) {
            mission.isAlarmed = true
            mission.isSilent = false
            events.append(.alarm)
            if plan.stages[mission.stage].kind != .defend { reinforceAt = time + 7 }
            for f in state.foes.indices where state.foes[f].kind.isSoldier { alert(f, to: nil) }
        }
        if let at = reinforceAt, time >= at {
            reinforceAt = nil
            queue += Array(repeating: .vanta, count: 1 + state.operatives.count + (difficulty == .normal ? 0 : 1)) + (difficulty == .nightmare ? [.vanguard] : [])
        }

        let isExtractionOpen = mission.objectives.allSatisfy { $0.isDone || $0.kind == .extraction }
        for i in mission.objectives.indices where !mission.objectives[i].isDone {
            switch mission.objectives[i].kind {
            case .commander:
                mission.objectives[i].isDone = !state.foes.contains { minds[$0.id]?.isCommander == true && $0.isAlive }
            case .hostiles:
                mission.objectives[i].isDone = state.remaining == 0 && queue.isEmpty && reinforceAt == nil
            case .hostage:
                mission.objectives[i].isDone = mission.hostage?.isFree ?? true
            case .uplink where mission.objectives[i].progress > 0:
                let place = mission.objectives[i].position ?? .zero
                if state.operatives.contains(where: { $0.condition == .up && ($0.position - place).flat.length < mission.objectives[i].radius }) {
                    mission.objectives[i].progress = min(1, mission.objectives[i].progress + dt / uplinkDuration)
                    if mission.objectives[i].progress >= 1 { mission.objectives[i].isDone = true }
                }
                if time >= nextUplinkSquad {
                    nextUplinkSquad = time + 13
                    queue += [.vanta, .vanta] + (state.operatives.count > 1 ? [.vanta] : []) + (mission.objectives[i].progress > 0.45 ? [.vanguard] : []) + (difficulty == .normal ? [] : [.marksman])
                }
            case .extraction where isExtractionOpen:
                let place = mission.objectives[i].position ?? .zero
                let up = state.operatives.filter { $0.condition == .up }
                let hostageIsHere = mission.hostage.map { !$0.isFree || ($0.position - place).flat.length < 2.2 } ?? true
                let isTogether = !up.isEmpty && hostageIsHere && up.allSatisfy { ($0.position - place).flat.length < 1.2 } && !state.operatives.contains { $0.condition == .down }
                if isTogether {
                    let since = extractionSince ?? time
                    extractionSince = since
                    mission.objectives[i].progress = min(1, (time - since) / 2)
                    mission.objectives[i].isDone = time - since >= 2
                } else {
                    extractionSince = nil
                    mission.objectives[i].progress = 0
                }
            default: break
            }
            if mission.objectives[i].isDone {
                events.append(.objectiveDone(mission.objectives[i].kind, at: mission.objectives[i].position ?? state.operatives.first?.position ?? .zero))
                award(300)
            }
        }
        state.mission = mission
        if mission.objectives.allSatisfy(\.isDone) {
            award(500)
            if mission.stage + 1 < plan.stages.count {
                queue = []
                events += beginStage(mission.stage + 1)
            } else {
                state.phase = .won
                events.append(.won)
            }
        }
        return events
    }

    private var uplinkDuration: TimeInterval { difficulty == .normal ? 50 : difficulty == .hard ? 65 : 80 }

    private mutating func award(_ points: Int) {
        for i in state.operatives.indices { state.operatives[i].score += points / max(1, state.operatives.count) }
    }

    private mutating func lose(_ reason: OperationState.Defeat) -> [OperationEvent] {
        state.phase = .lost(reason)
        return [.lost(reason)]
    }

    private mutating func moveHostage(_ dt: Double) -> [OperationEvent] {
        guard var hostage = state.mission?.hostage, hostage.isFree, hostage.isAlive else { return [] }
        let up = state.operatives.filter { $0.condition == .up }
        if hostage.follows == nil || !up.contains(where: { $0.id == hostage.follows }) {
            hostage.follows = up.min { ($0.position - hostage.position).flat.length < ($1.position - hostage.position).flat.length }?.id
        }
        var wanted = 0.0
        if let leader = up.first(where: { $0.id == hostage.follows }) {
            let gap = (leader.position - hostage.position).flat
            if gap.length > (hostage.pace > 0.1 ? 1.0 : 1.35), let way = chaseDirection(from: hostage.position, to: leader.position) {
                wanted = min(1.25, gap.length * 0.8)
                hostage.yaw += turnStep(from: hostage.yaw, to: way.heading, limit: 4 * dt)
                let next = hostage.position + Vec3(heading: hostage.yaw) * (hostage.pace * dt)
                hostage.position = slide(from: hostage.position, to: next)
            } else {
                hostage.yaw += turnStep(from: hostage.yaw, to: gap.heading, limit: 1.5 * dt)
            }
        }
        hostage.pace += (wanted - hostage.pace) * min(1, 5 * dt)
        hostage.stride += hostage.pace * dt
        hostage.position.y = floor
        state.mission?.hostage = hostage
        return []
    }

    // MARK: Players

    func index(_ id: PlayerID) -> Int? { state.operatives.firstIndex { $0.id == id } }

    private mutating func advancePlayers(_ dt: Double) -> [OperationEvent] {
        var events: [OperationEvent] = []
        for i in state.operatives.indices {
            let o = state.operatives[i]
            if o.condition == .up {
                if time < o.skillUntil {
                    if o.skill == .heal { state.operatives[i].health = min(o.maximumHealth, o.health + dt * Double(SkillID.healAmount) / o.skill.raidDuration) }
                } else {
                    state.operatives[i].shield = 0
                    state.operatives[i].skillCharge = min(1, o.skillCharge + dt / o.skill.chargeTime * (1 + 0.4 * Double(o.level(.quickCharge))))
                }
                // Walking over something is enough.
                if let supply = state.supplies.first(where: { ($0.position - o.position).flat.length < 0.6 && isUseful($0.kind, for: o) }) { events += take(supply, by: i) }
                events += interact(i, dt)
            } else {
                state.operatives[i].interaction = nil
            }
        }
        // Help that stops halfway is not lost at once.
        let helped = Set(state.operatives.compactMap { $0.interaction?.kind == .revive && holding.contains($0.id) ? $0.interaction?.target : nil })
        for i in state.operatives.indices where state.operatives[i].condition == .down && !helped.contains(Int(state.operatives[i].id.rawValue)) {
            state.operatives[i].revival = max(0, state.operatives[i].revival - dt * 0.2)
        }
        return events
    }

    private func isUseful(_ kind: Supply.Kind, for o: Operative) -> Bool {
        switch kind {
        case .medkit: o.health < o.maximumHealth - 5
        case .armor: o.armor < 75
        default: true
        }
    }

    /// Finds what can be done here and does it while the button is held.
    private mutating func interact(_ i: Int, _ dt: Double) -> [OperationEvent] {
        let o = state.operatives[i], isHolding = holding.contains(o.id)
        // The phone is held out in front, so what counts is a point between it and the body.
        func gap(_ p: Vec3) -> Double { (p - o.position).flat.length }
        func isInView(_ p: Vec3) -> Bool { abs(remainder((p - o.position).heading - o.yaw, 2 * .pi)) < 0.6 }
        let old = o.interaction
        func carried(_ kind: Interaction.Kind, _ target: Int) -> Double { old?.kind == kind && old?.target == target ? old?.progress ?? 0 : 0 }

        if let j = state.operatives.indices.first(where: { $0 != i && state.operatives[$0].condition == .down && gap(state.operatives[$0].position) < 1.6 }) {
            let friend = state.operatives[j]
            if isHolding { state.operatives[j].revival = min(1, friend.revival + dt / 3.5) }
            state.operatives[i].interaction = Interaction(kind: .revive, title: "REVIVE \(friend.name.uppercased())", target: Int(friend.id.rawValue), progress: state.operatives[j].revival)
            guard state.operatives[j].revival >= 1 else { return [] }
            stand(j, health: 45)
            state.operatives[i].revives += 1
            state.operatives[i].score += 250
            state.operatives[i].interaction = nil
            return [.revived(friend.id, by: o.id)]
        }
        if let objective = state.mission?.objectives.first(where: { objective in
            guard !objective.isDone, let p = objective.position, gap(p) < 1.5 else { return false }
            switch objective.kind {
            case .files, .terminal, .crate, .beacon, .hostage: return true
            case .uplink: return objective.progress == 0
            case .commander, .hostiles, .extraction: return false
            }
        }) {
            let (title, seconds): (String, Double) = switch objective.kind {
            case .files: ("TAKE FILES", 1.2)
            case .terminal: ("COPY DATA", 5)
            case .crate: ("SECURE CRATE", 0.9)
            case .beacon: ("SHUT DOWN BEACON", 3)
            case .uplink: ("START UPLINK", 2)
            default: ("FREE HOSTAGE", 3)
            }
            let kind: Interaction.Kind = objective.kind == .hostage ? .free : .objective
            let progress = isHolding ? carried(kind, objective.id) + dt / seconds : max(0, carried(kind, objective.id) - dt)
            state.operatives[i].interaction = Interaction(kind: kind, title: title, target: objective.id, progress: min(1, progress))
            guard progress >= 1, let k = state.mission?.objectives.firstIndex(where: { $0.id == objective.id }) else { return [] }
            state.operatives[i].interaction = nil
            state.operatives[i].score += 150
            if objective.kind == .uplink {
                state.mission?.objectives[k].progress = 0.001
                nextUplinkSquad = time + 3
                return [.alarm]
            }
            if objective.kind == .hostage {
                state.mission?.hostage?.isFree = true
                state.mission?.hostage?.follows = o.id
                return [.hostageFreed]
            }
            state.mission?.objectives[k].isDone = true
            return [.objectiveDone(objective.kind, at: objective.position ?? o.position)]
        }
        // Reaching for something in view spares a walk between real furniture.
        if let supply = state.supplies.filter({ gap($0.position) < 2.4 && isInView($0.position) && isUseful($0.kind, for: o) }).min(by: { gap($0.position) < gap($1.position) }) {
            let progress = isHolding ? carried(.take, supply.id) + dt / 0.35 : 0
            state.operatives[i].interaction = Interaction(kind: .take, title: "TAKE \(supply.kind.name)", target: supply.id, progress: min(1, progress))
            if progress >= 1 {
                state.operatives[i].interaction = nil
                return take(supply, by: i)
            }
            return []
        }
        state.operatives[i].interaction = nil
        return []
    }

    private mutating func take(_ supply: Supply, by i: Int) -> [OperationEvent] {
        state.supplies.removeAll { $0.id == supply.id }
        var events: [OperationEvent] = [.taken(state.operatives[i].id, supply.kind)]
        switch supply.kind {
        case .medkit: events += heal(i, 45)
        case .armor: state.operatives[i].armor = min(80, state.operatives[i].armor + 40)
        case .stimulant: state.operatives[i].stimulatedUntil = time + 10
        case .coins: for j in state.operatives.indices { state.operatives[j].coins += 10 }
        case .ammo, .grenade: break
        }
        return events
    }

    mutating func heal(_ i: Int, _ amount: Double) -> [OperationEvent] {
        let healed = min(amount, state.operatives[i].maximumHealth - state.operatives[i].health)
        guard healed >= 1, state.operatives[i].condition == .up else { return [] }
        state.operatives[i].health += healed
        return [.healed(state.operatives[i].id, Int(healed.rounded()))]
    }

    private mutating func stand(_ i: Int, health: Double) {
        state.operatives[i].condition = .up
        state.operatives[i].health = health
        state.operatives[i].revival = 0
        state.operatives[i].stimulatedUntil = 0
        // A moment to breathe: whoever stands close is pushed off its feet.
        let place = state.operatives[i].position
        for f in state.foes.indices where state.foes[f].isPresent && !state.foes[f].kind.isBoss && (state.foes[f].position - place).flat.length < 2.2 { stun(f, for: 2) }
    }

    mutating func hurt(_ id: PlayerID, _ raw: Double, from origin: Vec3) -> [OperationEvent] {
        guard let i = index(id), state.operatives[i].condition == .up, !state.isOver else { return [] }
        var left = raw * difficulty.damage * pow(0.85, Double(state.operatives[i].level(.plating)))
        let shielded = min(state.operatives[i].shield, left)
        state.operatives[i].shield -= shielded
        left -= shielded
        guard left > 0 else { return [.shieldHeld(id, from: origin)] }
        // Plates take half of what comes through.
        let plated = min(state.operatives[i].armor, left * 0.5)
        state.operatives[i].armor -= plated
        left -= plated
        state.operatives[i].health = max(cannotFall ? 1 : -.infinity, state.operatives[i].health - left)
        return [.hurt(id, amount: max(1, Int(left.rounded())), from: origin)]
    }

    /// Who is down, who gets up, and whether anyone is left.
    private mutating func checkTeam() -> [OperationEvent] {
        var events: [OperationEvent] = []
        let isAlone = state.operatives.count == 1
        for i in state.operatives.indices {
            switch state.operatives[i].condition {
            case .up where state.operatives[i].health <= 0:
                state.operatives[i].health = 0
                state.operatives[i].condition = .down
                state.operatives[i].revival = 0
                state.operatives[i].skillUntil = 0
                state.operatives[i].downUntil = time + (isAlone ? 3 : 35)
                events.append(.down(state.operatives[i].id))
            case .down where time >= state.operatives[i].downUntil:
                if isAlone, state.operatives[i].secondWinds > 0 {
                    state.operatives[i].secondWinds -= 1
                    stand(i, health: 50)
                    events.append(.revived(state.operatives[i].id, by: nil))
                } else if !isAlone {
                    state.operatives[i].condition = .out
                    events.append(.out(state.operatives[i].id))
                }
            default: break
            }
        }
        let canGetUp = isAlone && (state.operatives.first?.secondWinds ?? 0) > 0
        if state.operatives.isEmpty || !state.operatives.contains(where: { $0.condition == .up }), !canGetUp { events += lose(.teamDown) }
        return events
    }

    // MARK: Things that lie around

    mutating func takeID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    /// Free floor within reach of the team.
    mutating func openSpot(from low: Double, to high: Double) -> Vec3? {
        let people = state.operatives.filter { $0.condition == .up }
        guard let someone = people.randomElement(using: &generator) ?? state.operatives.first else { return nil }
        let field = layout.field(to: [someone.position], limit: high * 1.6)
        for _ in 0..<40 {
            let a = Double.random(in: 0..<(2 * .pi), using: &generator), d = Double.random(in: low...high, using: &generator)
            let p = Vec3(someone.position.x + cos(a) * d, floor, someone.position.z + sin(a) * d)
            guard layout.isWalkable(p), field.distance(from: p) != nil, !state.supplies.contains(where: { ($0.position - p).length < 0.6 }) else { continue }
            return p
        }
        return nil
    }

    private mutating func dropSupply() {
        guard state.supplies.count < 9, let spot = openSpot(from: 0.9, to: 4.5) else { return }
        state.supplies.append(Supply(id: takeID(), kind: pickSupply(), position: spot, expiresAt: time + 75))
    }

    private mutating func pickSupply() -> Supply.Kind {
        let isHurt = state.operatives.contains { $0.condition == .up && $0.health < $0.maximumHealth * 0.6 }
        let weights: [(Supply.Kind, Double)] = [(.ammo, 3.5), (.medkit, isHurt ? 5 : 1.5), (.armor, 1.6), (.grenade, 1.6), (.stimulant, 0.8), (.coins, 0.7)]
        var left = Double.random(in: 0..<weights.reduce(0) { $0 + $1.1 }, using: &generator)
        for (kind, weight) in weights {
            left -= weight
            if left < 0 { return kind }
        }
        return .ammo
    }

    mutating func maybeDrop(at p: Vec3) {
        guard state.supplies.count < 9, Double.random(in: 0...1, using: &generator) < 0.09, layout.isWalkable(p) else { return }
        state.supplies.append(Supply(id: takeID(), kind: pickSupply(), position: Vec3(p.x, floor, p.z), expiresAt: time + 40))
    }

    mutating func addHazard(_ kind: Hazard.Kind, at p: Vec3, radius: Double, for duration: TimeInterval) {
        state.hazards.append(Hazard(id: takeID(), kind: kind, center: Vec3(p.x, floor, p.z), radius: radius, since: time, until: time + duration))
        if state.hazards.count > 6 { state.hazards.removeFirst() }
    }

    private mutating func advanceHazards() -> [OperationEvent] {
        let now = time
        state.hazards.removeAll { now >= $0.until }
        var events: [OperationEvent] = []
        for hazard in state.hazards where hazard.kind == .poison && time > hazard.since + 0.8 {
            for o in state.operatives where o.condition == .up && (o.position - hazard.center).flat.length < hazard.radius && time >= poisonAt[o.id] ?? 0 {
                poisonAt[o.id] = time + 0.7
                events.append(.poisoned(o.id))
                events += hurt(o.id, 5, from: hazard.center + Vec3(0, 0.3, 0))
            }
        }
        return events
    }

    private mutating func landThrows() -> [OperationEvent] {
        var events: [OperationEvent] = []
        let now = time, due = throwsInAir.filter { $0.at <= now }
        throwsInAir.removeAll { $0.at <= now }
        for item in due {
            events.append(.gadget(item.gadget, at: item.end))
            switch item.gadget {
            case .frag:
                events += explode(at: item.end, radius: 2.6, damage: 260, by: item.by)
                for o in state.operatives where o.condition == .up {
                    // Forgiving: most throws in a living room are close ones.
                    if let damage = GadgetID.blastDamage(at: GadgetID.distance(from: item.end, toBodyBelow: o.position) * 1.4) { events += hurt(o.id, Double(damage) * 0.35, from: item.end) }
                }
            case .flash:
                for f in state.foes.indices where state.foes[f].isPresent && (state.foes[f].position - item.end).length < 5 && layout.map.isClear(from: item.end + Vec3(0, 0.6, 0), to: state.foes[f].head) {
                    stun(f, for: state.foes[f].kind.isBoss ? 1.5 : 3.5)
                }
            case .smoke:
                addHazard(.smoke, at: item.end, radius: GadgetID.smokeRadius, for: GadgetID.smokeDuration)
            }
        }
        return events
    }

    // MARK: Eyes of the team

    private mutating func look() {
        guard time - lookAt > 0.2 else { return }
        lookAt = time
        let seers = state.operatives.filter { $0.condition != .out && !$0.isLost }
        let isScanning = state.operatives.contains { isUsing(.radar, $0) }
        for f in state.foes.indices where state.foes[f].isPresent {
            let target = state.foes[f].chest
            let isSeen = isScanning || seers.contains { o in
                let way = target - o.position
                return way.length < 9 && abs(remainder(way.heading - o.yaw, 2 * .pi)) < 0.65 && layout.map.isClear(from: o.position, to: target)
            }
            if isSeen { state.foes[f].spottedUntil = max(state.foes[f].spottedUntil, time + 3.5) }
        }
    }

    private mutating func refreshChase() {
        guard time - chaseAt > 0.22 || chase == nil else { return }
        chaseAt = time
        chase = layout.field(to: targets.map(\.position), limit: 30)
    }

    func nearestOperative(to p: Vec3) -> Double { state.operatives.map { ($0.position - p).flat.length }.min() ?? 9 }
}

extension GadgetFlight {
    /// Stops at the walls and furniture of a real room.
    public init(origin: Vec3, velocity: Vec3, floor: Double, duration: TimeInterval, map: SpaceMap) {
        let free = GadgetFlight(origin: origin, velocity: velocity, floor: floor, duration: duration)
        guard let hit = free.path.indices.dropFirst().first(where: { i in
            guard case .blocked(let height) = map.ground(SpaceMap.cell(at: free.path[i])) else { return false }
            return free.path[i].y < map.floor + height - 0.05
        }) else {
            self = free
            return
        }
        // Drops down in front of it.
        let before = free.path[max(0, hit - 2)]
        let rest = GadgetFlight(origin: before, velocity: velocity.flat * -0.12, floor: floor, duration: max(1.0 / 60, duration - Double(hit) / 60))
        self.init(path: Array(free.path[..<hit]) + rest.path.dropFirst())
    }
}
