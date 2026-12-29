import Foundation

/// Joints of the skinned characters, in the order of `BONES` in generate_humans.py.
public enum HumanoidJoint: Int, CaseIterable, Sendable {
    case pelvis, spine1, spine2, spine3, neck, head, jaw
    case clavicleL, upperArmL, lowerArmL, handL, clavicleR, upperArmR, lowerArmR, handR
    case thighL, calfL, footL, ballL, thighR, calfR, footR, ballR

    public var parent: HumanoidJoint? {
        switch self {
        case .pelvis: nil
        case .spine1, .thighL, .thighR: .pelvis
        case .spine2: .spine1
        case .spine3: .spine2
        case .neck, .clavicleL, .clavicleR: .spine3
        case .head: .neck
        case .jaw: .head
        case .upperArmL: .clavicleL
        case .lowerArmL: .upperArmL
        case .handL: .lowerArmL
        case .upperArmR: .clavicleR
        case .lowerArmR: .upperArmR
        case .handR: .lowerArmR
        case .calfL: .thighL
        case .footL: .calfL
        case .ballL: .footL
        case .calfR: .thighR
        case .footR: .calfR
        case .ballR: .footR
        }
    }

    /// Name in the model files.
    public var name: String {
        switch self {
        case .pelvis: "pelvis"
        case .spine1: "spine_01"
        case .spine2: "spine_02"
        case .spine3: "spine_03"
        case .neck: "neck_01"
        case .head: "head"
        case .jaw: "jaw"
        case .clavicleL: "clavicle_l"
        case .upperArmL: "upperarm_l"
        case .lowerArmL: "lowerarm_l"
        case .handL: "hand_l"
        case .clavicleR: "clavicle_r"
        case .upperArmR: "upperarm_r"
        case .lowerArmR: "lowerarm_r"
        case .handR: "hand_r"
        case .thighL: "thigh_l"
        case .calfL: "calf_l"
        case .footL: "foot_l"
        case .ballL: "ball_l"
        case .thighR: "thigh_r"
        case .calfR: "calf_r"
        case .footR: "foot_r"
        case .ballR: "ball_r"
        }
    }
}

/// Where the joints of one model are at rest. The model looks along -Z, its left is -X, the floor is y = 0.
public struct HumanoidRig: Equatable, Sendable {
    public let rest: [Vec3]

    /// - Parameter rest: a position per joint, in the order of `HumanoidJoint`.
    public init?(rest: [Vec3]) {
        guard rest.count == HumanoidJoint.allCases.count, rest.allSatisfy(\.isFinite) else { return nil }
        self.rest = rest
    }

    subscript(_ j: HumanoidJoint) -> Vec3 { rest[j.rawValue] }
    /// From its parent, at rest.
    public func offset(_ j: HumanoidJoint) -> Vec3 { j.parent.map { self[j] - self[$0] } ?? self[j] }
    var legLength: Double { (self[.thighL] - self[.footL]).length }
    var hipHeight: Double { self[.pelvis].y }
}

/// One frame of a body: a turn for every joint and where the pelvis is.
public struct HumanoidPose: Equatable, Sendable {
    public internal(set) var turns = [Quat](repeating: .identity, count: HumanoidJoint.allCases.count)
    /// Of the pelvis, in the model's space.
    public internal(set) var pelvis: Vec3
    /// Where the weapon in the hands is, in the model's space.
    public internal(set) var weapon: (position: Vec3, turn: Quat)?

    public static func == (a: HumanoidPose, b: HumanoidPose) -> Bool {
        a.turns == b.turns && a.pelvis == b.pelvis && a.weapon?.position == b.weapon?.position && a.weapon?.turn == b.weapon?.turn
    }

    init(rig: HumanoidRig) { pelvis = rig[.pelvis] }

    public subscript(_ j: HumanoidJoint) -> Quat {
        get { turns[j.rawValue] }
        set { turns[j.rawValue] = newValue }
    }

    /// Position and turn of a joint in the model's space.
    public func world(_ j: HumanoidJoint, _ rig: HumanoidRig) -> (position: Vec3, turn: Quat) {
        guard let parent = j.parent else { return (pelvis, self[j]) }
        let p = world(parent, rig)
        return (p.position + p.turn.act(rig.offset(j)), p.turn * self[j])
    }

    mutating func turn(_ j: HumanoidJoint, _ q: Quat) { self[j] = self[j] * q }

