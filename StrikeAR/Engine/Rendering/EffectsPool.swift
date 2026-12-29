import RealityKit
import StrikeCore
import UIKit

/// Reusable tracers, sparks, light, fire, smoke, beams, debris and shell casings. Nothing is allocated while playing.
@MainActor
final class EffectsPool {
    /// Solid piece that falls and bounces.
    private struct Particle {
        let entity: ModelEntity
        var velocity = SIMD3<Float>.zero
        var axis: SIMD3<Float> = [0, 1, 0]
        var angle: Float = 0
        var spin: Float = 0
        var age: Float = 1
        var lifetime: Float = 0
    }

    private struct Tracer {
        let entity: ModelEntity
        var from = SIMD3<Float>.zero
        var way = SIMD3<Float>.zero
        var distance: Float = 0
        var width: Float = 0
        var age: Float = 1
        var strikes = false
    }

    /// Flat picture that always faces the camera.
    private struct Sprite {
        enum Motion: Equatable {
            /// Grows fast at first and fades.
            case burst
            /// Opens, stays and snaps shut.
            case portal
            /// Coin: flies apart, then to the player.
            case collected(from: SIMD3<Float>, spread: SIMD3<Float>)
        }

        let entity: ModelEntity
        var motion = Motion.burst
        var velocity = SIMD3<Float>.zero
        /// Share of the speed lost per second.
        var drag: Float = 0
        /// Negative while it still waits for its turn.
        var age: Float = 1
        var lifetime: Float = 0
        var size: (from: Float, to: Float) = (0, 0)
        var opacity: Float = 1
        /// Share of the lifetime until it is fully visible.
        var fadeIn: Float = 0
        var roll: Float = 0
        var rollRate: Float = 0
        var isActive = false
    }

    private struct Beam {
        let entity: ModelEntity
        var from = SIMD3<Float>.zero
        var to = SIMD3<Float>.zero
        var age: Float = 1
        var lifetime: Float = 0
        var width: Float = 0
        var isActive = false
    }

    struct Line {
        var from: SIMD3<Float>
        var to: SIMD3<Float>
        var tint: SpriteAtlas.Tint
        var width: Float = 0.012
    }

    private static let hot = UIColor(red: 1, green: 0.82, blue: 0.48, alpha: 1)
    private static let ember = UIColor(red: 1, green: 0.5, blue: 0.16, alpha: 1)
    private static let gravity: Float = 9.8
    /// Metres per second. Much slower than a real bullet, so the eye can follow it.
    private static let tracerSpeed: Float = 105
    private static let tracerLength: Float = 1.3

    let root = AnchorEntity(world: SIMD3<Float>.zero)
    /// Attach both to the weapon's camera anchor.
    let muzzleLight = PointLight()
    let muzzleFlash = Entity()
    /// Size of the muzzle flash in metres, by weapon. Zero with a suppressor.
    var flashSize: Float = 0.1
    /// Where things land and bounce. Nil lets them fall.
    var floor: Float?
    private let blastLight = PointLight()
    private var blast: Float = 0
    private var sparks: [Particle] = []
    private var casings: [Particle] = []
    private var debris: [Particle] = []
    private var tracers: [Tracer] = []
    private var sprites: [Sprite] = []
    private var beams: [Beam] = []
    private var lines: [ModelEntity] = []
    private var nextSprite = 0
    private var nextBeam = 0
    private var nextDebris = 0
    private var nextSpark = 0
    private var nextCasing = 0
    private var nextTracer = 0
    private var camera = Transform()
    private var clock: Float = 0
    private var sinceLineMote: Float = 0
    var budget = 22
    var reducedFlash = false

