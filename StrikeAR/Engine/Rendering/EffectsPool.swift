import RealityKit
import StrikeCore
import UIKit

/// Reusable paintball, splash and muzzle-light entities. Nothing is allocated while playing.
@MainActor
final class EffectsPool {
    private struct Droplet {
        let entity: ModelEntity
        var velocity = SIMD3<Float>.zero
        var age: Float = 1
        var lifetime: Float = 0
    }

    private struct Paintball {
        let entity: ModelEntity
        var from = SIMD3<Float>.zero
        var to = SIMD3<Float>.zero
        var age: Float = 1
        var duration: Float = 0
        var splashes = false
    }

    private static let paint: [UIColor] = [
        UIColor(red: 1, green: 0.71, blue: 0.28, alpha: 1), UIColor(red: 0.34, green: 0.67, blue: 1, alpha: 1),
        UIColor(red: 0.43, green: 0.86, blue: 0.59, alpha: 1)
    ]
    private static let gravity: Float = 5

    let root = AnchorEntity(world: SIMD3<Float>.zero)
    /// Attach to the weapon's camera anchor.
    let muzzleLight = PointLight()
    private var droplets: [Droplet] = []
    private var paintballs: [Paintball] = []
    private var nextDroplet = 0
    private var nextPaintball = 0
    var budget = 22
    var reducedFlash = false

    init() {
        for i in 0..<96 {
            let entity = ModelEntity(mesh: .generateSphere(radius: 0.012), materials: [SimpleMaterial(color: Self.paint[i % 3], roughness: 0.25, isMetallic: false)])
            entity.isEnabled = false
            root.addChild(entity)
            droplets.append(Droplet(entity: entity))
        }
        for _ in 0..<12 {
            let entity = ModelEntity(mesh: .generateSphere(radius: 0.009), materials: [UnlitMaterial(color: Self.paint[0])])
            entity.isEnabled = false
            root.addChild(entity)
            paintballs.append(Paintball(entity: entity))
        }
        muzzleLight.light.color = Self.paint[0]
        muzzleLight.light.attenuationRadius = 1.2
        muzzleLight.isEnabled = false
    }

    /// Cosmetic only: the hit has already been decided when the ball is drawn.
    func launch(from: SIMD3<Float>, to: SIMD3<Float>, splashes: Bool) {
        paintballs[nextPaintball].from = from
        paintballs[nextPaintball].to = to
        paintballs[nextPaintball].age = 0
        paintballs[nextPaintball].duration = max(0.04, simd_length(to - from) / 55)
        paintballs[nextPaintball].splashes = splashes
        paintballs[nextPaintball].entity.isEnabled = true
        paintballs[nextPaintball].entity.position = from
        nextPaintball = (nextPaintball + 1) % paintballs.count
    }

    func splash(at point: SIMD3<Float>, strength: Float = 1) {
        for _ in 0..<max(4, budget) {
            let spread = SIMD3<Float>(Float.random(in: -1...1), Float.random(in: -0.4...1), Float.random(in: -1...1))
            // The offset keeps a zero vector from normalizing to NaN.
            let direction = simd_normalize(spread + SIMD3<Float>(0, 0.001, 0))
            droplets[nextDroplet].velocity = direction * (Float.random(in: 0.5...2.1) * strength)
            droplets[nextDroplet].age = 0
            droplets[nextDroplet].lifetime = .random(in: 0.3...0.6)
            droplets[nextDroplet].entity.position = point
            droplets[nextDroplet].entity.isEnabled = true
            nextDroplet = (nextDroplet + 1) % droplets.count
        }
    }

    func update(dt: Float, muzzleGlow: Double) {
        for i in paintballs.indices where paintballs[i].entity.isEnabled {
            paintballs[i].age += dt
            let t = min(1, paintballs[i].age / paintballs[i].duration)
            paintballs[i].entity.position = simd_mix(paintballs[i].from, paintballs[i].to, SIMD3(repeating: t))
            if t >= 1 {
                paintballs[i].entity.isEnabled = false
                if paintballs[i].splashes { splash(at: paintballs[i].to) }
            }
        }
        for i in droplets.indices where droplets[i].entity.isEnabled {
            droplets[i].age += dt
            guard droplets[i].age < droplets[i].lifetime else {
                droplets[i].entity.isEnabled = false
                continue
            }
            droplets[i].velocity.y -= Self.gravity * dt
            droplets[i].entity.position += droplets[i].velocity * dt
            droplets[i].entity.scale = SIMD3(repeating: 1 - droplets[i].age / droplets[i].lifetime)
        }
        let isLit = muzzleGlow > 0.01 && !reducedFlash
        muzzleLight.isEnabled = isLit
        if isLit { muzzleLight.light.intensity = Float(muzzleGlow) * 9000 }
    }
}