    /// Bends an arm so the hand is at `target`, with the elbow towards `hint`.
    mutating func reach(_ side: Side, to target: Vec3, elbow hint: Vec3, along: Vec3?, _ rig: HumanoidRig) {
        let (upper, lower, hand) = side.arm
        guard let parent = upper.parent else { return }
        let base = world(parent, rig), shoulder = base.position + base.turn.act(rig.offset(upper))
        let a = rig.offset(lower).length, b = rig.offset(hand).length
        let way = target - shoulder, d = min(a + b - 0.002, max(abs(a - b) + 0.002, way.length)), ahead = way.normalized
        let side = (hint - ahead * hint.dot(ahead)).normalized
        let along1 = (a * a + d * d - b * b) / (2 * d), out = max(0, a * a - along1 * along1).squareRoot()
        let elbow = shoulder + ahead * along1 + side * out, wrist = shoulder + ahead * d
        let upperTurn = Quat(from: base.turn.act(rig.offset(lower)), to: elbow - shoulder) * base.turn
        self[upper] = base.turn.inverse * upperTurn
        let lowerTurn = Quat(from: upperTurn.act(rig.offset(hand)), to: wrist - elbow) * upperTurn
        self[lower] = upperTurn.inverse * lowerTurn
        guard let along else { return }
        // The hand points on along the weapon.
        let reach = rig.offset(hand).normalized
        self[hand] = lowerTurn.inverse * (Quat(from: lowerTurn.act(reach), to: along) * lowerTurn)
    }

    enum Side {
        case left, right
        var arm: (HumanoidJoint, HumanoidJoint, HumanoidJoint) { self == .left ? (.upperArmL, .lowerArmL, .handL) : (.upperArmR, .lowerArmR, .handR) }
        var leg: (HumanoidJoint, HumanoidJoint, HumanoidJoint) { self == .left ? (.thighL, .calfL, .footL) : (.thighR, .calfR, .footR) }
        /// 1 for the left, whose arm goes down with a positive roll.
        var sign: Double { self == .left ? 1 : -1 }
    }

    /// Lifts or lowers the body until its lowest part touches the floor.
    mutating func ground(_ rig: HumanoidRig) {
        var low = Double.infinity
        for (j, thickness) in [(HumanoidJoint.footL, rig[.footL].y), (.footR, rig[.footR].y), (.ballL, rig[.ballL].y), (.ballR, rig[.ballR].y), (.calfL, 0.06), (.calfR, 0.06), (.pelvis, 0.12)] {
            low = min(low, world(j, rig).position.y - thickness)
        }
        rise(by: -low)
    }

    /// The same for a body that lies down, where anything can touch the floor.
    mutating func lay(_ rig: HumanoidRig) {
        let size = rig.hipHeight / 0.95
        var low = Double.infinity
        for (j, thickness) in [(HumanoidJoint.pelvis, 0.11), (.spine3, 0.12), (.head, 0.08), (.handL, 0.03), (.handR, 0.03), (.lowerArmL, 0.04), (.lowerArmR, 0.04),
                               (.calfL, 0.06), (.calfR, 0.06), (.footL, 0.05), (.footR, 0.05), (.ballL, 0.03), (.ballR, 0.03)] {
            low = min(low, world(j, rig).position.y - thickness * size)
        }
        rise(by: -low)
    }

    private mutating func rise(by height: Double) {
        pelvis.y += height
        weapon?.position.y += height
    }

    public func blended(to b: HumanoidPose, _ t: Double) -> HumanoidPose {
        guard t > 0 else { return self }
        var p = self
        for i in turns.indices { p.turns[i] = turns[i].blended(to: b.turns[i], min(1, t)) }
        p.pelvis = pelvis + (b.pelvis - pelvis) * min(1, t)
        if let w = weapon, let v = b.weapon { p.weapon = (w.position + (v.position - w.position) * min(1, t), w.turn.blended(to: v.turn, min(1, t))) }
        return p
    }
}

/// Moves bodies without any recorded animation: everything follows from how far someone has walked, what they
/// are doing and when they were hit.
public struct HumanoidAnimator: Sendable {
    public enum Manner: Equatable, Sendable {
        case shambler, mourner, sprinter, bloater, screamer, riot, goliath, matriarch
        /// Holds a long weapon.
        case armed
        case hostage
    }

    public struct Input: Sendable {
        public var manner: Manner
        public var time: TimeInterval = 0
        /// Metres walked and metres per second.
        public var stride = 0.0
        public var pace = 0.0
        public var activity = Foe.Activity.walking
        /// 0...1 through the activity, and seconds since it began.
        public var progress = 0.0
        public var age: TimeInterval = 0
        public var isCrawling = false
        public var attack = Foe.Attack.swing
        /// Alternates sides.
        public var count = 0
        public var aimPitch = 0.0
        /// The weapon is up instead of held low.
        public var isAiming = false
        /// Seconds since the last hit, and where it went relative to the way the body looks.
        public var hitAge: TimeInterval = 9
        public var hitYaw = 0.0
        public var hitZone = Foe.Zone.body
        /// Makes everyone move a little differently.
        public var seed = 0
        /// Tied up on the knees.
        public var isBound = false

