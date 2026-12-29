import Foundation

/// Damped spring pulled toward `target`, integrated in fixed substeps so the motion is the
/// same at 30 and 120 FPS.
public struct DampedSpring: Equatable, Sendable {
    public var value: Double
    public var velocity: Double = 0
    public var target: Double
    public var stiffness: Double
    public var damping: Double

    public init(value: Double = 0, target: Double = 0, stiffness: Double, damping: Double) {
        self.value = value
        self.target = target
        self.stiffness = stiffness
        self.damping = damping
    }

    public mutating func step(_ dt: Double) {
        // Long hitches are clamped; nobody needs to see a second of missed recoil.
        var remaining = min(max(0, dt), 0.1)
        while remaining > 1e-9 {
            let h = min(remaining, 1.0 / 240)
            velocity += ((target - value) * stiffness - velocity * damping) * h
            value += velocity * h
            remaining -= h
        }
    }

    public mutating func snap(to newValue: Double) {
        value = newValue
        target = newValue
        velocity = 0
    }
}

/// Where the first-person weapon and its moving parts should be this frame.
/// Metres and radians, camera space: +x right, +y up, -z forward.
public struct ViewModelPose: Equatable, Sendable {
    public var position = Vec3.zero
    public var pitch = 0.0
    public var yaw = 0.0
    public var roll = 0.0
    /// Offsets of the animated parts, relative to their rest position on the model.
    public var magazineDrop = 0.0
    public var isMagazineVisible = true
    public var boltTravel = 0.0
    public var muzzleGlow = 0.0
    /// 0 = hip, 1 = fully aimed.
    public var aim = 0.0
}

/// Procedural, frame-rate-independent first-person animation. Purely cosmetic.
public struct WeaponAnimator: Sendable {
    public struct Input: Sendable {
        public var state: WeaponState
        public var isAiming: Bool
        /// Camera angular velocity, radians per second.
        public var cameraYawRate: Double
        public var cameraPitchRate: Double
        public var reducedMotion: Bool
        public var swayScale: Double

        public init(state: WeaponState, isAiming: Bool = false, cameraYawRate: Double = 0,
                    cameraPitchRate: Double = 0, reducedMotion: Bool = false, swayScale: Double = 1) {
            self.state = state
            self.isAiming = isAiming
            self.cameraYawRate = cameraYawRate
            self.cameraPitchRate = cameraPitchRate
            self.reducedMotion = reducedMotion
            self.swayScale = swayScale
        }
    }

    // Framed for ARKit's roughly 67 degree horizontal field of view.
    static let hipPosition = Vec3(0.115, -0.072, -0.42)
    static let hipPitch = 0.03
    static let hipYaw = 0.11
    static let loweredDrop = 0.32

    /// The model's origin lies on its sight line, so this puts the sights exactly in the middle of the screen.
    private var aimPosition: Vec3 { Vec3(0, 0, -definition.eyeDistance) }

    private var definition: WeaponDefinition
    private var kickBack: DampedSpring
    private var kickUp: DampedSpring
    private var pitch: DampedSpring
    private var yaw: DampedSpring
    private var swayX = DampedSpring(stiffness: 90, damping: 15)
    private var swayY = DampedSpring(stiffness: 90, damping: 15)
    /// Comes up a touch too far and settles.
    private var lowered = DampedSpring(value: 1, target: 1, stiffness: 150, damping: 17)
    /// Short knocks: parts locking into place, hits, blasts nearby.
    private var jolt = DampedSpring(stiffness: 420, damping: 20)
    private var joltTurn = DampedSpring(stiffness: 260, damping: 15)
    private var kickRoll = DampedSpring(stiffness: 240, damping: 16)
    private var reloadProgress = 0.0
    /// Tilted for loading round by round, and pushed by every round.
    private var loading = DampedSpring(stiffness: 120, damping: 20)
    private var sinceShot = Double.infinity
    private var lastRound: TimeInterval = 0
    private var bolt = 0.0
    private var glow = 0.0
    private var aim = 0.0
    private var clock = 0.0
    private var jitterSign = 1.0

