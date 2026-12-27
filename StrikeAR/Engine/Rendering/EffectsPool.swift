import RealityKit
import StrikeCore
import UIKit

/// Reusable tracers, sparks, light, smoke, beams, debris and shell casings. Nothing is allocated while playing.
@MainActor
final class EffectsPool {
    private struct Particle {
        let entity: ModelEntity
        var velocity = SIMD3<Float>.zero
        var spin: Float = 0
        var age: Float = 1
        var lifetime: Float = 0
    }

    private struct Tracer {
        let entity: ModelEntity
        var from = SIMD3<Float>.zero
        var to = SIMD3<Float>.zero
        var age: Float = 1
        var duration: Float = 0
        var strikes = false
    }

    /// Flat picture that always faces the camera.
    private struct Sprite {
        let entity: ModelEntity
        var velocity = SIMD3<Float>.zero
        var age: Float = 1
        var lifetime: Float = 0
        var size: (from: Float, to: Float) = (0, 0)
        var opacity: Float = 1
        var roll: Float = 0
        var rollRate: Float = 0
        /// Where it started, for sprites that fly to the player.
        var home: SIMD3<Float>?
    }

    private struct Beam {
        let entity: ModelEntity
        var age: Float = 1
        var lifetime: Float = 0
        var width: Float = 0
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
    /// Long side of tracers and sparks.
    private static let forward: SIMD3<Float> = [0, 0, -1]
    private static let tracerLength: Float = 0.45

    let root = AnchorEntity(world: SIMD3<Float>.zero)
    /// Attach both to the weapon's camera anchor.
    let muzzleLight = PointLight()
    let muzzleFlash = Entity()
    private var sparks: [Particle] = []
    private var casings: [Particle] = []
    private var tracers: [Tracer] = []
    private var sprites: [Sprite] = []
    private var beams: [Beam] = []
    private var lines: [ModelEntity] = []
    private var debris: [Particle] = []
    private var nextSprite = 0
    private var nextBeam = 0
    private var nextDebris = 0
    private var camera = Transform()
    private var nextSpark = 0
    private var nextCasing = 0
    private var nextTracer = 0
    var budget = 22
    var reducedFlash = false

    init() {
        for i in 0..<96 {
            let entity = ModelEntity(mesh: .generateBox(size: [0.003, 0.003, 0.03]), materials: [UnlitMaterial(color: i % 3 == 0 ? Self.ember : Self.hot)])
            sparks.append(Particle(entity: entity))
        }
        let brass = SimpleMaterial(color: UIColor(red: 0.80, green: 0.58, blue: 0.25, alpha: 1), roughness: 0.25, isMetallic: true)
        for _ in 0..<16 {
            casings.append(Particle(entity: ModelEntity(mesh: .generateCylinder(height: 0.02, radius: 0.0035), materials: [brass])))
        }
        for _ in 0..<24 {
            tracers.append(Tracer(entity: ModelEntity(mesh: .generateBox(size: [0.006, 0.006, Self.tracerLength], cornerRadius: 0.003),
                                                      materials: [UnlitMaterial(color: Self.hot)])))
        }
        for _ in 0..<96 {
            sprites.append(Sprite(entity: ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [SpriteAtlas.material(.glow, .hot)])))
        }
        for _ in 0..<24 {
            beams.append(Beam(entity: ModelEntity(mesh: .generateBox(size: 1), materials: [SpriteAtlas.film(.blue, opacity: 0.9)])))
        }
        lines = (0..<8).map { _ in ModelEntity(mesh: .generateBox(size: 1), materials: [SpriteAtlas.film(.blue, opacity: 0.6)]) }
        let scrap = SimpleMaterial(color: UIColor(white: 0.16, alpha: 1), roughness: 0.4, isMetallic: true)
        let paint = SimpleMaterial(color: UIColor(red: 0.48, green: 0.14, blue: 0.06, alpha: 1), roughness: 0.5, isMetallic: false)
        for i in 0..<28 {
            let size = SIMD3<Float>(0.02 + Float(i % 4) * 0.012, 0.012 + Float(i % 3) * 0.008, 0.03 + Float(i % 5) * 0.008)
            debris.append(Particle(entity: ModelEntity(mesh: .generateBox(size: size, cornerRadius: 0.003), materials: [i % 3 == 0 ? paint : scrap])))
        }
        let extras = sprites.map(\.entity) + beams.map(\.entity) + lines + debris.map(\.entity)
        for entity in sparks.map(\.entity) + casings.map(\.entity) + tracers.map(\.entity) + extras {
            entity.isEnabled = false
            root.addChild(entity)
        }
        // Three crossed spikes and a hot core read as a flash from every side.
        for i in 0..<3 {
            let spike = ModelEntity(mesh: .generateBox(size: [0.075, 0.010, 0.010], cornerRadius: 0.005), materials: [UnlitMaterial(color: Self.ember)])
            spike.orientation = simd_quatf(angle: Float(i) * .pi / 3, axis: [0, 0, 1])
            muzzleFlash.addChild(spike)
        }
        let core = ModelEntity(mesh: .generateSphere(radius: 0.013), materials: [UnlitMaterial(color: Self.hot)])
        core.scale = [1, 1, 2.6]
        core.position.z = -0.02
        muzzleFlash.addChild(core)
        muzzleFlash.isEnabled = false
        muzzleLight.light.color = Self.hot
        muzzleLight.light.attenuationRadius = 1.2
        muzzleLight.isEnabled = false
    }