        public init(manner: Manner) { self.manner = manner }
    }

    public let rig: HumanoidRig

    public init(rig: HumanoidRig) { self.rig = rig }

    // MARK: Pose

    public func pose(_ i: Input) -> HumanoidPose {
        var p: HumanoidPose
        if i.isCrawling, i.activity != .dead {
            p = crawl(i)
        } else {
            p = HumanoidPose(rig: rig)
            legs(&p, i)
            torso(&p, i)
            if i.manner == .armed { hold(&p, i) } else { arms(&p, i) }
        }
        act(&p, i)
        react(&p, i)
        if i.activity == .dead { return fall(p, i) }
        if !i.isCrawling { p.ground(rig) }
        return p
    }

    /// Slow, never repeating movement between -1 and 1.
    private func drift(_ i: Input, _ speed: Double, _ offset: Double) -> Double {
        let t = i.time * speed + offset * 7.3 + Double(i.seed) * 2.39
        return (sin(t) + 0.6 * sin(t * 1.73 + 1.1) + 0.35 * sin(t * 2.91 + 0.4)) / 1.95
    }

    /// Length of two steps.
    private func cycle(_ i: Input) -> Double {
        let scale = rig.legLength / 0.8
        return switch i.manner {
        case .sprinter: (0.9 + 0.55 * min(2.2, i.pace)) * scale
        case .goliath: 1.35 * scale
        case .shambler, .bloater, .riot: 0.85 * scale
        case .mourner: 0.95 * scale
        default: (0.8 + 0.4 * min(1.6, i.pace)) * scale
        }
    }

    private func legs(_ p: inout HumanoidPose, _ i: Input) {
        let length = cycle(i), phase = i.stride / length * 2 * .pi
        let moving = Ease.smooth(i.pace, 0.02, 0.25)
        let swing = asin(min(0.85, length / 4 / rig.legLength)) * moving
        let isRunning = i.manner == .sprinter ? Ease.smooth(i.pace, 0.8, 1.6) : 0
        // How deep the knees stay bent.
        let crouch: Double = switch i.activity {
        case .hiding: 1
        case .windingUp where i.attack == .charge: 0.35
        case .charging: 0.25
        default: i.manner == .armed ? 0.16 : i.manner == .goliath ? 0.14 : i.manner == .hostage ? 0.10 : 0.07
        }
        for side in [HumanoidPose.Side.left, .right] {
            let (thigh, calf, foot) = side.leg
            let own = phase + (side == .left ? 0 : .pi)
            // The dead leg of the shambler is dragged along.
            let drag = i.manner == .shambler && side == .right ? 0.45 : i.manner == .bloater ? 0.7 : 1
            let forward = sin(own) * swing * drag
            let lift = max(0, cos(own)) * (0.55 + 0.75 * isRunning) * moving * drag
            var thighTurn = forward + lift * 0.35 + crouch * 0.95, calfTurn = -(lift + crouch * 1.75 + 0.05)
            if i.activity == .hiding {
                // Down on one knee.
                thighTurn = side == .left ? 1.45 : 0.05
                calfTurn = side == .left ? -1.5 : -1.65
            }
            if i.isBound {
                thighTurn = 0.12
                calfTurn = -1.72
            }
            let spread = (i.manner == .goliath ? 0.16 : i.manner == .bloater ? 0.13 : i.manner == .armed ? 0.08 : 0.03) * side.sign
            p.turn(thigh, .roll(-spread) * .pitch(thighTurn))
            p.turn(calf, .pitch(calfTurn))
            p.turn(foot, .pitch(i.isBound ? -1.1 : i.activity == .hiding && side == .right ? -0.6 : -(thighTurn + calfTurn) * 0.92) * .roll(spread))
        }
        p.turn(.pelvis, .roll(sin(phase) * 0.05 * moving) * .yaw(sin(phase) * -0.10 * moving))
    }

