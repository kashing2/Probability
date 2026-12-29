#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

public struct SimulatedCamera: Equatable, Sendable {
    public var position: Vec3
    /// Radians; 0 looks down -Z, positive turns left.
    public var yaw: Double
    /// Radians; positive looks up.
    public var pitch: Double
    /// Vertical field of view, radians.
    public var fieldOfView: Double

    public init(position: Vec3 = Vec3(0, 1.5, 0), yaw: Double = 0, pitch: Double = 0, fieldOfView: Double = 0.9) {
        self.position = position
        self.yaw = yaw
        self.pitch = pitch
        self.fieldOfView = fieldOfView
    }

    private var focal: Double { 0.5 / tan(fieldOfView / 2) }

    /// Where a phone at `point` would be seen.
    public func sighting(of player: PlayerID, at point: Vec3, aspect: Double) -> PhoneSighting {
        PhoneSighting(player: player, point: project(point, aspect: aspect), distance: (point - position).length, focal: focal,
                      world: point)
    }

    /// Projects a world point to tracking space, or nil when behind the camera.
    public func project(_ point: Vec3, aspect: Double) -> CGPoint? {
        let d = point - position
        let x = d.x * cos(yaw) - d.z * sin(yaw)
        let forward = -d.x * sin(yaw) - d.z * cos(yaw)
        let depth = forward * cos(pitch) + d.y * sin(pitch)
        let y = d.y * cos(pitch) - forward * sin(pitch)
        guard depth > 0.2 else { return nil }
        return CGPoint(x: aspect / 2 + x / depth * focal, y: 0.5 - y / depth * focal)
    }
}

/// Synthetic people walking around the camera. Feeds the real tracker and hit resolver so
/// menus, rules and HUD can be exercised without a camera. Not a substitute for device tests.
public struct SimulatedWorld: Sendable {
    private struct Walker {
        var player: PlayerID?
        var angle: Double
        var distance: Double
        var phase: Double
    }

    private static let skeleton: [BodyJoint: Vec3] = [
        .leftShoulder: Vec3(0.2, 1.42, 0), .rightShoulder: Vec3(-0.2, 1.42, 0),
        .leftElbow: Vec3(0.3, 1.15, 0), .rightElbow: Vec3(-0.3, 1.15, 0),
        .leftWrist: Vec3(0.32, 0.9, 0), .rightWrist: Vec3(-0.32, 0.9, 0),
        .leftHip: Vec3(0.13, 0.95, 0), .rightHip: Vec3(-0.13, 0.95, 0),
        .leftKnee: Vec3(0.14, 0.5, 0), .rightKnee: Vec3(-0.14, 0.5, 0),
        .leftAnkle: Vec3(0.15, 0.08, 0), .rightAnkle: Vec3(-0.15, 0.08, 0)
    ]

    private var walkers: [Walker] = []

    public init() {}

    /// Includes one bystander without a phone, who must never be hittable.
    public mutating func setPlayers(_ players: [PlayerID], includeBystander: Bool = true) {
        let slots: [PlayerID?] = players.map { $0 } + (includeBystander ? [nil] : [])
        walkers = slots.enumerated().map { i, player in
            let spread = Double(i) - Double(slots.count - 1) / 2
            return Walker(player: player, angle: spread * 0.5, distance: 3.5 + Double(i % 3) * 0.9, phase: Double(i) * 1.7)
        }
    }

