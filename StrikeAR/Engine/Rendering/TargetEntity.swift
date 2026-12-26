import RealityKit
import StrikeCore
import UIKit

/// Floating paint target: a glossy ball inside two machined rings.
@MainActor
final class TargetEntity {
    let root = Entity()
    private let rings: [ModelEntity]
    private var age: Float = 0

    init(_ target: TrainingTarget) {
        let radius = Float(target.radius)
        let paint = ModelEntity(mesh: .generateSphere(radius: radius),
                                materials: [SimpleMaterial(color: UIColor(red: 1, green: 0.62, blue: 0.16, alpha: 1), roughness: 0.22, isMetallic: false)])
        let metal = SimpleMaterial(color: UIColor(white: 0.14, alpha: 1), roughness: 0.3, isMetallic: true)
        rings = (0..<2).map { _ in ModelEntity(mesh: .generateCylinder(height: radius * 0.16, radius: radius * 1.05), materials: [metal]) }
        rings[1].orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        root.addChild(paint)
        rings.forEach { root.addChild($0) }
        root.scale = .init(repeating: 0.01)
    }

    func update(position: Vec3, dt: Float) {
        age += dt
        root.position = SIMD3(Float(position.x), Float(position.y), Float(position.z))
        let grow = min(1, age / 0.22)
        root.scale = SIMD3(repeating: grow * (2 - grow))
        root.orientation = simd_quatf(angle: age * 0.7, axis: simd_normalize([0.3, 1, 0.1]))
    }
}