    /// Cosmetic only: the hit has already been decided when the tracer is drawn.
    /// `width` scales the streak; heavy weapons leave a thicker one.
    func launch(from: SIMD3<Float>, to: SIMD3<Float>, strikes: Bool, width: Float = 1) {
        let distance = simd_length(to - from)
        guard distance > 0.01 else { return }
        tracers[nextTracer].from = from
        tracers[nextTracer].to = to
        tracers[nextTracer].age = 0
        tracers[nextTracer].duration = max(0.03, distance / 140)
        tracers[nextTracer].strikes = strikes
        let entity = tracers[nextTracer].entity
        entity.position = from
        entity.scale = [width, width, 1]
        entity.orientation = simd_quatf(from: Self.forward, to: (to - from) / distance)
        entity.isEnabled = true
        nextTracer = (nextTracer + 1) % tracers.count
    }

    /// Sparks where a shot lands. Deliberately no blood.
    func impact(at point: SIMD3<Float>, strength: Float = 1) {
        sprite(.glow, .hot, at: point, size: (0.10 * strength, 0.24 * strength), life: 0.12, opacity: 0.8)
        for _ in 0..<max(4, budget) {
            let spread = SIMD3<Float>(Float.random(in: -1...1), Float.random(in: -0.3...1), Float.random(in: -1...1))
            // The offset keeps a zero vector from normalizing to NaN.
            let direction = simd_normalize(spread + SIMD3<Float>(0, 0.001, 0))
            sparks[nextSpark].velocity = direction * (Float.random(in: 1.2...4.5) * strength)
            sparks[nextSpark].age = 0
            sparks[nextSpark].lifetime = .random(in: 0.12...0.4)
            sparks[nextSpark].entity.position = point
            sparks[nextSpark].entity.isEnabled = true
            nextSpark = (nextSpark + 1) % sparks.count
        }
    }

    /// `right` and `up` are the weapon's directions in the world.
    func ejectCasing(at point: SIMD3<Float>, right: SIMD3<Float>, up: SIMD3<Float>) {
        casings[nextCasing].velocity = right * Float.random(in: 0.9...1.4) + up * Float.random(in: 0.9...1.5)
        casings[nextCasing].spin = .random(in: 14...30)
        casings[nextCasing].age = 0
        casings[nextCasing].lifetime = 0.8
        casings[nextCasing].entity.position = point
        casings[nextCasing].entity.isEnabled = true
        nextCasing = (nextCasing + 1) % casings.count
    }