    init() {
        SpriteAtlas.prepare()
        let plane = MeshResource.generatePlane(width: 1, height: 1)
        func picture(_ shape: SpriteShape, _ tint: SpriteAtlas.Tint) -> ModelEntity { ModelEntity(mesh: plane, materials: [SpriteAtlas.material(shape, tint)]) }
        let ember = MeshResource.generateBox(size: 1)
        sparks = (0..<96).map { Particle(entity: ModelEntity(mesh: ember, materials: [UnlitMaterial(color: $0 % 3 == 0 ? Self.ember : Self.hot)])) }
        let brass = SimpleMaterial(color: UIColor(red: 0.80, green: 0.58, blue: 0.25, alpha: 1), roughness: 0.25, isMetallic: true)
        casings = (0..<20).map { _ in Particle(entity: ModelEntity(mesh: .generateCylinder(height: 0.02, radius: 0.0035), materials: [brass])) }
        let scrap = SimpleMaterial(color: UIColor(white: 0.16, alpha: 1), roughness: 0.4, isMetallic: true)
        let paint = SimpleMaterial(color: UIColor(red: 0.48, green: 0.14, blue: 0.06, alpha: 1), roughness: 0.5, isMetallic: false)
        debris = (0..<32).map { i in
            let size = SIMD3<Float>(0.02 + Float(i % 4) * 0.012, 0.012 + Float(i % 3) * 0.008, 0.03 + Float(i % 5) * 0.008)
            return Particle(entity: ModelEntity(mesh: .generateBox(size: size, cornerRadius: 0.003), materials: [i % 3 == 0 ? paint : scrap]))
        }
        tracers = (0..<24).map { _ in Tracer(entity: picture(.streak, .hot)) }
        sprites = (0..<140).map { _ in Sprite(entity: picture(.glow, .hot)) }
        beams = (0..<32).map { _ in Beam(entity: picture(.streak, .blue)) }
        lines = (0..<8).map { _ in picture(.streak, .blue) }
        let solid = (sparks + casings + debris).map(\.entity)
        for entity in solid + tracers.map(\.entity) + sprites.map(\.entity) + beams.map(\.entity) + lines {
            entity.isEnabled = false
            root.addChild(entity)
        }
        // Held in front of the camera, so it always faces the player.
        let glow = picture(.glow, .ember)
        glow.scale = SIMD3(repeating: 2.4)
        glow.position.z = -0.01
        muzzleFlash.addChild(glow)
        muzzleFlash.addChild(picture(.flash, .hot))
        muzzleFlash.isEnabled = false
        muzzleLight.light.color = Self.hot
        muzzleLight.light.attenuationRadius = 1.2
        muzzleLight.isEnabled = false
        blastLight.light.attenuationRadius = 6
        blastLight.isEnabled = false
        root.addChild(blastLight)
    }

    // MARK: Shots

    /// Cosmetic only: the hit has already been decided when the tracer is drawn.
    /// `width` scales the streak; heavy weapons leave a thicker one.
    func launch(from: SIMD3<Float>, to: SIMD3<Float>, strikes: Bool, width: Float = 1) {
        let distance = simd_length(to - from)
        guard distance > 0.01 else { return }
        tracers[nextTracer].from = from
        tracers[nextTracer].way = (to - from) / distance
        tracers[nextTracer].distance = distance
        tracers[nextTracer].width = 0.030 * width
        tracers[nextTracer].age = 0
        tracers[nextTracer].strikes = strikes
        nextTracer = (nextTracer + 1) % tracers.count
    }

    /// Sparks where a shot lands. Deliberately no blood.
    func impact(at point: SIMD3<Float>, strength: Float = 1) {
        // Back towards the shooter, where there is room.
        let back = Self.direction(camera.translation - point)
        sprite(.star, .hot, at: point + back * 0.02, size: (0.10 * strength, 0.26 * strength), life: 0.09)
        sprite(.glow, .ember, at: point + back * 0.02, size: (0.16 * strength, 0.34 * strength), life: 0.2, opacity: 0.75)
        for _ in 0..<max(4, budget) {
            let spread = SIMD3<Float>.random(in: -1...1)
            let way = Self.direction(spread + back * 0.7 + [0, 0.35, 0])
            sparks[nextSpark].velocity = way * (Float.random(in: 1.2...5) * strength)
            sparks[nextSpark].age = 0
            sparks[nextSpark].lifetime = .random(in: 0.14...0.5)
            sparks[nextSpark].entity.position = point
            sparks[nextSpark].entity.isEnabled = true
            nextSpark = (nextSpark + 1) % sparks.count
        }
    }