    private func torso(_ p: inout HumanoidPose, _ i: Input) {
        let phase = i.stride / cycle(i) * 2 * .pi, moving = Ease.smooth(i.pace, 0.02, 0.25)
        let breath = sin(i.time * 1.9 + Double(i.seed)) * 0.018
        var lean = 0.0, slump = 0.0, tilt = 0.0, twist = sin(phase) * 0.12 * moving
        var headPitch = 0.0, headRoll = 0.0, headYaw = 0.0, jaw = 0.0
        switch i.manner {
        case .shambler:
            lean = 0.16; slump = 0.14; tilt = 0.09 + sin(phase) * 0.10 * moving
            headPitch = 0.22 + drift(i, 0.8, 1) * 0.12; headRoll = 0.25 * (i.seed.isMultiple(of: 2) ? 1 : -1) + drift(i, 0.5, 2) * 0.2; jaw = 0.18 + drift(i, 1.4, 3) * 0.12
        case .mourner:
            lean = 0.24; slump = 0.18; tilt = drift(i, 0.6, 1) * 0.08
            headPitch = 0.05 + drift(i, 0.9, 1) * 0.18; headRoll = drift(i, 1.1, 2) * 0.35; jaw = 0.12
        case .sprinter:
            lean = 0.18 + 0.30 * Ease.smooth(i.pace, 0.5, 1.6); slump = 0.10; twist *= 2.2
            headPitch = 0.30; headYaw = twitch(i) * 0.4; jaw = 0.3 + drift(i, 4, 1) * 0.1
        case .bloater:
            lean = -0.06; slump = 0.02; tilt = sin(phase) * 0.12 * moving; headPitch = 0.05; jaw = 0.25 + drift(i, 1.1, 1) * 0.15
        case .screamer:
            lean = 0.05; slump = 0.22; headRoll = twitch(i) * 0.6 + drift(i, 0.7, 1) * 0.2; headPitch = 0.15; jaw = 0.12
        case .riot:
            lean = 0.12; slump = 0.10; tilt = sin(phase) * 0.06 * moving; headPitch = 0.12; headRoll = drift(i, 0.6, 1) * 0.12; jaw = 0.1
        case .goliath:
            lean = 0.22; slump = 0.16; tilt = -0.06 + sin(phase) * 0.09 * moving; headPitch = 0.28; jaw = 0.15 + drift(i, 1, 1) * 0.1
        case .matriarch:
            lean = 0.10; slump = 0.26; tilt = drift(i, 0.5, 1) * 0.12; headPitch = 0.10; headRoll = drift(i, 0.8, 2) * 0.4; jaw = 0.1
        case .armed:
            lean = 0.10; slump = 0.05; twist *= 0.4
            headYaw = i.isAiming ? 0 : drift(i, 0.4, 1) * 0.35
        case .hostage:
            lean = i.isBound ? 0.10 : 0.14; slump = 0.12; headPitch = i.isBound ? -0.25 : -0.05; headYaw = drift(i, 0.7, 1) * 0.4
        }
        p.turn(.pelvis, .pitch(-lean * 0.45))
        p.turn(.spine1, .pitch(-lean * 0.55 + breath * 0.3) * .roll(tilt * 0.4) * .yaw(twist * 0.4))
        p.turn(.spine2, .pitch(-slump * 0.6 + breath) * .roll(tilt * 0.4) * .yaw(twist * 0.6))
        p.turn(.spine3, .pitch(-slump * 0.6 + breath * 0.5) * .roll(tilt * 0.2))
        p.turn(.neck, .pitch(headPitch * 0.5) * .yaw(headYaw * 0.5) * .roll(headRoll * 0.4))
        p.turn(.head, .pitch(headPitch * 0.7) * .yaw(headYaw * 0.5) * .roll(headRoll * 0.6))
        // Opening the mouth turns the chin down and back.
        p.turn(.jaw, .pitch(max(0, jaw)))
    }

    /// Sudden jerks now and then.
    private func twitch(_ i: Input) -> Double {
        let t = i.time * 1.3 + Double(i.seed) * 0.37, k = t - t.rounded(.down)
        let side = sin(t.rounded(.down) * 12.9898 + Double(i.seed)) * 43758.5453
        guard k < 0.22 else { return 0 }
        return sin(k / 0.22 * .pi) * ((side - side.rounded(.down)) * 2 - 1)
    }

    private func bend(_ side: HumanoidPose.Side, _ angle: Double) -> Quat {
        let (_, lower, hand) = side.arm
        _ = lower
        // Across the forearm, so the hand comes forward.
        return Quat(angle, around: rig.offset(hand).normalized.cross(Vec3(0, 0, -1)))
    }

    private func set(_ p: inout HumanoidPose, _ side: HumanoidPose.Side, down: Double, forward: Double, out: Double = 0, elbow: Double, wrist: Double = 0) {
        let (upper, lower, hand) = side.arm
        p[upper] = .roll(-out * side.sign) * .pitch(forward) * .roll(down * side.sign)
        p[lower] = bend(side, elbow)
        p[hand] = bend(side, wrist)
    }

    /// How far the arms have to turn to hang straight down.
    private var hang: Double {
        let arm = rig.offset(.lowerArmL)
        return atan2(abs(arm.x), -arm.y)
    }

