import RealityKit
import StrikeCore
import UIKit

/// One enemy in the room. The rules move it; everything it does with its body is animated here.
@MainActor
final class MonsterEntity {
    struct Context {
        var time: Float
        var dt: Float
        var camera: Transform
        var floor: Float
        var isBossShielded = false
        var isFrozen = false
    }

    private struct Part {
        let entity: Entity
        let rest: simd_quatf
        let position: SIMD3<Float>
    }

    private enum Mood { case calm, alarmed, struck, frozen }

    let kind: MonsterKind
    let root = Entity()
    private let content: Entity
    private var parts: [String: Part] = [:]
    private var glows: [(entity: Entity, color: UIColor)] = []
    private var mood: Mood?
    private let isElite: Bool
    private let shadow: ModelEntity
    private let barBack: ModelEntity
    private let barFill: ModelEntity
    private var shield: ModelEntity?
    private var stride: Float = 0
    private var opening: Float = 0
    private var punch: Float = 0
    private var lean = SIMD2<Float>.zero
    private(set) var position = SIMD3<Float>.zero

    // MARK: Loading

    private static var templates: [MonsterKind: Entity] = [:]

    static func load(_ kinds: Set<MonsterKind>) async {
        for kind in MonsterKind.allCases where kinds.contains(kind) && templates[kind] == nil {
            guard let url = Bundle.main.url(forResource: kind.rawValue, withExtension: "usdz") else { continue }
            templates[kind] = try? await Entity(contentsOf: url)
        }
    }

    /// The models are only needed while a raid runs.
    static func unload() { templates.removeAll() }

    init(_ monster: Monster) {
        kind = monster.kind
        isElite = monster.isElite
        content = Self.templates[monster.kind]?.clone(recursive: true) ?? Self.stand(for: monster.kind)
        shadow = ModelEntity(mesh: .generatePlane(width: 1, height: 1), materials: [SpriteAtlas.material(.shadow, .black)])
        shadow.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        barBack = ModelEntity(mesh: .generatePlane(width: 0.26, height: 0.026), materials: [UnlitMaterial(color: UIColor(white: 0.04, alpha: 1))])
        barFill = ModelEntity(mesh: .generatePlane(width: 0.25, height: 0.016),
                              materials: [UnlitMaterial(color: monster.isElite ? SpriteAtlas.Tint.gold.color : UIColor(red: 0.91, green: 0.29, blue: 0.27, alpha: 1))])
        root.addChild(content)
        root.addChild(shadow)
        root.addChild(barBack)
        root.addChild(barFill)
        barBack.isEnabled = false
        barFill.isEnabled = false
        collect(content)
        if kind.isBoss {
            let bubble = ModelEntity(mesh: .generateSphere(radius: Float(kind.traits.radius) * 1.5), materials: [SpriteAtlas.film(.blue, opacity: 0.22)])
            root.addChild(bubble)
            shield = bubble
        }
    }

    /// Shape used only if a model is missing.
    private static func stand(for kind: MonsterKind) -> Entity {
        let entity = Entity()
        entity.addChild(ModelEntity(mesh: .generateSphere(radius: Float(kind.traits.radius)), materials: [SimpleMaterial(color: UIColor(white: 0.12, alpha: 1), roughness: 0.4, isMetallic: true)]))
        let eye = ModelEntity(mesh: .generateSphere(radius: Float(kind.traits.radius) * 0.4), materials: [UnlitMaterial(color: SpriteAtlas.Tint.ember.color)])
        eye.position.z = -Float(kind.traits.radius) * 0.8
        entity.addChild(eye)
        return entity
    }

    private func collect(_ entity: Entity) {
        if !entity.name.isEmpty, parts[entity.name] == nil {
            parts[entity.name] = Part(entity: entity, rest: entity.orientation(relativeTo: content), position: entity.position(relativeTo: content))
        }
        if entity.name.hasPrefix("Glow"), entity.components[ModelComponent.self] != nil || !entity.children.isEmpty {
            glows.append((entity, Self.glowColor(entity.name, kind)))
            return
        }
        for child in entity.children { collect(child) }
    }

    private static func glowColor(_ name: String, _ kind: MonsterKind) -> UIColor {
        if name == "GlowPupil" { return SpriteAtlas.Tint.hot.color }
        return switch kind {
        case .drone, .brute, .warden: SpriteAtlas.Tint.ember.color
        case .crawler, .wisp, .spitter, .broodmother: SpriteAtlas.Tint.green.color
        case .mender, .pylon: SpriteAtlas.Tint.blue.color
        }
    }

    static func tint(_ kind: MonsterKind) -> SpriteAtlas.Tint {
        switch kind {
        case .drone, .brute, .warden: .ember
        case .crawler, .wisp, .spitter, .broodmother: .green
        case .mender, .pylon: .blue
        }
    }

    // MARK: Animation

    /// Called when a shot lands.
    func strike(isWeakPoint: Bool) { punch = min(1, punch + (isWeakPoint ? 1 : 0.55)) }

