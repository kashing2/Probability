import RealityKit
import StrikeCore
import UIKit

/// Soft light, rings, fire and smoke, drawn once at launch and shared by all effects.
@MainActor
enum SpriteAtlas {
    enum Tint: CaseIterable {
        case hot, ember, blue, green, violet, red, gold, smoke, fog, black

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
            case .fog: UIColor(white: 0.66, alpha: 1)
            case .black: .black
            }
        }
    }

    private struct Key: Hashable {
        var shape: SpriteShape
        var tint: Tint
    }

    private static var materials: [Key: UnlitMaterial] = [:]
    private static var textures: [SpriteShape: TextureResource] = [:]

    static func material(_ shape: SpriteShape, _ tint: Tint) -> UnlitMaterial {
        let key = Key(shape: shape, tint: tint)
        if let known = materials[key] { return known }
        var material = film(tint, opacity: 1)
        if let texture = texture(shape) { material.color = .init(tint: tint.color, texture: .init(texture)) }
        materials[key] = material
        return material
    }

    /// Draws everything ahead of time, so the first explosion does not stall.
    static func prepare() { for shape in SpriteShape.allCases { _ = texture(shape) } }

    /// See-through colour without a picture.
    static func film(_ tint: Tint, opacity: Float) -> UnlitMaterial {
        var material = UnlitMaterial(color: tint.color)
        material.blending = .transparent(opacity: .init(floatLiteral: opacity))
        // Otherwise the clear corners of one picture cut into those behind it.
        material.writesDepth = false
        // Seen from behind as well: beams and streaks turn in any direction.
        material.faceCulling = .none
        return material
    }

    private static func texture(_ shape: SpriteShape) -> TextureResource? {
        if let known = textures[shape] { return known }
        guard let image = image(shape), let texture = try? TextureResource.generate(from: image, options: .init(semantic: .color)) else { return nil }
        textures[shape] = texture
        return texture
    }

    /// White, with the shape as opacity.
    static func image(_ shape: SpriteShape) -> CGImage? {
        let side = 128
        var pixels = [UInt8]()
        pixels.reserveCapacity(side * side * 4)
        for row in 0..<side {
            for column in 0..<side {
                let x = (Double(column) + 0.5) / Double(side) * 2 - 1, y = 1 - (Double(row) + 0.5) / Double(side) * 2
                // Colours are multiplied with the opacity already.
                let value = UInt8(shape.opacity(x: x, y: y) * 255)
                pixels += [value, value, value, value]
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: true, intent: .defaultIntent)
    }
}