    private func arms(_ p: inout HumanoidPose, _ i: Input) {
        let phase = i.stride / cycle(i) * 2 * .pi, moving = Ease.smooth(i.pace, 0.02, 0.25)
        let h = hang
        for side in [HumanoidPose.Side.left, .right] {
            let own = phase + (side == .left ? .pi : 0), swing = sin(own) * moving, k = side == .left ? 1.0 : 2.0
            switch i.manner {
            case .shambler:
                // One arm reaches, the other hangs.
                let reaches = (side == .left) == i.seed.isMultiple(of: 2)
                if reaches { set(&p, side, down: h * 0.9, forward: 1.15 + drift(i, 0.9, k) * 0.2, elbow: 0.35 + drift(i, 0.7, k + 3) * 0.2, wrist: 0.4) } else {
                    set(&p, side, down: h * 0.95, forward: 0.15 + swing * 0.2 + drift(i, 0.6, k) * 0.1, elbow: 0.25, wrist: 0.3)
                }
            case .mourner:
                set(&p, side, down: h * 0.95, forward: 1.0 + swing * 0.25 + drift(i, 1.1, k) * 0.2, elbow: 0.75 + drift(i, 0.9, k) * 0.2, wrist: 0.6)
            case .sprinter:
                let run = Ease.smooth(i.pace, 0.6, 1.5)
                set(&p, side, down: h * (0.85 + 0.1 * run), forward: 0.35 + swing * (0.4 + 0.75 * run), out: 0.15, elbow: 0.9 + 0.3 * run, wrist: 0.3)
            case .bloater:
                set(&p, side, down: h * 0.45, forward: 0.15 + swing * 0.15, elbow: 0.45, wrist: 0.2)
            case .screamer:
                set(&p, side, down: h * 0.98, forward: 0.05 + swing * 0.12 + drift(i, 0.8, k) * 0.06, elbow: 0.15 + abs(twitch(i)) * 0.8, wrist: 0.2)
            case .riot:
                set(&p, side, down: h * 0.8, forward: (side == .left ? 0.9 : 0.35) + swing * 0.15, elbow: side == .left ? 1.0 : 0.6, wrist: 0.2)
            case .goliath:
                set(&p, side, down: h * (side == .right ? 0.72 : 0.80), forward: 0.25 + swing * 0.32, elbow: 0.35, wrist: 0.25)
            case .matriarch:
                set(&p, side, down: h * 0.80, forward: 0.55 + swing * 0.15 + drift(i, 0.9, k) * 0.12, elbow: 1.25 + drift(i, 0.7, k) * 0.15, wrist: -0.35)
            case .hostage:
                if i.isBound { set(&p, side, down: h * 1.05, forward: -0.55, out: -0.15, elbow: 0.75) } else { set(&p, side, down: h * 0.9, forward: 0.4 + swing * 0.3, elbow: 1.1, wrist: 0.2) }
            case .armed: break
            }
        }
    }

    // MARK: Weapon

    /// Both hands on a rifle: up at the shoulder or held low across the body.
    private func hold(_ p: inout HumanoidPose, _ i: Input) {
        let chest = p.world(.spine3, rig), shoulder = p.world(.upperArmR, rig).position
        let phase = i.stride / cycle(i) * 2 * .pi, moving = Ease.smooth(i.pace, 0.02, 0.25)
        let up = i.isAiming ? 1.0 : 0.0
        let recoil = i.activity == .shooting ? max(0, sin(i.age / 0.16 * 2 * .pi)) * 0.02 : 0
        let sway = Vec3(sin(phase) * 0.012 * moving, abs(sin(phase)) * 0.014 * moving + sin(i.time * 1.9 + Double(i.seed)) * 0.003, 0)
        // The stock is a quarter of a metre behind the point the model is built around.
        let raised = Vec3(shoulder.x * 0.62, shoulder.y + 0.085, shoulder.z - 0.30 + recoil)
        let low = chest.position + Vec3(0.055, -0.045, -0.27)
        let position = low + (raised - low) * up + sway
        let turn = (Quat.yaw(0.62) * .pitch(-0.52) * .roll(0.25)).blended(to: .pitch(i.aimPitch), up)
        p.weapon = (position, turn)
        let ahead = turn.act(Vec3(0, 0, -1))
        p.reach(.right, to: position + turn.act(Vec3(0.012, -0.125, 0.115)), elbow: Vec3(0.75, -1, 0.35), along: (ahead + turn.act(Vec3(-0.15, 0.25, 0))).normalized, rig)
        p.reach(.left, to: position + turn.act(Vec3(-0.030, -0.105, -0.125)), elbow: Vec3(-0.55, -1, 0.1), along: (ahead + turn.act(Vec3(0.45, 0.35, 0))).normalized, rig)
        if i.isAiming {
            // Cheek to the stock.
            p.turn(.neck, .roll(-0.10) * .pitch(0.02 + i.aimPitch * 0.5))
            p.turn(.head, .roll(-0.14) * .yaw(-0.05) * .pitch(0.05 + i.aimPitch * 0.4))
        }
    }

