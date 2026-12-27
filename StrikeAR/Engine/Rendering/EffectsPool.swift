import RealityKit
import StrikeCore
import UIKit

/// Reusable tracers, sparks, shell casings and muzzle flash. Nothing is allocated while playing.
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
        for _ in 0..<12 {
            tracers.append(Tracer(entity: ModelEntity(mesh: .generateBox(size: [0.006, 0.006, Self.tracerLength], cornerRadius: 0.003),
                                                      materials: [UnlitMaterial(color: Self.hot)])))
        }
        for entity in sparks.map(\.entity) + casings.map(\.entity) + tracers.map(\.entity) {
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
    func launch(from: SIMD3<Float>, to: SIMD3<Float>, strikes: Bool) {
        let distance = simd_length(to - from)
        guard distance > 0.01 else { return }
        tracers[nextTracer].from = from
        tracers[nextTracer].to = to
        tracers[nextTracer].age = 0
        tracers[nextTracer].duration = max(0.03, distance / 140)
        tracers[nextTracer].strikes = strikes
        let entity = tracers[nextTracer].entity
        entity.position = from
        entity.orientation = simd_quatf(from: Self.forward, to: (to - from) / distance)
        entity.isEnabled = true
        nextTracer = (nextTracer + 1) % tracers.count
    }

    /// Sparks where a shot lands. Deliberately no blood.
    func impact(at point: SIMD3<Float>, strength: Float = 1) {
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

    func update(dt: Float, muzzleGlow: Double) {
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