    // MARK: Light and smoke

    private func sprite(_ shape: SpriteAtlas.Shape, _ tint: SpriteAtlas.Tint, at point: SIMD3<Float>, size: (Float, Float), life: Float, opacity: Float = 1,
                        velocity: SIMD3<Float> = .zero, rollRate: Float = 0, home: SIMD3<Float>? = nil) {
        // Reduced flashes keeps the information and drops the brightness.
        let isBright = shape == .glow || shape == .star
        sprites[nextSprite].velocity = velocity
        sprites[nextSprite].age = 0
        sprites[nextSprite].lifetime = life
        sprites[nextSprite].size = size
        sprites[nextSprite].opacity = reducedFlash && isBright ? opacity * 0.4 : opacity
        sprites[nextSprite].roll = .random(in: 0...(2 * .pi))
        sprites[nextSprite].rollRate = rollRate
        sprites[nextSprite].home = home
        let entity = sprites[nextSprite].entity
        entity.model?.materials = [SpriteAtlas.material(shape, tint)]
        entity.position = point
        entity.scale = SIMD3(repeating: size.0)
        entity.isEnabled = true
        nextSprite = (nextSprite + 1) % sprites.count
    }

    /// Single glowing mote, used for trails.
    func mote(at point: SIMD3<Float>, _ tint: SpriteAtlas.Tint, size: Float, life: Float = 0.3) {
        sprite(.glow, tint, at: point, size: (size, size * 0.2), life: life, opacity: 0.7)
    }

    func puff(at point: SIMD3<Float>, size: Float = 0.12) {
        sprite(.smoke, .smoke, at: point, size: (size * 0.4, size * 1.5), life: 0.7, opacity: 0.45, velocity: [0, 0.18, 0], rollRate: 0.6)
    }

    func ring(at point: SIMD3<Float>, _ tint: SpriteAtlas.Tint, size: Float, life: Float = 0.35) {
        sprite(.ring, tint, at: point, size: (size * 0.2, size), life: life)
    }

    func explosion(at point: SIMD3<Float>, radius: Float, _ tint: SpriteAtlas.Tint, scraps: Int = 0) {
        sprite(.star, .hot, at: point, size: (radius * 0.9, radius * 1.9), life: 0.14)
        sprite(.glow, tint, at: point, size: (radius * 1.2, radius * 2.6), life: 0.38, opacity: 0.9)
        sprite(.ring, tint, at: point, size: (radius * 0.3, radius * 2.4), life: 0.42, opacity: 0.8)
        for _ in 0..<(budget >= 14 ? 4 : 2) {
            let offset = SIMD3<Float>.random(in: -0.4...0.4) * radius
            sprite(.smoke, .smoke, at: point + offset, size: (radius * 0.5, radius * 1.7), life: .random(in: 0.6...1.1), opacity: 0.6,
                   velocity: offset * 0.8 + [0, 0.25, 0], rollRate: .random(in: -0.8...0.8))
        }
        impact(at: point, strength: 1.2 + radius * 0.6)
        for _ in 0..<min(scraps, budget) {
            let way = SIMD3<Float>(.random(in: -1...1), .random(in: 0...1.3), .random(in: -1...1))
            debris[nextDebris].velocity = way * (1.4 + radius)
            debris[nextDebris].spin = .random(in: 6...20)
            debris[nextDebris].age = 0
            debris[nextDebris].lifetime = .random(in: 0.7...1.3)
            debris[nextDebris].entity.position = point + way * 0.05
            debris[nextDebris].entity.isEnabled = true
            nextDebris = (nextDebris + 1) % debris.count
        }
    }