    // MARK: Actions

    private func act(_ p: inout HumanoidPose, _ i: Input) {
        let h = hang, t = i.progress
        switch i.activity {
        case .windingUp, .striking:
            guard i.manner != .armed else { return }
            // Pulls back during the warning and comes down hard.
            let up = i.activity == .windingUp ? Ease.overshoot(min(1, t * 1.25)) : 1 - Ease.out(min(1, t * 2.4)), after = i.activity == .striking ? Ease.smooth(t, 0.45, 1) : 0
            let strength = 1 - after
            let isLeft = i.count.isMultiple(of: 2)
            switch i.attack {
            case .charge:
                p.turn(.spine1, .pitch(-0.45 * up))
                p.turn(.neck, .pitch(0.5 * up))
                for side in [HumanoidPose.Side.left, .right] { set(&p, side, down: h * 0.6, forward: -0.5 * up, elbow: 0.7) }
            case .throwing:
                p.turn(.spine2, .pitch((0.35 * up - 0.45 * (1 - up)) * strength))
                p.turn(.neck, .pitch((0.35 * up - 0.3 * (1 - up)) * strength))
                p.turn(.jaw, .pitch(0.7 * strength))
                if i.manner == .goliath || i.manner == .matriarch { set(&p, .right, down: h * 0.7, forward: 2.7 * up + 0.7 * (1 - up), elbow: 0.9 * up + 0.2) }
            case .swing:
                p.turn(.jaw, .pitch(0.45 * strength))
                p.turn(.spine1, .pitch((0.10 * up - 0.35 * (1 - up)) * strength))
                p.turn(.spine2, .yaw((isLeft ? -1 : 1) * (0.45 * up - 0.4 * (1 - up)) * strength))
                if i.manner == .goliath {
                    // Both fists over the head.
                    for side in [HumanoidPose.Side.left, .right] { set(&p, side, down: h * 0.9, forward: 2.75 * up + 0.55 * (1 - up), elbow: 0.7 * up + 0.1) }
                } else {
                    let main: HumanoidPose.Side = isLeft ? .left : .right, other: HumanoidPose.Side = isLeft ? .right : .left
                    set(&p, main, down: h * 0.75, forward: (2.3 * up + 0.55 * (1 - up)) * strength + 0.8 * after, elbow: 0.85 * up + 0.15, wrist: 0.3)
                    set(&p, other, down: h * 0.85, forward: 1.1, elbow: 0.7, wrist: 0.4)
                }
            }
        case .screaming:
            let k = Ease.smooth(t, 0, 0.35)
            let shake = sin(i.time * 38) * 0.02 * k
            p.turn(.spine1, .pitch(0.25 * k))
            p.turn(.spine2, .pitch(0.32 * k + shake))
            p.turn(.neck, .pitch(0.45 * k))
            p.turn(.jaw, .pitch(0.95 * k))
            for side in [HumanoidPose.Side.left, .right] { set(&p, side, down: h * (1 - 0.35 * k), forward: -0.6 * k, elbow: 0.5 * k, wrist: -0.5 * k) }
        case .charging:
            p.turn(.spine1, .pitch(-0.42))
            p.turn(.neck, .pitch(0.55))
            p.turn(.jaw, .pitch(0.6))
        case .stunned:
            let k = Ease.smooth(i.age, 0, 0.25)
            p.turn(.spine1, .pitch(-0.30 * k) * .roll(drift(i, 1.6, 1) * 0.16 * k))
            p.turn(.neck, .pitch(-0.35 * k) * .roll(drift(i, 1.9, 2) * 0.3 * k))
            if i.manner != .armed { for side in [HumanoidPose.Side.left, .right] { set(&p, side, down: h, forward: 0.25 * k + drift(i, 1.5, 5) * 0.2, elbow: 0.2) } }
        case .arriving:
            // Hauls itself in, arms first.
            guard i.manner != .armed else { return }
            let k = 1 - Ease.smooth(t, 0.55, 1)
            p.turn(.spine1, .pitch(-0.55 * k))
            p.turn(.neck, .pitch(0.55 * k))
            for side in [HumanoidPose.Side.left, .right] {
                let own = side == .left ? 0.0 : 0.5
                p[side.arm.0] = p[side.arm.0].blended(to: .pitch(1.9 + sin((t + own) * 9) * 0.35) * .roll(h * 0.9 * side.sign), k)
            }
        case .idle, .walking, .hiding, .shooting, .vanished, .dead: break
        }
    }