    /// `right` and `up` are the weapon's directions in the world.
    func ejectCasing(at point: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>) {
        casings[nextCasing].velocity = right * Float.random(in: 0.9...1.4) + up * Float.random(in: 0.9...1.5)
        casings[nextCasing].axis = Self.direction(.random(in: -1...1))
        casings[nextCasing].spin = .random(in: 14...30)
        casings[nextCasing].age = 0
        casings[nextCasing].lifetime = 1.7
        casings[nextCasing].entity.position = point
        casings[nextCasing].entity.isEnabled = true
        nextCasing = (nextCasing + 1) % casings.count
    }

    // MARK: Light, fire and smoke

    private func sprite(_ shape: SpriteShape, _ tint: SpriteAtlas.Tint, at point: SIMD3<Float>, size: (Float, Float), life: Float, opacity: Float = 1,
                        velocity: SIMD3<Float> = .zero, drag: Float = 0, rollRate: Float = 0, delay: Float = 0, fadeIn: Float = 0, motion: Sprite.Motion = .burst) {
        // Reduced flashes keeps the information and drops the brightness.
        let isBright = [.glow, .star, .flash, .flame].contains(shape)
        sprites[nextSprite].motion = motion
        sprites[nextSprite].velocity = velocity
        sprites[nextSprite].drag = drag
        sprites[nextSprite].age = -delay
        sprites[nextSprite].lifetime = life
        sprites[nextSprite].size = size
        sprites[nextSprite].opacity = reducedFlash && isBright ? opacity * 0.4 : opacity
        sprites[nextSprite].fadeIn = fadeIn
        // A star keeps its long rays upright; everything else looks different each time.
        sprites[nextSprite].roll = shape == .star ? .random(in: -0.3...0.3) : .random(in: 0...(2 * .pi))
        sprites[nextSprite].rollRate = rollRate
        sprites[nextSprite].isActive = true
        let entity = sprites[nextSprite].entity
        entity.model?.materials = [SpriteAtlas.material(shape, tint)]
        entity.position = point
        entity.isEnabled = false
        nextSprite = (nextSprite + 1) % sprites.count
    }

    /// Single glowing mote, used for trails.
    func mote(at point: SIMD3<Float>, _ tint: SpriteAtlas.Tint, size: Float, life: Float = 0.3) {
        sprite(.glow, tint, at: point, size: (size, size * 0.15), life: life, opacity: 0.7)
    }

    func puff(at point: SIMD3<Float>, size: Float = 0.12, opacity: Float = 0.45, velocity: SIMD3<Float> = [0, 0.18, 0]) {
        sprite(.smoke, .smoke, at: point, size: (size * 0.4, size * 1.7), life: .random(in: 0.6...0.9), opacity: opacity, velocity: velocity, drag: 1.5,
               rollRate: .random(in: -0.7...0.7), fadeIn: 0.12)
    }

    /// A slow cloud that stays for a while.
    func fog(at point: SIMD3<Float>, _ tint: SpriteAtlas.Tint, size: Float) {
        sprite(.smoke, tint, at: point, size: (size * 0.6, size * 1.4), life: .random(in: 1.4...2.2), opacity: 0.3, velocity: [0, 0.06, 0], rollRate: .random(in: -0.4...0.4), fadeIn: 0.4)
    }

