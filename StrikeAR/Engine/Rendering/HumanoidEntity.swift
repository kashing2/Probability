import RealityKit
import StrikeCore
import UIKit

/// A person or an infected with a skeleton. The rules move it; `HumanoidAnimator` decides what every joint does.
@MainActor
final class HumanoidEntity {
    let root = Entity()
    private let content: Entity
    private var body: ModelEntity?
    private var animator: HumanoidAnimator?
    /// Joint of the model at each index of `jointTransforms`.
    private var joints: [HumanoidJoint?] = []
    private let hands = Entity()
    private var shown: HumanoidPose?
    /// Where the current blend started and how far it has come.
    private var blend: (from: HumanoidPose, age: Double, length: Double)?
    private var lastActivity: Foe.Activity?
    private static let blendTime = 0.16

    // MARK: Loading

    private static var templates: [String: Entity] = [:]

    /// File name without ending.
    static func load(_ names: Set<String>) async {
        for name in names.sorted() where templates[name] == nil {
            guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else { continue }
            templates[name] = try? await Entity(contentsOf: url)
        }
    }

    static func unload() { templates.removeAll() }

    init(model: String) {
        content = Self.templates[model]?.clone(recursive: true) ?? Self.standIn()
        root.addChild(content)
        root.addChild(hands)
        guard let body = Self.skinned(in: content) else { return }
        // A body on the floor reaches far out of the space it stood in.
        body.model?.boundsMargin = 1.4
        let names = body.jointNames.map { $0.split(separator: "/").last.map(String.init) ?? $0 }
        joints = names.map { name in HumanoidJoint.allCases.first { $0.name == name } }
        var local = [Vec3](repeating: Vec3(.nan, 0, 0), count: HumanoidJoint.allCases.count)
        for (index, joint) in joints.enumerated() where index < body.jointTransforms.count {
            if let joint { local[joint.rawValue] = Vec3(body.jointTransforms[index].translation) }
        }
        // Parents come before their children.
        var rest = local
        for joint in HumanoidJoint.allCases { if let parent = joint.parent { rest[joint.rawValue] = rest[parent.rawValue] + local[joint.rawValue] } }
        guard let rig = HumanoidRig(rest: rest) else { return }
        self.body = body
        animator = HumanoidAnimator(rig: rig)
    }

    /// False when the model is missing or has another skeleton. It then slides along without moving its limbs.
    var isAnimated: Bool { animator != nil }

    private static func skinned(in entity: Entity) -> ModelEntity? {
        if let model = entity as? ModelEntity, !model.jointNames.isEmpty { return model }
        for child in entity.children { if let found = skinned(in: child) { return found } }
        return nil
    }

    /// Shape used only if a model is missing.
    private static func standIn() -> Entity {
        let holder = Entity(), dark = SimpleMaterial(color: UIColor(white: 0.12, alpha: 1), roughness: 0.7, isMetallic: false)
        let trunk = ModelEntity(mesh: .generateBox(size: [0.42, 1.35, 0.24], cornerRadius: 0.1), materials: [dark])
        trunk.position.y = 0.72
        let head = ModelEntity(mesh: .generateSphere(radius: 0.12), materials: [dark])
        head.position.y = 1.55
        holder.addChild(trunk)
        holder.addChild(head)
        return holder
    }

    /// Puts something into its hands. It follows the pose from then on.
    func hold(_ weapon: Entity) {
        hands.children.removeAll()
        hands.addChild(weapon)
    }

    // MARK: Moving

    func update(_ input: HumanoidAnimator.Input, dt: Double) {
        guard let animator else { return }
        let changes = lastActivity != nil && lastActivity != input.activity
        lastActivity = input.activity
        apply(animator.pose(input), startsBlend: changes, dt: dt)
    }

    /// On the ground, waiting for help.
    func updateDowned(time: TimeInterval, dt: Double) {
        guard let animator else { return }
        apply(animator.downed(time), startsBlend: lastActivity != .stunned, dt: dt)
        lastActivity = .stunned
    }

    /// Whatever comes next starts from the pose that is on the screen now.
    func ease(over length: Double) {
        if let shown { blend = (shown, 0, length) }
    }

    private func apply(_ target: HumanoidPose, startsBlend: Bool, dt: Double) {
        if startsBlend { ease(over: Self.blendTime) }
        var pose = target
        if var running = blend {
            running.age += dt
            let t = running.age / running.length
            pose = running.from.blended(to: target, Ease.smooth(t, 0, 1))
            blend = t < 1 ? running : nil
        }
        shown = pose
        guard let body, let rig = animator?.rig else { return }
        var transforms = body.jointTransforms
        for (index, joint) in joints.enumerated() where index < transforms.count {
            guard let joint else { continue }
            let offset: Vec3 = joint == .pelvis ? pose.pelvis : rig.offset(joint)
            transforms[index] = Transform(scale: SIMD3<Float>(1, 1, 1), rotation: simd_quatf(pose[joint]), translation: SIMD3<Float>(offset))
        }
        body.jointTransforms = transforms
        hands.isEnabled = pose.weapon != nil
        if let weapon = pose.weapon {
            hands.position = SIMD3(weapon.position)
            hands.orientation = simd_quatf(weapon.turn)
        }
    }
}

extension simd_quatf {
    init(_ q: Quat) {
        let x = Float(q.x), y = Float(q.y), z = Float(q.z), w = Float(q.w)
        self.init(ix: x, iy: y, iz: z, r: w)
    }
}

/// Weapons in other hands than the player's.
@MainActor
enum WeaponProp {
    private static var templates: [WeaponID: Entity] = [:]

    static func load(_ ids: Set<WeaponID>) async {
        for id in ids where templates[id] == nil {
            guard let url = Bundle.main.url(forResource: id.rawValue, withExtension: "usdz") else { continue }
            templates[id] = try? await Entity(contentsOf: url)
        }
    }

    static func make(_ id: WeaponID) -> Entity { templates[id]?.clone(recursive: true) ?? FallbackWeapon.make(id) }

    static func unload() { templates.removeAll() }
}