    /// Twists away from where a shot came from.
    private func react(_ p: inout HumanoidPose, _ i: Input) {
        guard i.hitAge >= 0, i.hitAge < 0.7, i.activity != .dead else { return }
        let size = i.manner == .goliath ? 0.35 : 1.0
        let k = exp(-i.hitAge * 7) * sin(min(1, i.hitAge / 0.05) * .pi / 2) * size
        // 0 = the shot flew the way the body looks, so it came from behind.
        let along = cos(i.hitYaw), across = sin(i.hitYaw)
        switch i.hitZone {
        case .head:
            p.turn(.neck, .pitch(-along * 0.7 * k) * .roll(across * 0.5 * k))
            p.turn(.head, .pitch(-along * 0.4 * k))
            p.turn(.spine2, .pitch(-along * 0.2 * k))
        case .legs:
            p.turn(.thighR, .pitch(-0.5 * k))
            p.turn(.calfR, .pitch(-0.8 * k))
            p.turn(.spine1, .pitch(-0.3 * k))
        case .body, .weakPoint:
            p.turn(.spine2, .pitch(-along * 0.35 * k) * .yaw((i.seed.isMultiple(of: 2) ? 0.45 : -0.45) * k))
            p.turn(.spine3, .roll(across * 0.35 * k))
            p.turn(.neck, .pitch(along * 0.35 * k))
        }
    }

    // MARK: On the ground

    private func crawl(_ i: Input) -> HumanoidPose {
        var p = HumanoidPose(rig: rig)
        let phase = i.stride / 0.55 * 2 * .pi
        p[.pelvis] = .yaw(sin(phase) * 0.12) * .pitch(-1.38) * .yaw(sin(phase) * 0.16)
        p.pelvis = Vec3(sin(phase) * 0.03, 0.15, 0.34)
        p.turn(.spine1, .pitch(0.22))
        p.turn(.spine2, .pitch(0.28) * .yaw(sin(phase) * 0.18))
        p.turn(.neck, .pitch(0.45))
        p.turn(.head, .pitch(0.40 + drift(i, 0.9, 1) * 0.1) * .roll(drift(i, 0.7, 2) * 0.3))
        p.turn(.jaw, .pitch(0.25 + drift(i, 1.6, 1) * 0.15))
        for side in [HumanoidPose.Side.left, .right] {
            let pull = sin(phase + (side == .left ? 0 : .pi)), lifted = max(0, cos(phase + (side == .left ? 0 : .pi)))
            let (thigh, calf, foot) = side.leg
            p.turn(thigh, .roll(-(0.10 + max(0, -pull) * 0.35) * side.sign) * .pitch(-0.16))
            p.turn(calf, .pitch(-0.05 - max(0, -pull) * 0.25))
            p.turn(foot, .pitch(-0.9))
            // One hand reaches ahead while the other drags.
            let shoulder = p.world(side.arm.0, rig).position
            p.reach(side, to: Vec3(shoulder.x * 1.45, 0.05 + lifted * 0.10, shoulder.z - 0.24 - pull * 0.20), elbow: Vec3(-side.sign * 0.9, 0.5, 0.4),
                    along: Vec3(side.sign * 0.15, -0.12, -1).normalized, rig)
        }
        p.lay(rig)
        return p
    }