    public init(definition: WeaponDefinition) {
        self.definition = definition
        let r = definition.recoil
        kickBack = DampedSpring(stiffness: r.stiffness, damping: r.damping)
        kickUp = DampedSpring(stiffness: r.stiffness, damping: r.damping)
        pitch = DampedSpring(stiffness: r.stiffness * 0.8, damping: r.damping * 0.9)
        yaw = DampedSpring(stiffness: r.stiffness * 0.8, damping: r.damping * 0.9)
    }

    /// Adds one shot's impulse. Peak displacement approximates the configured recoil.
    public mutating func fire(reducedMotion: Bool) {
        let scale = reducedMotion ? 0.35 : 1.0
        let r = definition.recoil
        // For a damped spring, peak displacement is roughly v / (e^0.5 * sqrt(k)).
        let gain = 1.9 * r.stiffness.squareRoot() * scale
        kickBack.velocity += r.kickBack * gain
        kickUp.velocity += r.kickUp * gain
        pitch.velocity += r.pitch * .pi / 180 * gain
        yaw.velocity += r.yawJitter * .pi / 180 * gain * jitterSign
        kickRoll.velocity += r.yawJitter * .pi / 180 * 26 * jitterSign * scale
        jitterSign = -jitterSign
        // Worked by hand a moment later instead.
        if definition.isManuallyCycled != true { bolt = 1 }
        glow = 1
        sinceShot = 0
    }

    /// Shakes the weapon once. `strength` 1 is a solid hit; the sign picks the side.
    public mutating func knock(_ strength: Double, reducedMotion: Bool) {
        let scale = reducedMotion ? 0.25 : 1
        jolt.velocity -= min(1.5, abs(strength)) * 0.55 * scale
        joltTurn.velocity += min(1.5, max(-1.5, strength)) * 2.4 * scale
    }

    public mutating func update(_ input: Input, now: TimeInterval, dt: Double) -> ViewModelPose {
        let dt = min(max(0, dt), 0.1)
        clock += dt
        bolt = max(0, bolt - dt / min(0.12, definition.fireInterval))
        glow = max(0, glow - dt / 0.05)
        sinceShot += dt

        switch input.state {
        case .switching, .disabled, .eliminated: lowered.target = 1
        default: lowered.target = 0
        }
        let canAim: Bool
        switch input.state {
        case .idle, .firing, .empty: canAim = input.isAiming
        default: canAim = false
        }
        let aimStep = dt / max(0.05, definition.aimDuration)
        aim = canAim ? min(1, aim + aimStep) : max(0, aim - aimStep)
        let aimed = aim * aim * (3 - 2 * aim)

        let motion = input.reducedMotion ? 0.25 : input.swayScale
        swayX.target = clamp(-input.cameraYawRate * 0.012, 0.03) * motion
        swayY.target = clamp(-input.cameraPitchRate * 0.010, 0.025) * motion
        for path in [\WeaponAnimator.kickBack, \.kickUp, \.pitch, \.yaw, \.swayX, \.swayY, \.lowered, \.loading, \.jolt, \.joltTurn, \.kickRoll] {
            self[keyPath: path].step(dt)
        }

        // So close to the eye every movement looks large, and the sights have to stay on the target.
        let loose = 1 - aimed * 0.72
        let steadiness = (1 - aimed * 0.9) * (input.reducedMotion ? 0.2 : 1)
        let breathY = sin(clock * 1.7) * 0.0022 * steadiness
        let breathX = sin(clock * 0.85) * 0.0016 * steadiness

        var pose = ViewModelPose()
        let hip = Self.hipPosition
        pose.position = hip + (aimPosition - hip) * aimed
        pose.position = pose.position + Vec3(swayX.value * loose * loose + breathX,
                                             swayY.value * loose * loose + breathY + kickUp.value * loose + jolt.value * loose - lowered.value * Self.loweredDrop,
                                             kickBack.value * loose)
        pose.pitch = Self.hipPitch * (1 - aimed) + pitch.value * loose - lowered.value * 0.7 + swayY.value * 1.5 * loose
        pose.yaw = Self.hipYaw * (1 - aimed) + yaw.value * loose + swayX.value * 1.5 * loose
        // Turned on its side on the way up, and tipped a little while moving to the eye.
        pose.roll = -swayX.value * 2.5 * loose + kickRoll.value * loose + joltTurn.value * loose + lowered.value * 0.35 + sin(aimed * .pi) * 0.07 * (input.reducedMotion ? 0 : 1)
        pose.boltTravel = sin(bolt * .pi)
        pose.muzzleGlow = glow
        pose.aim = aimed
        if definition.isManuallyCycled == true {
            let t = smooth(sinceShot / definition.fireInterval, 0.28, 0.82)
            let motion = sin(t * .pi)
            pose.boltTravel = max(pose.boltTravel, motion)
            pose.roll += motion * 0.16
            pose.position = pose.position + Vec3(-0.004, -0.006, 0.012) * motion
        }
        if case .overheated = input.state {
            pose.roll += 0.12
            pose.boltTravel = 1
        }
        if definition.loadsSingly == true {
            applyLoading(to: &pose, state: input.state)
        } else {
            applyReload(to: &pose, state: input.state, now: now, reducedMotion: input.reducedMotion)
        }
        return pose
    }