    func update(_ monster: Monster, clock: TimeInterval, _ context: Context) {
        let time = context.time + Float(monster.id) * 1.7, dt = context.dt
        let facing = SIMD3<Float>(monster.facing), velocity = SIMD3<Float>(monster.velocity)
        let isWindingUp = monster.activity == .windingUp, progress = Float(monster.progress(at: clock))
        position = SIMD3(monster.position)

        // Bosses stay open after an attack, which is the moment to hit them.
        let wanted: Float = isWindingUp ? 0.35 + progress * 0.65 : monster.activity == .recovering ? 1 : monster.activity == .lunging ? 0.8 : 0
        opening += (wanted - opening) * min(1, dt * 9)
        punch *= exp(-9 * dt)
        let side = simd_cross(facing, [0, 1, 0])
        let flies = kind.traits.standing == nil
        let target = SIMD2<Float>(simd_dot(velocity, side), simd_dot(velocity, facing)) * (flies ? 0.22 : 0.07)
        lean += (target - lean) * min(1, dt * 5)
        if monster.activity != .lunging { stride += (simd_length(velocity) * strideRate + 0.4) * dt }

        let yaw = simd_quatf(angle: atan2(-facing.x, -facing.z), axis: [0, 1, 0])
        root.position = position
        root.orientation = yaw
        var scale: Float = isElite ? 1.25 : 1
        if monster.activity == .arriving { scale *= max(0.01, progress * progress * (3 - 2 * progress)) }
        if kind == .wisp { scale *= 1 + sin(time * 9) * 0.06 }
        content.scale = SIMD3(repeating: scale)
        // Towards the player is -Z in here.
        var pitch = -lean.y, height: Float = 0
        if flies, kind != .pylon {
            let up = context.camera.translation.y - position.y, away = max(0.5, simd_length(SIMD2(context.camera.translation.x - position.x, context.camera.translation.z - position.z)))
            pitch += atan2(up, away) * 0.7
        }
        if kind == .brute { height = abs(sin(stride)) * 0.025 }
        if monster.activity == .lunging { pitch += 0.5 - progress * 0.8 }
        if isWindingUp, kind == .crawler {
            pitch -= progress * 0.25
            height -= progress * 0.05
        }
        let shake = punch * 0.03
        content.position = [Float.random(in: -1...1) * shake * 0.4, height, punch * 0.06]
        content.orientation = simd_quatf(angle: pitch + punch * 0.12, axis: [1, 0, 0]) * simd_quatf(angle: -lean.x, axis: [0, 0, 1])

        animateParts(monster, time: time, facingShield: context.isBossShielded)
        setMood(context.isFrozen ? .frozen : punch > 0.45 ? .struck : isWindingUp && sin(progress * progress * 40) > 0 ? .alarmed : .calm)
        updateExtras(monster, context, scale: scale)
    }

    private var strideRate: Float {
        switch kind {
        case .crawler: 14
        case .broodmother: 6
        case .brute: 5
        default: 1
        }
    }

    private func turn(_ name: String, _ angle: Float, _ axis: SIMD3<Float>) {
        guard let part = parts[name] else { return }
        part.entity.setOrientation(simd_quatf(angle: angle, axis: axis) * part.rest, relativeTo: content)
    }

