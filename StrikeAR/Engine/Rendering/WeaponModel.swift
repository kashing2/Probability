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
    /// The factory sight, which makes room for a bought one.
    private let sight: Entity?
    /// Tube of a scope in front of the eyepiece. It would stand in the way of the magnified picture.
    private let optic: Entity?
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
        sight = content.findEntity(named: "Sight")
        optic = content.findEntity(named: "Optic")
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

    // MARK: Looks

    private var worn: (fitting: Fitting, finish: WeaponFinish) = (Fitting(), .standard)
    private var pieces: [Entity] = []
    private var factoryPaint: [(entity: Entity, materials: [any RealityKit.Material])] = []

    /// Shows the attachments and the paint. Cheap when nothing changed.
    func dress(_ fitting: Fitting, finish: WeaponFinish) {
        if fitting != worn.fitting {
            pieces.forEach { $0.removeFromParent() }
            pieces = fitting.attachments.map { id in
                let piece = AttachmentPiece.make(id, muzzle: muzzlePosition, port: ejectionPort, hasOptic: optic != nil)
                if id.slot == .magazine, let magazine {
                    // Moves with the magazine while reloading.
                    let bounds = magazine.visualBounds(relativeTo: root)
                    piece.position = [bounds.center.x, bounds.min.y, bounds.center.z]
                    root.addChild(piece)
                    magazine.addChild(piece, preservingWorldTransform: true)
                } else {
                    root.addChild(piece)
                }
                return piece
            }
        }
        sight?.isEnabled = fitting[.sight] == nil
        if finish != worn.finish, let body = root.findEntity(named: "Body") {
            if factoryPaint.isEmpty { factoryPaint = Self.painted(body) }
            for part in factoryPaint {
                part.entity.components[ModelComponent.self]?.materials = part.materials.map { Self.paint($0, finish) }
            }
        }
        worn = (fitting, finish)
    }

    private static func painted(_ entity: Entity) -> [(entity: Entity, materials: [any RealityKit.Material])] {
        let own = entity.components[ModelComponent.self].map { [(entity: entity, materials: $0.materials)] } ?? []
        return own + entity.children.flatMap { painted($0) }
    }

    /// Keeps the fine surface detail and replaces the colour.
    private static func paint(_ material: any RealityKit.Material, _ finish: WeaponFinish) -> any RealityKit.Material {
        guard var new = material as? PhysicallyBasedMaterial else { return material }
        let (color, roughness, metallic): (UIColor, Float, Float) = switch finish {
        case .standard: (.white, 0, 0)
        case .arctic: (UIColor(red: 0.80, green: 0.86, blue: 0.90, alpha: 1), 0.45, 0)
        case .crimson: (UIColor(red: 0.42, green: 0.03, blue: 0.05, alpha: 1), 0.32, 0.3)
        case .midnight: (UIColor(red: 0.05, green: 0.09, blue: 0.26, alpha: 1), 0.25, 0.6)
        case .gold: (UIColor(red: 0.95, green: 0.66, blue: 0.22, alpha: 1), 0.24, 1)
        }
        guard finish != .standard else { return material }
        new.baseColor = .init(tint: color)
        new.roughness = .init(floatLiteral: roughness)
        new.metallic = .init(floatLiteral: metallic)
        return new
    }

    func apply(_ pose: ViewModelPose) {
        root.position = SIMD3(Float(pose.position.x), Float(pose.position.y), Float(pose.position.z))
        root.orientation = simd_quatf(angle: Float(pose.yaw), axis: [0, 1, 0])
            * simd_quatf(angle: Float(pose.pitch), axis: [1, 0, 0])
            * simd_quatf(angle: Float(pose.roll), axis: [0, 0, 1])
        applyParts(pose)
    }

    func applyParts(_ pose: ViewModelPose) {
        optic?.isEnabled = pose.aim < ScopeLens.startsAt
        let drop = Float(pose.magazineDrop)
        magazine?.setPosition(magazineRest + SIMD3(0, -0.20, 0.03) * drop, relativeTo: root)
        magazine?.isEnabled = pose.isMagazineVisible
        bolt?.setPosition(boltRest + SIMD3(0, 0, 0.028) * Float(pose.boltTravel), relativeTo: root)
    }
}