    /// Something decayed takes a hit: a burst of dust and glowing specks, no blood.
    func splash(at point: SIMD3<Float>, _ tint: SpriteAtlas.Tint, size: Float) {
        let back = Self.direction(camera.translation - point)
        sprite(.smoke, .smoke, at: point + back * 0.03, size: (size * 0.5, size * 1.6), life: 0.4, opacity: 0.7, velocity: back * 0.5, drag: 3)
        sprite(.star, .hot, at: point + back * 0.03, size: (size * 0.3, size * 0.8), life: 0.07)
        for _ in 0..<max(3, budget / 3) {
            let way = Self.direction(SIMD3<Float>.random(in: -1...1) + back * 0.8 + [0, 0.4, 0])
            sprite(.glow, tint, at: point, size: (0.035, 0.008), life: .random(in: 0.25...0.6), velocity: way * Float.random(in: 0.8...2.4), drag: 2)
        }
    }

    func ring(at point: SIMD3<Float>, _ tint: SpriteAtlas.Tint, size: Float, life: Float = 0.35, delay: Float = 0) {
        sprite(.ring, tint, at: point, size: (size * 0.2, size), life: life, delay: delay)
    }

    /// Flash, fireball, then smoke. `isLiving` keeps creatures free of black smoke.
    func explosion(at point: SIMD3<Float>, radius: Float, _ tint: SpriteAtlas.Tint, scraps: Int = 0, isLiving: Bool = false) {
        sprite(.star, .hot, at: point, size: (radius * 1.2, radius * 3.2), life: 0.12)
        sprite(.glow, tint, at: point, size: (radius * 1.6, radius * 3.4), life: 0.45, opacity: 0.85)
        sprite(.ring, tint, at: point, size: (radius * 0.4, radius * 3), life: 0.34, opacity: 0.8, delay: 0.03)
        let isRich = budget >= 14
        for i in 0..<(isRich ? 4 : 2) {
            let way = Self.direction(.random(in: -1...1))
            sprite(.flame, i == 0 ? .hot : tint, at: point + way * radius * 0.2, size: (radius * 0.5, radius * .random(in: 1.2...1.9)), life: .random(in: 0.22...0.42),
                   velocity: way * radius * 2.4, drag: 6, rollRate: .random(in: -3...3), delay: Float(i) * 0.02)
        }
        if !isLiving {
            for _ in 0..<(isRich ? 5 : 2) {
                let way = Self.direction(.random(in: -1...1))
                sprite(.smoke, .smoke, at: point + way * radius * 0.35, size: (radius * 0.8, radius * 2.3), life: .random(in: 0.8...1.5), opacity: 0.55,
                       velocity: way * radius * 1.3 + [0, 0.35, 0], drag: 2.2, rollRate: .random(in: -0.8...0.8), delay: .random(in: 0.05...0.16), fadeIn: 0.15)
            }
        }
        impact(at: point, strength: 1.2 + radius * 0.6)
        for _ in 0..<min(scraps, budget) {
            let way = SIMD3<Float>(.random(in: -1...1), .random(in: 0.1...1.3), .random(in: -1...1))
            debris[nextDebris].velocity = way * (1.4 + radius)
            debris[nextDebris].axis = Self.direction(.random(in: -1...1))
            debris[nextDebris].spin = .random(in: 6...20)
            debris[nextDebris].age = 0
            debris[nextDebris].lifetime = .random(in: 1...2)
            debris[nextDebris].entity.position = point + way * 0.05
            debris[nextDebris].entity.isEnabled = true
            nextDebris = (nextDebris + 1) % debris.count
        }
        guard !reducedFlash else { return }
        // Lights up the other enemies for a moment.
        blast = max(blast, min(1.6, 0.5 + radius))
        blastLight.position = point
        blastLight.light.color = tint.color
    }

    /// A creature dissolves into light.
    func dissolve(at point: SIMD3<Float>, radius: Float, _ tint: SpriteAtlas.Tint) {
        for _ in 0..<max(6, budget * 2 / 3) {
            let way = Self.direction(.random(in: -1...1)), size = 0.03 + radius * .random(in: 0.08...0.2)
            sprite(.glow, tint, at: point + way * radius * 0.5, size: (size, size * 0.2), life: .random(in: 0.5...1.2), velocity: way * 0.9 + [0, 0.5, 0], drag: 1.8,
                   delay: .random(in: 0...0.2), fadeIn: 0.1)
        }
    }