    /// A creature dissolves into light.
    func dissolve(at point: SIMD3<Float>, radius: Float, _ tint: SpriteAtlas.Tint) {
        for _ in 0..<max(6, budget / 2) {
            let way = SIMD3<Float>(.random(in: -1...1), .random(in: -0.4...1.2), .random(in: -1...1))
            sprite(.glow, tint, at: point + way * radius * 0.4, size: (0.03 + radius * 0.16, 0.01), life: .random(in: 0.4...0.9), velocity: way * 0.7)
        }
    }

    /// Something steps through from elsewhere.
    func rift(at point: SIMD3<Float>, size: Float) {
        sprite(.glow, .violet, at: point, size: (size * 0.3, size * 2.2), life: 0.9, opacity: 0.8)
        sprite(.ring, .violet, at: point, size: (size * 0.1, size * 2.4), life: 0.95, rollRate: 3)
        sprite(.ring, .blue, at: point, size: (size * 0.05, size * 1.6), life: 0.8, opacity: 0.8, rollRate: -4)
        for _ in 0..<budget / 4 {
            let way = SIMD3<Float>(.random(in: -1...1), .random(in: -1...1), .random(in: -1...1))
            sprite(.glow, .violet, at: point + way * size, size: (0.05, 0.02), life: .random(in: 0.4...0.8), velocity: way * -size * 1.2)
        }
    }

    /// Coins that fly to the player.
    func coins(at point: SIMD3<Float>, count: Int) {
        for _ in 0..<min(count, 8) {
            let start = point + SIMD3<Float>.random(in: -0.15...0.15)
            sprite(.glow, .gold, at: start, size: (0.07, 0.035), life: .random(in: 0.55...0.95), home: start)
        }
    }

    func beam(from: SIMD3<Float>, to: SIMD3<Float>, _ tint: SpriteAtlas.Tint, width: Float = 0.012, life: Float = 0.16) {
        guard Self.stretch(beams[nextBeam].entity, from: from, to: to, width: width) else { return }
        beams[nextBeam].entity.model?.materials = [SpriteAtlas.film(tint, opacity: 0.9)]
        beams[nextBeam].age = 0
        beams[nextBeam].lifetime = life
        beams[nextBeam].width = width
        nextBeam = (nextBeam + 1) % beams.count
    }

    /// Jagged like a spark between two poles.
    func lightning(from: SIMD3<Float>, to: SIMD3<Float>) {
        let steps = 5, reach = simd_length(to - from) * 0.09
        var last = from
        for i in 1...steps {
            let straight = simd_mix(from, to, SIMD3(repeating: Float(i) / Float(steps)))
            let next = i == steps ? to : straight + SIMD3<Float>.random(in: -reach...reach)
            beam(from: last, to: next, .blue, width: 0.014, life: 0.2)
            last = next
        }
        sprite(.glow, .blue, at: to, size: (0.3, 0.05), life: 0.25)
    }

    /// Replaces the standing connections, such as a repair beam. Call every frame while there are any.
    func show(_ new: [Line]) {
        for (i, entity) in lines.enumerated() {
            guard i < new.count else {
                entity.isEnabled = false
                continue
            }
            _ = Self.stretch(entity, from: new[i].from, to: new[i].to, width: new[i].width * .random(in: 0.6...1.2))
            entity.model?.materials = [SpriteAtlas.film(new[i].tint, opacity: 0.6)]
        }
    }

    private static func stretch(_ entity: ModelEntity, from: SIMD3<Float>, to: SIMD3<Float>, width: Float) -> Bool {
        let way = to - from, length = simd_length(way)
        guard length > 0.01 else {
            entity.isEnabled = false
            return false
        }
        entity.position = (from + to) / 2
        entity.orientation = simd_quatf(from: forward, to: way / length)
        entity.scale = [width, width, length]
        entity.isEnabled = true
        return true
    }