/// Simple shapes for bought parts, placed by the weapon's own muzzle and ejection port.
@MainActor
enum AttachmentPiece {
    static func make(_ id: AttachmentID, muzzle: SIMD3<Float>, port: SIMD3<Float>, hasOptic: Bool) -> Entity {
        let piece = Entity()
        piece.name = id.rawValue
        let isShort = muzzle.z > -0.22
        /// Lower front of the weapon.
        let front: SIMD3<Float> = [0, muzzle.y - (isShort ? 0.026 : 0.034), muzzle.z * (isShort ? 0.62 : 0.60)]
        switch id {
        case .compensator:
            piece.addChild(tube(0.017, 0.045, at: muzzle + [0, 0, -0.012]))
            for i in 0..<3 { piece.addChild(tube(0.0185, 0.004, at: muzzle + [0, 0, -0.024 + Float(i) * 0.012], accent: true)) }
        case .longBarrel:
            piece.addChild(tube(0.0095, 0.13, at: muzzle + [0, 0, -0.060]))
            piece.addChild(tube(0.0125, 0.02, at: muzzle + [0, 0, -0.122]))
        case .suppressor:
            piece.addChild(tube(0.019, 0.15, at: muzzle + [0, 0, -0.065]))
            piece.addChild(tube(0.0195, 0.005, at: muzzle + [0, 0, 0.004], accent: true))
        case .quickSight where hasOptic, .scope where hasOptic:
            // A dial on the scope that is already there.
            piece.addChild(column(0.0075, id == .scope ? 0.016 : 0.009, at: [0, 0.028, -0.032], accent: true))
        case .quickSight: frame(piece, half: 0.019, at: -0.06, thickness: 0.003)
        case .scope:
            // Hollow, to look through.
            for z: Float in [-0.135, -0.115, -0.03, -0.01] { hoop(piece, radius: 0.0222, at: z) }
            for x: Float in [-0.0215, 0.0215] { piece.addChild(box([0.005, 0.010, 0.13], at: [x, 0, -0.0725])) }
            piece.addChild(box([0.020, 0.006, 0.13], at: [0, -0.0235, -0.0725]))
        case .extendedMagazine:
            piece.addChild(box([0.026, 0.040, 0.050], at: [0, -0.012, 0]))
            piece.addChild(box([0.028, 0.005, 0.052], at: [0, -0.012, 0], accent: true))
        case .fastMagazine:
            piece.addChild(box([0.020, 0.008, 0.036], at: [0, -0.004, 0], accent: true))
            for z: Float in [-0.014, 0.014] { piece.addChild(box([0.006, 0.020, 0.005], at: [0, -0.014, z])) }
            piece.addChild(box([0.006, 0.005, 0.033], at: [0, -0.024, 0]))
        case .steadyGrip:
            piece.addChild(box([0.024, 0.010, 0.05], at: front))
            piece.addChild(column(0.0125, isShort ? 0.035 : 0.07, at: front + [0, isShort ? -0.022 : -0.040, 0]))
        case .lightGrip:
            piece.addChild(box([0.020, 0.008, 0.05], at: front))
            let slope = box([0.018, 0.010, isShort ? 0.04 : 0.065], at: front + [0, -0.016, 0.006], accent: true)
            slope.orientation = simd_quatf(angle: 0.55, axis: [1, 0, 0])
            piece.addChild(slope)
        case .rapidAction, .heavyAction:
            let isRapid = id == .rapidAction
            piece.addChild(box([0.006, 0.014, 0.045], at: port + [0.004, 0, 0.03], accent: isRapid))
            for i in 0..<(isRapid ? 3 : 1) { piece.addChild(box([0.008, isRapid ? 0.003 : 0.010, isRapid ? 0.006 : 0.03], at: port + [0.006, 0, 0.018 + Float(i) * 0.012], accent: !isRapid)) }
        }
        return piece
    }

    private static let steel = SimpleMaterial(color: UIColor(white: 0.10, alpha: 1), roughness: 0.38, isMetallic: true)
    private static let accent = SimpleMaterial(color: UIColor(red: 1, green: 0.62, blue: 0.18, alpha: 1), roughness: 0.4, isMetallic: false)

    private static func box(_ size: SIMD3<Float>, at: SIMD3<Float>, accent isAccent: Bool = false) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: min(size.x, size.y, size.z) * 0.25), materials: [isAccent ? accent : steel])
        entity.position = at
        return entity
    }

    private static func column(_ radius: Float, _ length: Float, at: SIMD3<Float>, accent isAccent: Bool = false) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateCylinder(height: length, radius: radius), materials: [isAccent ? accent : steel])
        entity.position = at
        return entity
    }

    private static func tube(_ radius: Float, _ length: Float, at: SIMD3<Float>, accent isAccent: Bool = false) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateCylinder(height: length, radius: radius), materials: [isAccent ? accent : steel])
        entity.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
        entity.position = at
        return entity
    }

    private static func frame(_ piece: Entity, half: Float, at z: Float, thickness: Float) {
        for side: Float in [-1, 1] {
            piece.addChild(box([thickness, half * 2, 0.012], at: [side * half, 0, z]))
            piece.addChild(box([half * 2 + thickness, thickness, 0.012], at: [0, side * half, z], accent: side > 0))
        }
    }

    private static func hoop(_ piece: Entity, radius: Float, at z: Float) {
        for i in 0..<32 {
            let angle = Float(i) / 32 * 2 * .pi
            let part = box([0.0045, radius * 0.22, 0.010], at: [cos(angle) * radius, sin(angle) * radius, z])
            part.orientation = simd_quatf(angle: angle, axis: [0, 0, 1])
            piece.addChild(part)
        }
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
