import RealityKit
import UIKit

/// Soft light, rings and smoke, drawn once at launch and shared by all effects.
@MainActor
enum SpriteAtlas {
    enum Shape: CaseIterable { case glow, ring, smoke, star, shadow }

    enum Tint: CaseIterable {
        case hot, ember, blue, green, violet, red, gold, smoke, black

        var color: UIColor {
            switch self {
            case .hot: UIColor(red: 1, green: 0.88, blue: 0.62, alpha: 1)
            case .ember: UIColor(red: 1, green: 0.45, blue: 0.12, alpha: 1)
            case .blue: UIColor(red: 0.35, green: 0.75, blue: 1, alpha: 1)
            case .green: UIColor(red: 0.45, green: 1, blue: 0.25, alpha: 1)
            case .violet: UIColor(red: 0.68, green: 0.38, blue: 1, alpha: 1)
            case .red: UIColor(red: 1, green: 0.18, blue: 0.14, alpha: 1)
            case .gold: UIColor(red: 1, green: 0.78, blue: 0.22, alpha: 1)
            case .smoke: UIColor(white: 0.32, alpha: 1)
            case .black: .black
            }
        }
    }

    private struct Key: Hashable {
        var shape: Shape
        var tint: Tint
    }

    private static var materials: [Key: UnlitMaterial] = [:]
    private static var textures: [Shape: TextureResource] = [:]

    static func material(_ shape: Shape, _ tint: Tint) -> UnlitMaterial {
        let key = Key(shape: shape, tint: tint)
        if let known = materials[key] { return known }
        var material = UnlitMaterial(color: tint.color)
        if let texture = texture(shape) { material.color = .init(tint: tint.color, texture: .init(texture)) }
        material.blending = .transparent(opacity: .init(floatLiteral: 1))
        // Otherwise the clear corners of one picture cut into those behind it.
        material.writesDepth = false
        materials[key] = material
        return material
    }

    /// See-through colour without a picture.
    static func film(_ tint: Tint, opacity: Float) -> UnlitMaterial {
        var material = UnlitMaterial(color: tint.color)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        material.writesDepth = false
        return material
    }

    private static func texture(_ shape: Shape) -> TextureResource? {
        if let known = textures[shape] { return known }
        guard let image = image(shape), let texture = try? TextureResource.generate(from: image, options: .init(semantic: .color)) else { return nil }
        textures[shape] = texture
        return texture
    }

    static func image(_ shape: Shape) -> CGImage? {
        let side: CGFloat = 128, middle = CGPoint(x: side / 2, y: side / 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        func gradient(_ stops: [(at: CGFloat, alpha: CGFloat)], _ context: CGContext, center: CGPoint = middle, radius: CGFloat = side / 2) {
            let colors = stops.map { UIColor(white: 1, alpha: $0.alpha).cgColor }
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: stops.map(\.at)) else { return }
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { renderer in
            let context = renderer.cgContext
            switch shape {
            case .glow: gradient([(0, 1), (0.18, 0.85), (0.45, 0.28), (1, 0)], context)
            case .shadow: gradient([(0, 0.75), (0.5, 0.4), (1, 0)], context)
            case .ring: gradient([(0, 0), (0.62, 0), (0.80, 0.35), (0.90, 1), (0.95, 0.4), (1, 0)], context)
            case .smoke:
                // Overlapping puffs at fixed places, so every launch looks the same.
                for i in 0..<9 {
                    let angle = CGFloat(i) * 2.4, away = CGFloat(i) * 3.4
                    gradient([(0, 0.26), (0.6, 0.14), (1, 0)], context, center: CGPoint(x: middle.x + cos(angle) * away, y: middle.y + sin(angle) * away), radius: 32)
                }
            case .star:
                gradient([(0, 1), (0.2, 0.75), (0.5, 0.16), (1, 0)], context)
                UIColor(white: 1, alpha: 0.9).setFill()
                for i in 0..<8 {
                    let angle = CGFloat(i) * .pi / 4, length = side * (i.isMultiple(of: 2) ? 0.48 : 0.30), half: CGFloat = 0.10
                    context.move(to: CGPoint(x: middle.x + cos(angle) * length, y: middle.y + sin(angle) * length))
                    context.addLine(to: CGPoint(x: middle.x + cos(angle + half * 5) * 9, y: middle.y + sin(angle + half * 5) * 9))
                    context.addLine(to: CGPoint(x: middle.x + cos(angle - half * 5) * 9, y: middle.y + sin(angle - half * 5) * 9))
                    context.closePath()
                    context.fillPath()
                }
            }
        }.cgImage
    }
}
