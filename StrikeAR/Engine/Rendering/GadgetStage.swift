import RealityKit
import StrikeCore
import UIKit

/// Everything thrown: in the air, on the floor, and the smoke that stays. Coordinates are this phone's own.
@MainActor
final class GadgetStage {
    /// Something took effect.
    struct Landing {
        let thrown: GadgetThrow
        let owner: PlayerID
        let point: Vec3
    }

    private struct Flying {
        let thrown: GadgetThrow
        let owner: PlayerID
        let flight: GadgetFlight
        let startedAt: TimeInterval
        let model: Entity
        var lastHeight: Double
        var isFalling = true
        var sinceMote: Float = 0
    }

    private struct Cloud {
        struct Puff {
            let entity: ModelEntity
            let offset: SIMD3<Float>
            let size: Float
            var roll: Float
            let rate: Float
        }

        let smoke: SmokeCloud
        let root: Entity
        var puffs: [Puff]
    }

    private static let plane = MeshResource.generatePlane(width: 1, height: 1)
    private let scene: GameScene
    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    private var flying: [Flying] = []
    private var clouds: [Cloud] = []
    private var dots: [ModelEntity] = []
    private let landingRing: ModelEntity
    /// Called with where it bounced.
    var onBounce: ((Vec3) -> Void)?