    private func updateSprites(dt: Float) {
        for i in sprites.indices where sprites[i].entity.isEnabled {
            sprites[i].age += dt
            let entity = sprites[i].entity, t = sprites[i].age / sprites[i].lifetime
            guard t < 1 else {
                entity.isEnabled = false
                continue
            }
            if let home = sprites[i].home {
                let goal = camera.translation + camera.rotation.act([0, -0.22, -0.25])
                entity.position = simd_mix(home, goal, SIMD3(repeating: t * t)) + [0, sin(t * .pi) * 0.12, 0]
            } else {
                entity.position += sprites[i].velocity * dt
            }
            sprites[i].roll += sprites[i].rollRate * dt
            // Fast at first, like anything that blows apart.
            let grown = 1 - (1 - t) * (1 - t)
            entity.scale = SIMD3(repeating: sprites[i].size.from + (sprites[i].size.to - sprites[i].size.from) * grown)
            entity.orientation = camera.rotation * simd_quatf(angle: sprites[i].roll, axis: [0, 0, 1])
            entity.components.set(OpacityComponent(opacity: sprites[i].opacity * (sprites[i].home == nil ? 1 - t * t : 1)))
        }
        for i in beams.indices where beams[i].entity.isEnabled {
            beams[i].age += dt
            let left = 1 - beams[i].age / beams[i].lifetime
            guard left > 0 else {
                beams[i].entity.isEnabled = false
                continue
            }
            beams[i].entity.scale.x = beams[i].width * left
            beams[i].entity.scale.y = beams[i].width * left
        }
        for i in debris.indices where Self.advance(&debris[i], dt: dt) {
            debris[i].entity.orientation = simd_quatf(angle: debris[i].age * debris[i].spin, axis: simd_normalize([0.4, 1, 0.6]))
            debris[i].entity.scale = SIMD3(repeating: min(1, (debris[i].lifetime - debris[i].age) * 4))
        }
    }

    func update(dt: Float, muzzleGlow: Double, camera: Transform) {
        self.camera = camera
        updateSprites(dt: dt)
        for i in tracers.indices where tracers[i].entity.isEnabled {
            tracers[i].age += dt
            let t = min(1, tracers[i].age / tracers[i].duration)
            tracers[i].entity.position = simd_mix(tracers[i].from, tracers[i].to, SIMD3(repeating: t))
            if t >= 1 {
                tracers[i].entity.isEnabled = false
                if tracers[i].strikes { impact(at: tracers[i].to) }
            }
        }
        for i in sparks.indices where Self.advance(&sparks[i], dt: dt) {
            let entity = sparks[i].entity, speed = simd_length(sparks[i].velocity)
            if speed > 0.01 { entity.orientation = simd_quatf(from: Self.forward, to: sparks[i].velocity / speed) }
            entity.scale = SIMD3(repeating: 1 - sparks[i].age / sparks[i].lifetime)
        }
        for i in casings.indices where Self.advance(&casings[i], dt: dt) {
            casings[i].entity.orientation = simd_quatf(angle: casings[i].age * casings[i].spin, axis: simd_normalize([1, 0.4, 0.3]))
        }
        let isLit = muzzleGlow > 0.01 && !reducedFlash
        muzzleLight.isEnabled = isLit
        muzzleFlash.isEnabled = isLit
        if isLit {
            muzzleLight.light.intensity = Float(muzzleGlow) * 14_000
            // A new shot is brightest first; each one gets its own shape.
            if muzzleGlow > 0.95 { muzzleFlash.orientation = simd_quatf(angle: .random(in: 0...(.pi)), axis: [0, 0, 1]) }
            muzzleFlash.scale = SIMD3(repeating: 0.4 + Float(muzzleGlow))
        }
    }

    /// Returns whether the particle is still visible.
    private static func advance(_ particle: inout Particle, dt: Float) -> Bool {
        guard particle.entity.isEnabled else { return false }
        particle.age += dt
        guard particle.age < particle.lifetime else {
            particle.entity.isEnabled = false
            return false
        }
        particle.velocity.y -= gravity * dt
        particle.entity.position += particle.velocity * dt
        return true
    }
}