    public func observe(camera: SimulatedCamera, aspect: Double,
                        time: TimeInterval) -> (detections: [PersonDetection], phones: [PhoneSighting]) {
        var detections: [PersonDetection] = []
        var phones: [PhoneSighting] = []
        for walker in walkers {
            let angle = walker.angle + sin(time * 0.35 + walker.phase) * 0.16
            let distance = walker.distance + sin(time * 0.22 + walker.phase) * 0.5
            // Feet stay on a floor 1.5 m below the starting eye height.
            let foot = Vec3(-sin(angle) * distance, camera.position.y - 1.5, -cos(angle) * distance)
            var joints: [BodyJoint: JointSample] = [:]
            for (joint, local) in Self.skeleton {
                let swing = joint == .leftAnkle || joint == .rightWrist ? 1.0 : joint == .rightAnkle || joint == .leftWrist ? -1.0 : 0
                let offset = Vec3(local.x * cos(angle) + sin(time * 4 + walker.phase) * 0.06 * swing, local.y, -local.x * sin(angle))
                guard let p = camera.project(foot + offset, aspect: aspect),
                      (-0.1...(aspect + 0.1)).contains(Double(p.x)), (-0.1...1.1).contains(Double(p.y)) else { continue }
                joints[joint] = JointSample(position: p, confidence: 0.9)
            }
            if let player = walker.player {
                // Held in front of the chest, towards the camera.
                let hands = foot + Vec3(sin(angle) * 0.3, 1.25, cos(angle) * 0.3)
                phones.append(camera.sighting(of: player, at: hands, aspect: aspect))
            }
            let pose = BodyPose(joints: joints)
            guard pose.torsoCenter != nil else { continue }
            detections.append(PersonDetection(pose: pose, depth: (foot - camera.position).length))
        }
        return (detections, phones)
    }
}

/// A scripted participant that talks to the host through the normal client protocol.
public struct BotClient: Sendable {
    public private(set) var session: ClientSession
    private var generator: SeededGenerator
    private var nextShot: TimeInterval?
    private var shotID: UInt32 = 0
    private var shotsInMagazine: Int
    private var reloadUntil: TimeInterval = 0
    private var weapon: WeaponDefinition
    private var shoppedRound = 0
    /// A frag this bot threw, and at whom.
    private var frag: (id: UInt32, target: PlayerID, goesOff: TimeInterval)?
    let choice: SkillID
    /// Chance that a shot is aimed well enough to claim a hit.
    private let skill: Double

    public init(seed: UInt64, skill: Double = 0.35, now: TimeInterval) {
        session = ClientSession(now: now)
        generator = SeededGenerator(seed: seed)
        choice = SkillID.allCases[Int(seed % UInt64(SkillID.allCases.count))]
        weapon = WeaponCatalog.standard[.p12]
        shotsInMagazine = weapon.magazineSize
        self.skill = skill
    }

    public mutating func join(roomCode: String, nickname: String) -> Envelope {
        session.outgoing(.join(JoinRequest(nickname: nickname, accent: .violet,
                                           loadout: Loadout(primary: .p12, secondary: .vx4, skill: choice), roomCode: roomCode)))
    }

    private var operation: OperationState?
    private var lastPose: TimeInterval = 0

    public mutating func receive(_ envelope: Envelope, now: TimeInterval) {
        for event in session.receive(envelope, now: now) { if case .operation(let update) = event { operation = update.state } }
    }

    /// Stands beside the first player and shoots at whatever comes near.
    private mutating func operate(now: TimeInterval) -> [Envelope] {
        guard let id = session.playerID, let operation, let leader = operation.operatives.first(where: { $0.id != id }) else { return [] }
        guard now - lastPose > 0.1 else { return [] }
        lastPose = now
        let place = leader.position + Vec3(heading: leader.yaw - .pi / 2) * 0.9
        let foe = operation.foes.filter { $0.isPresent && $0.activity != .arriving }.min { ($0.position - place).length < ($1.position - place).length }
        let way = (foe?.chest ?? place + leader.position.flat) - place
        var output = [session.outgoing(.operate(.pose(place, yaw: way.heading, pitch: 0, isLost: false, isHolding: true)))]
        if operation.operative(id)?.offer.first.map({ output.append(session.outgoing(.operate(.choose($0)))) }) != nil { return output }
        if foe != nil, now >= nextShot ?? 0 {
            nextShot = now + Double.random(in: 0.5...1.2, using: &generator)
            output.append(session.outgoing(.operate(.fire(origin: place, direction: way.normalized, .p12, spread: 0, isSteady: false))))
        }
        return output
    }