    /// Something steps through from elsewhere. Open for as long as it takes to arrive.
    func rift(at point: SIMD3<Float>, size: Float, life: Float = 1.1) {
        sprite(.glow, .violet, at: point, size: (0, size * 3.4), life: life, opacity: 0.55, motion: .portal)
        sprite(.vortex, .violet, at: point, size: (0, size * 2.6), life: life, rollRate: 4, motion: .portal)
        sprite(.vortex, .blue, at: point, size: (0, size * 1.7), life: life * 0.92, opacity: 0.7, rollRate: 7, delay: 0.06, motion: .portal)
        // Dust is pulled in, and the closing leaves a spark.
        for _ in 0..<max(3, budget / 3) {
            let way = Self.direction(.random(in: -1...1)), wait = Float.random(in: 0...(life * 0.55))
            sprite(.glow, .violet, at: point + way * size * 1.9, size: (0.06, 0.01), life: 0.42, velocity: way * -size * 4, delay: wait, fadeIn: 0.3)
        }
        sprite(.star, .violet, at: point, size: (size * 0.6, size * 2.2), life: 0.16, delay: life * 0.96)
        ring(at: point, .violet, size: size * 3, life: 0.3, delay: life * 0.96)
    }

    /// Coins that jump out and fly to the player.
    func coins(at point: SIMD3<Float>, count: Int) {
        for i in 0..<min(count, 8) {
            let spread = SIMD3<Float>(.random(in: -0.3...0.3), .random(in: 0.05...0.35), .random(in: -0.3...0.3))
            sprite(.coin, .gold, at: point, size: (0.06, 0.03), life: .random(in: 0.7...0.85), rollRate: .random(in: 14...20), delay: 0.12 + Float(i) * 0.05,
                   motion: .collected(from: point, spread: spread))
        }
    }

    func beam(from: SIMD3<Float>, to: SIMD3<Float>, _ tint: SpriteAtlas.Tint, width: Float = 0.05, life: Float = 0.16, delay: Float = 0) {
        beams[nextBeam].from = from
        beams[nextBeam].to = to
        beams[nextBeam].age = -delay
        beams[nextBeam].lifetime = life
        beams[nextBeam].width = width
        beams[nextBeam].isActive = true
        beams[nextBeam].entity.model?.materials = [SpriteAtlas.material(.streak, tint)]
        nextBeam = (nextBeam + 1) % beams.count
    }

    /// Jagged like a spark between two poles. Strikes twice along different paths.
    func lightning(from: SIMD3<Float>, to: SIMD3<Float>) {
        let steps = 5, reach = simd_length(to - from) * 0.09
        for strike in 0..<2 {
            var last = from
            for i in 1...steps {
                let straight = simd_mix(from, to, SIMD3(repeating: Float(i) / Float(steps)))
                let next = i == steps ? to : straight + SIMD3<Float>.random(in: -reach...reach)
                beam(from: last, to: next, strike == 0 ? .hot : .blue, width: strike == 0 ? 0.09 : 0.06, life: strike == 0 ? 0.09 : 0.18, delay: Float(strike) * 0.06)
                last = next
            }
        }
        sprite(.star, .blue, at: to, size: (0.1, 0.4), life: 0.14)
        sprite(.glow, .blue, at: to, size: (0.35, 0.1), life: 0.3)
    }

    /// Replaces the standing connections, such as a repair beam. Call every frame while there are any.
    func show(_ new: [Line], dt: Float = 0) {
        sinceLineMote += dt
        let feeds = sinceLineMote > 0.09
        if feeds { sinceLineMote = 0 }
        for (i, entity) in lines.enumerated() {
            guard i < new.count else {
                entity.isEnabled = false
                continue
            }
            let line = new[i]
            stretch(entity, from: line.from, to: line.to, width: line.width * 5 * (1 + 0.22 * sin(clock * 17 + Float(i) * 2)))
            entity.model?.materials = [SpriteAtlas.material(.streak, line.tint)]
            guard feeds else { continue }
            // Shows which way the energy flows.
            let way = line.to - line.from
            sprite(.glow, line.tint, at: line.from, size: (line.width * 7, line.width * 4), life: 0.4, velocity: way / 0.4, fadeIn: 0.15)
        }
    }

