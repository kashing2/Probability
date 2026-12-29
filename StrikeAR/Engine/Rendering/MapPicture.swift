import CoreGraphics
import Foundation
import StrikeCore

/// Draws a floor plan from above: one pixel per square, -Z at the top.
enum MapPicture {
    enum Style {
        /// On the radar.
        case radar
        /// On the real floor, while scanning.
        case scan
    }

    private typealias Pixel = (r: UInt8, g: UInt8, b: UInt8, a: UInt8)

    static func draw(_ map: SpaceMap, fog: FogOfWar?, style: Style) -> CGImage? {
        guard !map.isEmpty else { return nil }
        let width = map.width, height = map.depth
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        map.forEachKnown { cell, ground, kind in
            let isSeen = fog?.isSeen(map.center(of: cell)) ?? true
            var color = color(ground, kind, style)
            // Unexplored parts are only hinted at, because the scan itself has seen them.
            if !isSeen { color.a = UInt8(Double(color.a) * 0.22) }
            let i = ((cell.z - map.origin.z) * width + cell.x - map.origin.x) * 4
            guard i >= 0, i + 3 < pixels.count else { return }
            let a = Int(color.a)
            pixels[i] = UInt8(Int(color.r) * a / 255)
            pixels[i + 1] = UInt8(Int(color.g) * a / 255)
            pixels[i + 2] = UInt8(Int(color.b) * a / 255)
            pixels[i + 3] = color.a
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                       shouldInterpolate: false, intent: .defaultIntent)
    }

    private static func color(_ ground: SpaceMap.Ground, _ kind: SurfaceKind, _ style: Style) -> Pixel {
        switch kind {
        case .door: return (109, 219, 150, 255)
        case .window: return (86, 172, 255, 255)
        default: break
        }
        switch ground {
        case .blocked(let height) where height >= SpaceMap.wallHeight: return (242, 243, 245, 235)
        // Furniture to hide behind.
        case .blocked: return style == .scan ? (255, 120, 40, 210) : (190, 120, 50, 235)
        case .free: return style == .scan ? (255, 181, 71, 46) : (70, 80, 92, 150)
        default: return (0, 0, 0, 0)
        }
    }

    /// Corner of the picture with the smallest x and z, in metres.
    static func corner(of map: SpaceMap) -> (x: Double, z: Double) {
        let first = map.center(of: map.origin)
        return (first.x - SpaceMap.cellSize / 2, first.z - SpaceMap.cellSize / 2)
    }
}
