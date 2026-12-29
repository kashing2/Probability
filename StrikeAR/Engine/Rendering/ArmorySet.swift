import RealityKit
import StrikeCore
import UIKit

/// Original industrial room used behind the menu weapon and as the Simulator's play space.
@MainActor
enum ArmorySet {
    private static let amber = UIColor(red: 1, green: 0.71, blue: 0.28, alpha: 1)

    /// Floor at y = 0, centred on the origin.
    static func makeRoom(size: Float = 9) -> Entity {
        let room = Entity()
        let half = size / 2
        room.addChild(box([size, 0.05, size], at: [0, -0.025, 0], white: 0.055, roughness: 0.35))
        for i in 0..<4 {
            let wall = Entity()
            wall.orientation = simd_quatf(angle: Float(i) * .pi / 2, axis: [0, 1, 0])
            wall.addChild(box([size, 3.2, 0.1], at: [0, 1.6, -half], white: 0.05, roughness: 0.7))
            var x = -half + 0.6
            while x < half {
                wall.addChild(box([1.02, 2.3, 0.05], at: [x, 1.35, -half + 0.07], white: 0.085, roughness: 0.45))
                wall.addChild(box([0.07, 3.1, 0.12], at: [x + 0.6, 1.55, -half + 0.09], white: 0.13, roughness: 0.35))
                x += 1.2
            }
            wall.addChild(strip([size * 0.8, 0.035, 0.03], at: [0, 2.75, -half + 0.13], color: UIColor(white: 0.92, alpha: 1)))
            wall.addChild(strip([size * 0.8, 0.018, 0.03], at: [0, 0.14, -half + 0.13], color: amber))
            room.addChild(wall)
        }
        return room
    }

    /// Made-up flat that stands in for a real one in the Simulator.
    static func makeFlat(_ map: SpaceMap) -> Entity {
        let flat = Entity()
        flat.addChild(box([26, 0.05, 26], at: [0, -0.025, 0], white: 0.34, roughness: 0.9, metallic: 0))
        for block in map.blocks() {
            let white: CGFloat = switch block.kind { case .door: 0.42; case .window: 0.85; case .table: 0.50; case .seat: 0.38; default: 0.62 }
            let at = SIMD3<Float>(block.position) + [0, Float(block.size.y) / 2, 0]
            flat.addChild(box(SIMD3(block.size), at: at, white: white, roughness: 0.9, metallic: 0))
        }
        for (from, intensity) in [([3, 6, 2], 1500), ([-4, 5, -3], 700)] as [(SIMD3<Float>, Float)] {
            let light = DirectionalLight()
            light.light.intensity = intensity
            light.look(at: .zero, from: from, relativeTo: nil)
            flat.addChild(light)
        }
        return flat
    }

    /// Key, rim and fill lights around a subject at `target`.
    static func makeLights(target: SIMD3<Float>) -> [Entity] {
        func spot(_ offset: SIMD3<Float>, _ color: UIColor, _ intensity: Float) -> Entity {
            let light = SpotLight()
            light.light.color = color
            light.light.intensity = intensity
            light.light.innerAngleInDegrees = 28
            light.light.outerAngleInDegrees = 62
            light.light.attenuationRadius = 9
            light.look(at: target, from: target + offset, relativeTo: nil)
            return light
        }
        return [spot([1.1, 1.5, 1.2], UIColor(red: 1, green: 0.88, blue: 0.72, alpha: 1), 26000),
                spot([-1.5, 0.9, -0.9], UIColor(red: 0.62, green: 0.78, blue: 1, alpha: 1), 20000),
                spot([-0.6, -0.4, 1.4], .white, 9000)]
    }

    /// Soft-box style reflections for metal, drawn as an equirectangular image.
    static func makeEnvironment() async -> EnvironmentResource? {
        guard let image = reflectionImage() else { return nil }
        return try? await EnvironmentResource(equirectangular: image)
    }

    private static func reflectionImage() -> CGImage? {
        let size = CGSize(width: 1024, height: 512)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
                UIColor(white: 0.30, alpha: 1).cgColor, UIColor(white: 0.10, alpha: 1).cgColor, UIColor(white: 0.03, alpha: 1).cgColor
            ] as CFArray, locations: [0, 0.5, 1])
            if let gradient {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            func panel(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: UIColor) {
                color.setFill()
                UIBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: 6).fill()
            }
            for i in 0..<4 { panel(CGFloat(i) * 256 + 40, 96, 176, 26, .white) }
            panel(120, 40, 260, 34, UIColor(white: 0.95, alpha: 1))
            panel(640, 36, 220, 40, UIColor(red: 1, green: 0.86, blue: 0.68, alpha: 1))
            panel(0, 330, 1024, 5, amber)
        }.cgImage
    }

    private static func box(_ size: SIMD3<Float>, at position: SIMD3<Float>, white: CGFloat, roughness: Float, metallic: Float = 0.4) -> ModelEntity {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: UIColor(white: white, alpha: 1))
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: 0.008), materials: [material])
        entity.position = position
        return entity
    }

    private static func strip(_ size: SIMD3<Float>, at position: SIMD3<Float>, color: UIColor) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateBox(size: size), materials: [UnlitMaterial(color: color)])
        entity.position = position
        return entity
    }
}