    // MARK: Frame

    func update(dt: Float, muzzleGlow: Double, camera: Transform) {
        self.camera = camera
        clock += dt
        updateTracers(dt: dt)
        updateSprites(dt: dt)
        updateBeams(dt: dt)
        for i in sparks.indices where Self.advance(&sparks[i], dt: dt, floor: floor, bounce: 0.45) {
            let entity = sparks[i].entity, speed = simd_length(sparks[i].velocity)
            if speed > 0.01 { entity.orientation = simd_quatf(from: [0, 0, -1], to: sparks[i].velocity / speed) }
            // Longer the faster it flies, thinner the cooler it gets.
            let left = 1 - sparks[i].age / sparks[i].lifetime
            entity.scale = [0.0034 * left, 0.0034 * left, 0.006 + speed * 0.014 * left]
        }
        for i in casings.indices where Self.advance(&casings[i], dt: dt, floor: floor, bounce: 0.4) { Self.turn(&casings[i], dt: dt) }
        for i in debris.indices where Self.advance(&debris[i], dt: dt, floor: floor, bounce: 0.35) { Self.turn(&debris[i], dt: dt) }

        let isLit = muzzleGlow > 0.01 && !reducedFlash
        muzzleLight.isEnabled = isLit && flashSize > 0
        muzzleFlash.isEnabled = isLit && flashSize > 0
        if isLit {
            muzzleLight.light.intensity = Float(muzzleGlow) * 14_000
            // A new shot is brightest first; each one gets its own shape.
            if muzzleGlow > 0.95 { muzzleFlash.orientation = simd_quatf(angle: .random(in: 0...(2 * .pi)), axis: [0, 0, 1]) }
            let glow = Float(muzzleGlow)
            muzzleFlash.scale = SIMD3(repeating: flashSize * (1.25 - 0.55 * glow))
            muzzleFlash.components.set(OpacityComponent(opacity: glow))
        }
        blast *= exp(-13 * dt)
        blastLight.isEnabled = blast > 0.02
        if blastLight.isEnabled { blastLight.light.intensity = blast * 60_000 }
    }

    private func updateTracers(dt: Float) {
        for i in tracers.indices where tracers[i].distance > 0 {
            let before = tracers[i].age * Self.tracerSpeed
            tracers[i].age += dt
            let now = tracers[i].age * Self.tracerSpeed, distance = tracers[i].distance
            let entity = tracers[i].entity, from = tracers[i].from, way = tracers[i].way
            if before < distance, now >= distance, tracers[i].strikes { impact(at: from + way * distance) }
            // The tail leaves the muzzle after the head and catches up at the target.
            let tail = max(0, before - Self.tracerLength), head = min(distance, max(now, Self.tracerLength * 0.6))
            guard tail < distance else {
                tracers[i].distance = 0
                entity.isEnabled = false
                continue
            }
            stretch(entity, from: from + way * tail, to: from + way * head, width: tracers[i].width)
        }
    }