    public mutating func update(now: TimeInterval) -> [Envelope] {
        var output: [Envelope] = []
        if let ping = session.heartbeat(now: now) { output.append(ping) }
        guard let snapshot = session.snapshot else {
            nextShot = nil
            shotsInMagazine = weapon.magazineSize
            if session.myEntry?.isReady == false { output.append(session.outgoing(.setReady(true))) }
            return output
        }
        if case .linking(let linked) = snapshot.phase, let me = session.me, !linked.contains(me.id) {
            output.append(session.outgoing(.linked(snapshot.players.map(\.id).filter { $0 != me.id })))
        }
        if case .shopping = snapshot.phase, let me = session.me, shoppedRound != snapshot.round {
            shoppedRound = snapshot.round
            let affordable = WeaponID.allCases.filter { !DuelRule.isSidearm($0) && ShopItem.weapon($0).price <= me.cash }
            if me.loadout.primary == me.loadout.secondary, let pick = affordable.randomElement(using: &generator) { output.append(session.outgoing(.buy(.weapon(pick)))) }
            output += [session.outgoing(.buy(.gadget(.frag))), session.outgoing(.setDoneShopping(true))]
            shotsInMagazine = 0
        }
        if let thrown = frag, now >= thrown.goesOff {
            frag = nil
            output.append(session.outgoing(.blast(throwID: thrown.id, [BlastReach(player: thrown.target, distance: .random(in: 0.8...2.6, using: &generator))])))
        }
        guard snapshot.phase.isActive, let me = session.me, me.isAlive, session.clock.isSynchronized else {
            nextShot = nil
            if session.me?.isAlive == false { shotsInMagazine = weapon.magazineSize }
            return output
        }
        if snapshot.config.mode == .coop { return output + operate(now: now) }
        if me.skillCharge >= 1, Double.random(in: 0...1, using: &generator) < 0.02 { output.append(session.outgoing(.useSkill)) }
        guard let due = nextShot else {
            nextShot = now + Double.random(in: 2...4, using: &generator)
            return output
        }
        // A gun game hands out other weapons.
        if weapon.id != me.loadout.primary {
            weapon = WeaponCatalog.standard[me.loadout.primary]
            shotsInMagazine = weapon.magazineSize
            reloadUntil = 0
        }
        guard now >= due, now >= reloadUntil else { return output }
        nextShot = now + Double.random(in: 1.5...3.5, using: &generator)
        let hostTime = session.clock.hostTime(local: now)
        if shotsInMagazine == 0 {
            shotsInMagazine = weapon.magazineSize
            reloadUntil = now + weapon.reloadDuration
            return output + [session.outgoing(.reloadStarted(weapon.id, at: hostTime))]
        }
        shotsInMagazine -= 1
        shotID += 1
        let isTeamMode = snapshot.config.mode.isTeamBased
        let targets = snapshot.players.filter {
            $0.id != me.id && $0.isAlive && !$0.hasForfeited && !(isTeamMode && $0.team == me.team)
        }
        if me.gadgets > 0, me.loadout.gadget == .frag, frag == nil, let target = targets.randomElement(using: &generator), Double.random(in: 0...1, using: &generator) < 0.2 {
            // Bots stand nowhere in particular, so the distance is made up.
            frag = (shotID, target.id, now + GadgetID.frag.fuse)
            output.append(session.outgoing(.throwGadget(GadgetThrow(id: shotID, gadget: .frag, at: hostTime, origin: Vec3(0, 1.3, -0.2), velocity: Vec3(0.3, 2.4, -3),
                                                                    floor: 0, thrower: Vec3(0, 1.3, 0), others: [.init(player: target.id, position: Vec3(0, 1.4, -4.3))]))))
        }
        var claim: HitClaim?
        if let target = targets.randomElement(using: &generator), Double.random(in: 0...1, using: &generator) < skill {
            claim = HitClaim(target: target.id, zone: .torso, identityConfidence: 0.9, snapshotAge: 0.05, distance: 4)
        }
        output.append(session.outgoing(.shot(ShotReport(shotID: shotID, weapon: weapon.id, firedAt: hostTime, claim: claim))))
        return output
    }
}