    private func animateParts(_ monster: Monster, time: Float, facingShield: Bool) {
        let x: SIMD3<Float> = [1, 0, 0], y: SIMD3<Float> = [0, 1, 0], z: SIMD3<Float> = [0, 0, 1]
        switch kind {
        case .drone:
            turn("Ring", time * 1.6 + opening * 5, z)
            turn("FinL", lean.y * 1.6 + sin(time * 3) * 0.08, x)
            turn("FinR", lean.y * 1.6 - sin(time * 3) * 0.08, x)
        case .mender:
            let isBusy = monster.repairs != nil
            turn("Ring", time * (isBusy ? 5 : 1.5), y)
            for i in 0..<3 { turn("Arm\(i)", sin(time * (isBusy ? 9 : 2) + Float(i) * 2.1) * (isBusy ? 0.35 : 0.16), i == 1 ? z : x) }
        case .pylon:
            turn("Ring", time * 2.4, y)
            turn("Body", -time * 0.7, y)
        case .wisp:
            for i in 0..<5 { turn("Shard\(i)", time * 2.6 + sin(time * 4 + Float(i)) * 0.25, z) }
        case .brute:
            turn("LegL", sin(stride) * 0.38, x)
            turn("LegR", -sin(stride) * 0.38, x)
            turn("ArmL", -sin(stride) * 0.18 + opening * 0.55, x)
            turn("ArmR", sin(stride) * 0.18 + opening * 0.55, x)
            turn("ShutterT", 0.35 + opening * 1.0, x)
            turn("ShutterB", -0.35 - opening * 1.0, x)
        case .crawler, .broodmother:
            let count = kind == .crawler ? 6 : 8
            for i in 0..<count {
                let isRight = i >= count / 2, side: Float = isRight ? 1 : -1
                // Neighbouring legs step in turn.
                let phase = stride + ((i % (count / 2) + (isRight ? 1 : 0)) % 2 == 0 ? 0 : .pi)
                let lift = max(0, cos(phase)) * 0.22 + (monster.activity == .lunging ? 0.5 : 0)
                guard let part = parts["Leg\(i)"] else { continue }
                let swing = simd_quatf(angle: sin(phase) * 0.26 * side, axis: y) * simd_quatf(angle: lift * side, axis: z)
                part.entity.setOrientation(swing * part.rest, relativeTo: content)
            }
            let bite = opening * 0.45 + max(0, sin(time * 3)) * 0.08
            turn("JawL", bite, y)
            turn("JawR", -bite, y)
            turn("Abdomen", sin(time * 1.4) * 0.05 - opening * 0.28, x)
        case .spitter:
            turn("Head", sin(time * 1.3) * 0.05, y)
            // Around the edge of the mouth, away from its middle.
            let mouth = simd_normalize(SIMD3<Float>(0, 0.60, -0.80))
            open((0..<5).map { "Petal\($0)" }, along: mouth, by: 0.08 + sin(time * 2) * 0.05 + opening * 0.75)
        case .warden:
            turn("Ring", time * 0.5 + opening * 2.2, z)
            open((0..<6).map { "Plate\($0)" }, along: [0, 0, -1], by: facingShield ? -0.12 : 0.10 + sin(time * 1.5) * 0.04 + opening * 0.8)
            for i in 0..<3 { turn("Tail\(i)", sin(time * 1.7 + Float(i) * 0.9) * 0.22 - lean.y, x) }
        }
    }

    /// Tilts parts that stand in a circle outwards, like a flower.
    private func open(_ names: [String], along axis: SIMD3<Float>, by angle: Float) {
        let circle = names.compactMap { parts[$0] }
        guard !circle.isEmpty else { return }
        let center = circle.reduce(SIMD3<Float>.zero) { $0 + $1.position } / Float(circle.count)
        for part in circle {
            let out = part.position - center
            guard simd_length(out) > 0.001 else { continue }
            let hinge = simd_normalize(simd_cross(axis, out))
            part.entity.setOrientation(simd_quatf(angle: angle, axis: hinge) * part.rest, relativeTo: content)
        }
    }

    private func setMood(_ new: Mood) {
        guard new != mood else { return }
        mood = new
        for glow in glows {
            let color = switch new {
            case .calm: isElite ? SpriteAtlas.Tint.gold.color : glow.color
            case .alarmed: SpriteAtlas.Tint.red.color
            case .struck: UIColor.white
            case .frozen: SpriteAtlas.Tint.blue.color
            }
            Self.recolor(glow.entity, UnlitMaterial(color: color))
        }
    }

    private static func recolor(_ entity: Entity, _ material: UnlitMaterial) {
        if let count = entity.components[ModelComponent.self]?.materials.count {
            entity.components[ModelComponent.self]?.materials = Array(repeating: material, count: max(1, count))
        }
        entity.children.forEach { recolor($0, material) }
    }

    private func updateExtras(_ monster: Monster, _ context: Context, scale: Float) {
        // A soft shadow ties it to the real floor.
        let height = max(0, position.y - context.floor)
        shadow.position = [0, context.floor - position.y + 0.012, 0]
        shadow.scale = SIMD3(repeating: Float(monster.radius) * 3.6 * scale)
        shadow.components.set(OpacityComponent(opacity: max(0.15, 0.75 - height * 0.3)))

        let showsBar = !kind.isBoss && monster.fraction < 0.995 && monster.activity != .arriving
        barBack.isEnabled = showsBar
        barFill.isEnabled = showsBar
        if showsBar {
            let right = context.camera.rotation.act([1, 0, 0]), back = context.camera.rotation.act([0, 0, 1])
            let center = position + [0, Float(monster.radius) * 1.25 + 0.08, 0], fill = Float(monster.fraction)
            barBack.setPosition(center, relativeTo: nil)
            barBack.setOrientation(context.camera.rotation, relativeTo: nil)
            barFill.setPosition(center + back * 0.004 - right * (0.125 * (1 - fill)), relativeTo: nil)
            barFill.setOrientation(context.camera.rotation, relativeTo: nil)
            barFill.scale.x = max(0.01, fill)
        }
        if let shield {
            shield.isEnabled = context.isBossShielded
            shield.scale = SIMD3(repeating: 1 + sin(context.time * 3) * 0.03 + punch * 0.06)
        }
    }

    /// Bosses shake themselves apart.
    func tremble(_ strength: Float) {
        content.position = SIMD3<Float>.random(in: -1...1) * 0.03 * strength
        setMood(Int(strength * 30).isMultiple(of: 2) ? .struck : .alarmed)
        barBack.isEnabled = false
        shield?.isEnabled = false
    }
}
