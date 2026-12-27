import RealityKit
import StrikeCore
import UIKit

/// A loaded first-person weapon with its animated parts.
@MainActor
final class WeaponModel {
    /// Origin on the sight line, -Z forward.
    let root = Entity()
    let isFallback: Bool
    private let magazine: Entity?
    private let bolt: Entity?
    private let magazineRest: SIMD3<Float>
    private let boltRest: SIMD3<Float>
    let muzzlePosition: SIMD3<Float>
    /// Casings leave beside the bolt.
    let ejectionPort: SIMD3<Float>

    private init(content: Entity, isFallback: Bool) {
        self.isFallback = isFallback
        root.addChild(content)
        magazine = content.findEntity(named: "Magazine")
        bolt = content.findEntity(named: "Bolt")
        magazineRest = magazine?.position(relativeTo: root) ?? .zero
        boltRest = bolt?.position(relativeTo: root) ?? .zero
        // The parts' own origins are all at the eye point, so use where the bolt is drawn.
        let port = bolt?.visualBounds(relativeTo: root).center ?? [0, -0.05, -0.05]
        ejectionPort = [0.022, port.y, port.z]
        muzzlePosition = content.findEntity(named: "Muzzle")?.position(relativeTo: root) ?? [0, -0.05, -0.4]
    }

    /// Loads the textured USDZ, or builds a simpler procedural model when it is unavailable.
    static func load(_ weapon: WeaponID) async -> WeaponModel {
        if let url = Bundle.main.url(forResource: weapon.rawValue, withExtension: "usdz"),
           let entity = try? await Entity(contentsOf: url) {
            return WeaponModel(content: entity, isFallback: false)
        }
        return WeaponModel(content: FallbackWeapon.make(weapon), isFallback: true)
    }

    func apply(_ pose: ViewModelPose) {
        root.position = SIMD3(Float(pose.position.x), Float(pose.position.y), Float(pose.position.z))
        root.orientation = simd_quatf(angle: Float(pose.yaw), axis: [0, 1, 0])
            * simd_quatf(angle: Float(pose.pitch), axis: [1, 0, 0])
            * simd_quatf(angle: Float(pose.roll), axis: [0, 0, 1])
        applyParts(pose)
    }

    func applyParts(_ pose: ViewModelPose) {
        let drop = Float(pose.magazineDrop)
        magazine?.setPosition(magazineRest + SIMD3(0, -0.20, 0.03) * drop, relativeTo: root)
        magazine?.isEnabled = pose.isMagazineVisible
        bolt?.setPosition(boltRest + SIMD3(0, 0, 0.028) * Float(pose.boltTravel), relativeTo: root)
    }
}

/// Untextured multi-part stand-in, used only if a USDZ fails to load.
@MainActor
enum FallbackWeapon {
    private struct Piece {
        var part = "Body"
        var size: SIMD3<Float>
        var at: SIMD3<Float>
        var tilt: Float = 0
        var isAccent = false
        var isTube = false
    }

    static func make(_ weapon: WeaponID) -> Entity {
        // Overall proportions per weapon: body length, barrel length, height below the sight line.
        let (body, barrel, drop): (Float, Float, Float) = switch weapon {
        case .vx4: (0.26, 0.24, 0.036)
        case .k9: (0.24, 0.10, 0.034)
        case .raptor: (0.30, 0.40, 0.052)
        case .triad: (0.40, 0.13, 0.036)
        case .breach: (0.26, 0.27, 0.038)
        case .atlas: (0.32, 0.38, 0.040)
        case .lynx: (0.28, 0.36, 0.046)
        case .p12: (0.20, 0.02, 0.014)
        case .magnus: (0.25, 0.02, 0.016)
        case .wasp: (0.21, 0.06, 0.028)
        }
        let isPistol = weapon == .p12 || weapon == .magnus
        let top = -drop
        var pieces = [
            Piece(size: [0.038, 0.034, body], at: [0, top - 0.018, -0.02]),
            Piece(size: [0.032, 0.024, body * 0.75], at: [0, top - 0.045, 0]),
            Piece(size: [0.041, 0.004, body * 0.5], at: [0, top - 0.030, -0.02], isAccent: true),
            Piece(size: [0.024, 0.024, barrel], at: [0, top - 0.022, -0.02 - body / 2 - barrel / 2], isTube: true),
            Piece(size: [0.030, 0.090, 0.040], at: [0, top - 0.100, 0.065], tilt: 0.3),
            Piece(size: [0.014, 0.004, 0.055], at: [0, top - 0.088, 0.015]),
            Piece(part: "Magazine", size: [0.024, isPistol ? 0.02 : 0.11, 0.045],
                  at: [0, top - (isPistol ? 0.145 : 0.115), isPistol ? 0.085 : -0.045], tilt: isPistol ? 0 : -0.18),
            Piece(part: "Bolt", size: [0.052, 0.010, 0.018], at: [0, top - 0.018, -0.04])
        ]
        if !isPistol {
            pieces += [
                Piece(size: [0.030, 0.060, 0.120], at: [0, top - 0.045, 0.190]),
                Piece(size: [0.020, 0.005, body], at: [0, top + 0.002, -0.02]),
                Piece(size: [0.004, 0.036, 0.022], at: [0.016, top + 0.018, -0.03]),
                Piece(size: [0.004, 0.036, 0.022], at: [-0.016, top + 0.018, -0.03]),
                Piece(size: [0.036, 0.004, 0.022], at: [0, top + 0.038, -0.03])
            ]
        }
        let content = Entity()
        for name in ["Body", "Magazine", "Bolt"] {
            let part = Entity()
            part.name = name
            for piece in pieces where piece.part == name { part.addChild(model(piece)) }
            content.addChild(part)
        }
        let muzzle = Entity()
        muzzle.name = "Muzzle"
        muzzle.position = [0, top - 0.022, -0.02 - body / 2 - barrel]
        content.addChild(muzzle)
        return content
    }

    private static func model(_ piece: Piece) -> ModelEntity {
        let material = SimpleMaterial(color: piece.isAccent ? UIColor(red: 1, green: 0.71, blue: 0.28, alpha: 1) : UIColor(white: 0.09, alpha: 1),
                                      roughness: piece.isTube ? 0.3 : 0.55, isMetallic: !piece.isAccent)
        let entity: ModelEntity
        if piece.isTube {
            entity = ModelEntity(mesh: .generateCylinder(height: piece.size.z, radius: piece.size.x / 2), materials: [material])
            entity.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        } else {
            entity = ModelEntity(mesh: .generateBox(size: piece.size, cornerRadius: min(piece.size.x, piece.size.y, piece.size.z) * 0.2),
                                 materials: [material])
            entity.orientation = simd_quatf(angle: piece.tilt, axis: [1, 0, 0])
        }
        entity.position = piece.at
        return entity
    }
}