    /// Falls over, a different way for everyone.
    private func fall(_ upright: HumanoidPose, _ i: Input) -> HumanoidPose {
        var end = HumanoidPose(rig: rig)
        // Away from the last shot; now and then straight down.
        let isForward = cos(i.hitYaw) > 0
        let kind = i.seed % 3
        let turn = isForward ? -1.0 : 1.0
        if i.isCrawling {
            end = crawl(i)
            end[.neck] = .pitch(-0.1)
            end[.head] = .roll(0.5)
            end.pelvis.y = 0.11
        } else {
            end[.pelvis] = .yaw(kind == 1 ? 0.5 : -0.25) * .pitch(turn * 1.50) * .yaw(kind == 2 ? 0.25 : 0.1)
            end.pelvis = Vec3(kind == 1 ? 0.12 : -0.08, 0.13 * rig.hipHeight / 0.95, isForward ? -0.30 : 0.35)
            end[.spine2] = .yaw(0.2 - 0.2 * Double(kind))
            end[.neck] = .pitch(isForward ? 0.35 : -0.1) * .yaw(kind == 0 ? 0.7 : -0.6)
            end[.jaw] = .pitch(0.3)
            // Lying on the back a knee can only be drawn up, on the front only the shin.
            end[.thighL] = .roll(-0.18) * .pitch(isForward ? 0 : kind == 0 ? 0.85 : 0.10)
            end[.calfL] = .pitch(isForward ? (kind == 0 ? -0.6 : -0.05) : kind == 0 ? -1.35 : -0.04)
            end[.thighR] = .roll(0.22) * .pitch(isForward ? 0 : kind == 2 ? 0.7 : 0.10)
            end[.calfR] = .pitch(isForward ? (kind == 2 ? -0.7 : -0.05) : kind == 2 ? -1.15 : -0.04)
            for side in [HumanoidPose.Side.left, .right] {
                let chest = end.world(.spine3, rig), shoulder = end.world(side.arm.0, rig).position
                // From the hip to above the head, along the floor.
                let up = [0.30, -0.38, 0.05, 0.42][(kind + (side == .left ? 0 : 2)) % 4], reach = rig.hipHeight / 0.95
                let outward = chest.turn.act(Vec3(-side.sign, 0, 0)), spine = chest.turn.act(Vec3(0, 1, 0))
                var hand = shoulder + (outward * 0.30 + spine * up) * reach
                hand.y = end.pelvis.y - 0.10 * reach
                end.reach(side, to: hand, elbow: outward + Vec3(0, 0.25, 0), along: nil, rig)
            }
            end[.footL] = .pitch(-0.7)
            end[.footR] = .pitch(-0.6)
            end.lay(rig)
        }
        let duration = i.manner == .goliath ? 1.7 : 0.85
        let t = min(1, i.age / duration)
        // The knees give way first.
        var buckled = upright
        buckled[.thighL] = .pitch(0.75)
        buckled[.calfL] = .pitch(-1.45)
        buckled[.thighR] = .pitch(0.35)
        buckled[.calfR] = .pitch(-1.35)
        buckled.turn(.spine1, .pitch(-0.35 * -turn))
        buckled.ground(rig)
        var p = upright
        p.ground(rig)
        p = p.blended(to: buckled, Ease.smooth(t, 0, 0.4))
        p = p.blended(to: end, Ease.into(Ease.smooth(t, 0.12, 1)) * 0.75 + Ease.smooth(t, 0.12, 1) * 0.25)
        p.lay(rig)
        // A small rebound when the body hits the floor.
        if t >= 1 { p.pelvis.y += 0.03 * exp(-(i.age - duration) * 9) * abs(sin((i.age - duration) * 14)) }
        p.weapon = nil
        return p
    }

    /// Someone waiting for help, on the back and propped up a little.
    public func downed(_ time: TimeInterval) -> HumanoidPose {
        var p = HumanoidPose(rig: rig)
        let h = hang, breath = sin(time * 3) * 0.03
        p[.pelvis] = .pitch(1.05)
        p.pelvis = Vec3(0, 0.15, 0.1)
        p[.spine2] = .pitch(-0.35 + breath)
        p[.neck] = .pitch(-0.45)
        set(&p, .right, down: h * 0.8, forward: -0.75, elbow: 0.1)
        set(&p, .left, down: h, forward: 0.55, elbow: 1.5)
        p[.thighL] = .pitch(0.55)
        p[.calfL] = .pitch(-1.2)
        p[.thighR] = .pitch(-0.35)
        p[.calfR] = .pitch(-0.1)
        p.lay(rig)
        return p
    }
}

extension HumanoidAnimator.Input {
    /// Everything the rules know about a foe.
    public init(_ f: Foe, time: TimeInterval) {
        self.init(manner: Self.manner(of: f.kind))
        self.time = time
        stride = f.stride
        pace = f.pace
        activity = f.activity
        progress = f.progress(at: time)
        age = max(0, time - f.since)
        isCrawling = f.isCrawling
        attack = f.attack
        count = f.attacks
        aimPitch = min(0.7, max(-0.7, f.aimPitch))
        isAiming = f.awareness == .fighting && f.activity != .hiding || f.activity == .windingUp || f.activity == .shooting
        hitAge = time - f.hitAt
        hitYaw = f.hitYaw - f.yaw
        hitZone = f.hitZone
        seed = f.id
    }

    static func manner(of kind: FoeKind) -> HumanoidAnimator.Manner {
        switch kind {
        case .shambler, .crawler: .shambler
        case .mourner: .mourner
        case .sprinter: .sprinter
        case .bloater: .bloater
        case .screamer: .screamer
        case .riot: .riot
        case .goliath: .goliath
        case .matriarch: .matriarch
        case .vanta, .marksman, .vanguard: .armed
        }
    }
}