    init(scene: GameScene) {
        self.scene = scene
        landingRing = ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.ring, .gold)])
        // Lies flat on the floor.
        landingRing.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        dots = (0..<16).map { _ in ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.glow, .gold)]) }
        for entity in dots + [landingRing] {
            entity.isEnabled = false
            root.addChild(entity)
        }
        scene.add(root)
    }

    /// Removes everything at once.
    func clear() {
        flying.forEach { $0.model.removeFromParent() }
        clouds.forEach { $0.root.removeFromParent() }
        flying = []
        clouds = []
        showArc(nil)
        scene.hiddenPlayers = []
    }

    func remove() {
        clear()
        root.removeFromParent()
    }

    // MARK: Aiming a throw

    func showArc(_ flight: GadgetFlight?, reach: Double = 1) {
        landingRing.isEnabled = flight != nil
        for (i, dot) in dots.enumerated() {
            dot.isEnabled = flight != nil
            guard let flight else { continue }
            // The first ones would sit right in front of the eyes.
            let share = 0.08 + 0.92 * Double(i) / Double(dots.count - 1)
            dot.position = SIMD3(flight.path[Int(share * Double(flight.path.count - 1))])
            dot.orientation = scene.cameraTransform.rotation
            // About the same size on the screen near and far.
            dot.scale = SIMD3(repeating: 0.012 + 0.02 * simd_length(dot.position - scene.cameraTransform.translation))
        }
        guard let flight else { return }
        landingRing.position = SIMD3(flight.end) + [0, 0.01, 0]
        landingRing.scale = SIMD3(repeating: Float(reach) * 2)
    }

    // MARK: Throwing

    /// - Parameter flight: when it differs from a throw in an empty room.
    func add(_ thrown: GadgetThrow, by owner: PlayerID, startedAt: TimeInterval, flight: GadgetFlight? = nil) {
        let model = Self.makeModel(thrown.gadget)
        root.addChild(model)
        flying.append(Flying(thrown: thrown, owner: owner, flight: flight ?? thrown.flight, startedAt: startedAt, model: model, lastHeight: thrown.origin.y))
    }

    /// Where the frags in the air will go off. One that only flies past is no danger.
    var fragTargets: [Vec3] { flying.filter { $0.thrown.gadget == .frag }.map(\.flight.end) }

    func isHidden(_ target: Vec3, now: TimeInterval) -> Bool {
        let eye = Vec3(scene.cameraTransform.translation)
        return clouds.contains { $0.smoke.hides(target, from: eye, now: now) }
    }

    /// Moves everything and returns what took effect.
    func update(now: TimeInterval, dt: Double) -> [Landing] {
        var landings: [Landing] = []
        for i in flying.indices {
            let age = now - flying[i].startedAt, point = flying[i].flight.position(after: age), model = flying[i].model
            model.position = SIMD3(point)
            let isMoving = simd_length(SIMD3<Float>(point - flying[i].flight.position(after: age - 0.03))) > 0.004
            if isMoving { model.orientation = simd_quatf(angle: Float(age) * 9, axis: simd_normalize([1, 0.35, 0.2])) }
            let isFalling = point.y < flying[i].lastHeight
            if !isFalling, flying[i].isFalling, age > 0.1, point.y < flying[i].thrown.floor + 0.3 { onBounce?(point) }
            flying[i].isFalling = isFalling
            flying[i].lastHeight = point.y
            flying[i].sinceMote += Float(dt)
            // Blinks faster and faster.
            let left = flying[i].thrown.gadget.fuse - age
            if flying[i].sinceMote > Float(max(0.06, left * 0.16)) {
                flying[i].sinceMote = 0
                scene.effects.mote(at: SIMD3(point) + [0, 0.05, 0], flying[i].thrown.gadget == .frag ? .red : .blue, size: 0.16, life: 0.16)
            }
            if left <= 0 { landings.append(Landing(thrown: flying[i].thrown, owner: flying[i].owner, point: flying[i].flight.end)) }
        }
        flying.removeAll { entry in
            guard now - entry.startedAt >= entry.thrown.gadget.fuse else { return false }
            entry.model.removeFromParent()
            return true
        }
        for landing in landings { show(landing, now: now) }
        updateClouds(now: now, dt: Float(dt))
        return landings
    }

    private func show(_ landing: Landing, now: TimeInterval) {
        let point = SIMD3<Float>(landing.point), effects = scene.effects
        switch landing.thrown.gadget {
        case .frag:
            effects.explosion(at: point + [0, 0.12, 0], radius: 0.9, .ember, scraps: 10)
        case .flash:
            effects.explosion(at: point + [0, 0.2, 0], radius: 0.5, .hot, isLiving: true)
        case .smoke:
            clouds.append(makeCloud(at: landing.point + Vec3(0, 0.8, 0), now: now))
            if clouds.count > 3 { clouds.removeFirst().root.removeFromParent() }
        }
    }

    // MARK: Smoke

    private func makeCloud(at center: Vec3, now: TimeInterval) -> Cloud {
        let holder = Entity(), material = SpriteAtlas.material(.smoke, .fog), radius = Float(GadgetID.smokeRadius)
        holder.position = SIMD3(center)
        let count = scene.effects.budget >= 14 ? 22 : 14
        let puffs = (0..<count).map { i -> Cloud.Puff in
            let entity = ModelEntity(mesh: Self.plane, materials: [material])
            holder.addChild(entity)
            // Spread evenly around the middle, fuller below than above.
            let turn = Float(i) * 2.4, height = Float(i) / Float(count - 1) * 1.5 - 0.7, wide = sqrt(max(0.1, 1 - height * height * 0.8))
            let out = radius * 0.62 * wide * (i.isMultiple(of: 3) ? 0.35 : 1)
            return Cloud.Puff(entity: entity, offset: [cos(turn) * out, height * radius * 0.75, sin(turn) * out], size: radius * .random(in: 1.15...1.6),
                              roll: .random(in: 0...6), rate: .random(in: -0.16...0.16))
        }
        root.addChild(holder)
        return Cloud(smoke: SmokeCloud(center: center, startedAt: now), root: holder, puffs: puffs)
    }

    private func updateClouds(now: TimeInterval, dt: Float) {
        clouds.removeAll { cloud in
            guard now - cloud.smoke.startedAt > GadgetID.smokeDuration else { return false }
            cloud.root.removeFromParent()
            return true
        }
        for i in clouds.indices {
            let age = now - clouds[i].smoke.startedAt
            let open = Float(Ease.out(age / 0.9)), opacity = Float(1 - Ease.smooth(age, GadgetID.smokeDuration - 1.8, GadgetID.smokeDuration))
            for j in clouds[i].puffs.indices {
                clouds[i].puffs[j].roll += clouds[i].puffs[j].rate * dt
                let puff = clouds[i].puffs[j], drift = Float(sin(age * 0.6 + Double(j))) * 0.05
                puff.entity.position = puff.offset * (0.25 + 0.75 * open) + [drift, Float(age) * 0.015, 0]
                puff.entity.scale = SIMD3(repeating: puff.size * (0.25 + 0.75 * open))
                puff.entity.orientation = scene.cameraTransform.rotation * simd_quatf(angle: puff.roll, axis: [0, 0, 1])
            }
            clouds[i].root.components.set(OpacityComponent(opacity: opacity))
        }
    }

    /// A plain canister with a coloured band. Made up for the game.
    private static func makeModel(_ gadget: GadgetID) -> Entity {
        let holder = Entity()
        let tint: UIColor = switch gadget {
        case .frag: SpriteAtlas.Tint.red.color
        case .smoke: UIColor(white: 0.85, alpha: 1)
        case .flash: SpriteAtlas.Tint.blue.color
        }
        let dark = SimpleMaterial(color: UIColor(white: 0.13, alpha: 1), roughness: 0.45, isMetallic: true)
        let isBall = gadget == .frag
        holder.addChild(ModelEntity(mesh: isBall ? .generateSphere(radius: 0.045) : .generateCylinder(height: 0.12, radius: 0.03), materials: [dark]))
        holder.addChild(ModelEntity(mesh: .generateCylinder(height: 0.016, radius: isBall ? 0.047 : 0.032), materials: [UnlitMaterial(color: tint)]))
        let cap = ModelEntity(mesh: .generateCylinder(height: 0.025, radius: 0.014), materials: [dark])
        cap.position.y = isBall ? 0.05 : 0.07
        holder.addChild(cap)
        return holder
    }
}