    private func updateSprites(dt: Float) {
        for i in sprites.indices where sprites[i].isActive {
            sprites[i].age += dt
            let entity = sprites[i].entity
            guard sprites[i].age >= 0 else { continue }
            let t = sprites[i].age / sprites[i].lifetime
            guard t < 1 else {
                sprites[i].isActive = false
                entity.isEnabled = false
                continue
            }
            entity.isEnabled = true
            sprites[i].roll += sprites[i].rollRate * dt
            let size = sprites[i].size
            var opacity = sprites[i].opacity * (sprites[i].fadeIn > 0 ? min(1, t / sprites[i].fadeIn) : 1)
            switch sprites[i].motion {
            case .burst:
                sprites[i].velocity *= exp(-sprites[i].drag * dt)
                entity.position += sprites[i].velocity * dt
                entity.scale = SIMD3(repeating: size.from + (size.to - size.from) * Float(Ease.out(Double(t))))
                opacity *= 1 - Float(Ease.smooth(Double(t), 0.25, 1))
                entity.orientation = camera.rotation * simd_quatf(angle: sprites[i].roll, axis: [0, 0, 1])
            case .portal:
                entity.scale = SIMD3(repeating: max(0.001, size.to * Float(Ease.openAndClose(Double(t)))))
                entity.orientation = camera.rotation * simd_quatf(angle: sprites[i].roll, axis: [0, 0, 1])
            case .collected(let from, let spread):
                let goal = camera.translation + camera.rotation.act([0, -0.22, -0.25])
                let out = from + spread * Float(Ease.out(Double(t) * 2.2)), pull = Float(Ease.into(Double(t)))
                entity.position = simd_mix(out, goal, SIMD3(repeating: pull))
                let scale = size.from + (size.to - size.from) * pull
                // Turns around its upright axis like a tossed coin.
                entity.scale = [scale * max(0.12, abs(cos(sprites[i].roll))), scale, scale]
                entity.orientation = camera.rotation
            }
            entity.components.set(OpacityComponent(opacity: opacity))
        }
    }

    private func updateBeams(dt: Float) {
        for i in beams.indices where beams[i].isActive {
            beams[i].age += dt
            guard beams[i].age >= 0 else {
                beams[i].entity.isEnabled = false
                continue
            }
            let left = 1 - beams[i].age / beams[i].lifetime
            guard left > 0 else {
                beams[i].isActive = false
                beams[i].entity.isEnabled = false
                continue
            }
            stretch(beams[i].entity, from: beams[i].from, to: beams[i].to, width: beams[i].width * left)
        }
    }

    /// Lays a flat streak between two points and turns its face to the camera.
    func stretch(_ entity: ModelEntity, from: SIMD3<Float>, to: SIMD3<Float>, width: Float) {
        let way = to - from, length = simd_length(way), middle = (from + to) / 2
        guard length > 0.001 else {
            entity.isEnabled = false
            return
        }
        let along = way / length, view = camera.translation - middle
        var across = simd_cross(view, along)
        // Looking straight along it: any side will do.
        if simd_length(across) < 0.0001 { across = simd_cross(camera.rotation.act([0, 1, 0]), along) }
        across = Self.direction(across)
        entity.position = middle
        entity.orientation = simd_quatf(simd_float3x3(along, across, simd_cross(along, across)))
        // The picture fades towards its ends, so make up for that.
        entity.scale = [length * 1.12, width, 1]
        entity.isEnabled = true
    }

    private static func direction(_ v: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(v)
        return length > 0.0001 ? v / length : [0, 1, 0]
    }

    /// Returns whether the particle is still visible.
    private static func advance(_ particle: inout Particle, dt: Float, floor: Float?, bounce: Float) -> Bool {
        guard particle.entity.isEnabled else { return false }
        particle.age += dt
        guard particle.age < particle.lifetime else {
            particle.entity.isEnabled = false
            return false
        }
        particle.velocity.y -= gravity * dt
        particle.entity.position += particle.velocity * dt
        if let floor, particle.entity.position.y < floor + 0.006, particle.velocity.y < 0 {
            particle.entity.position.y = floor + 0.006
            particle.velocity *= [0.6, -bounce, 0.6]
            particle.spin *= 0.55
            // Comes to rest instead of trembling.
            if particle.velocity.y < 0.25 {
                particle.velocity = .zero
                particle.spin = 0
            }
        }
        return true
    }

    private static func turn(_ particle: inout Particle, dt: Float) {
        particle.angle += particle.spin * dt
        particle.entity.orientation = simd_quatf(angle: particle.angle, axis: particle.axis)
        particle.entity.scale = SIMD3(repeating: min(1, (particle.lifetime - particle.age) * 4))
    }
}