    /// The weapon stays tilted while rounds go in one by one.
    private mutating func applyLoading(to pose: inout ViewModelPose, state: WeaponState) {
        if case .reloading(let started, _) = state {
            loading.target = 1
            if started != lastRound {
                lastRound = started
                loading.velocity += 3.5
            }
        } else {
            loading.target = 0
        }
        let tilt = loading.value
        pose.roll += tilt * 0.5
        pose.pitch += tilt * 0.16
        pose.position = pose.position + Vec3(-0.02, 0.02, 0.015) * tilt
    }

    /// 0-25% magazine out, 25-55% hidden, 55-80% new magazine in, 80-100% bolt and settle.
    private mutating func applyReload(to pose: inout ViewModelPose, state: WeaponState, now: TimeInterval, reducedMotion: Bool) {
        guard case .reloading(let started, let until) = state, until > started else {
            reloadProgress = 0
            return
        }
        let t = min(1, max(0, (now - started) / (until - started)))
        // The hand is felt when the magazine comes free, locks in, and when the bolt runs home.
        for (moment, strength) in [(0.10, 0.35), (0.76, -0.9), (0.93, 0.55)] where reloadProgress < moment && t >= moment {
            knock(strength, reducedMotion: reducedMotion)
        }
        reloadProgress = t
        let tilt = smooth(t, 0, 0.18) * (1 - smooth(t, 0.8, 1))
        pose.roll += tilt * 0.42
        pose.pitch += tilt * 0.22
        pose.position = pose.position + Vec3(-0.02, 0.025, 0.02) * tilt
        if t < 0.25 {
            // Falls out instead of being carried.
            pose.magazineDrop = Ease.into(smooth(t, 0.08, 0.25))
        } else if t < 0.55 {
            pose.magazineDrop = 1
            pose.isMagazineVisible = false
        } else {
            pose.magazineDrop = 1 - Ease.out((t - 0.55) / 0.21)
        }
        if t > 0.82 { pose.boltTravel = max(pose.boltTravel, sin(smooth(t, 0.82, 0.98) * .pi)) }
    }

    private func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double { Ease.smooth(x, a, b) }

    private func clamp(_ v: Double, _ limit: Double) -> Double { min(limit, max(-limit, v)) }
}
