import Foundation

/// How the interface is rotated relative to the camera sensor.
public enum CameraOrientation: String, Codable, Sendable {
    /// Interface landscape-right: the ARKit image is already upright.
    case sensorNative
    /// Interface landscape-left: the ARKit image is upside down on screen.
    case rotated180
}

/// Converts between the four coordinate spaces used by the game.
///
/// - **Vision**: normalized 0...1, origin bottom-left, of the upright image.
/// - **Tracking**: origin top-left, both axes divided by image *height*, so x runs
///   0...aspect and y runs 0...1. Distances are isotropic; all gameplay maths uses it.
/// - **Screen**: points, origin top-left, of the full-screen aspect-fill camera view.
/// - **Sensor**: normalized 0...1, origin top-left, of the raw pixel/depth buffer.
public struct CoordinateMapper: Equatable, Sendable {
    public let imageSize: CGSize
    public let viewSize: CGSize
    public let orientation: CameraOrientation

    public init(imageSize: CGSize, viewSize: CGSize, orientation: CameraOrientation) {
        self.imageSize = imageSize
        self.viewSize = viewSize
        self.orientation = orientation
    }

    public var aspect: Double {
        imageSize.height > 0 ? Double(imageSize.width / imageSize.height) : 1
    }

    /// Points on screen per tracking unit.
    public var screenScale: Double {
        guard imageSize.width > 0, imageSize.height > 0 else { return 1 }
        let fill = max(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        return Double(fill * imageSize.height)
    }

    private var screenOffset: CGPoint {
        CGPoint(x: (Double(viewSize.width) - aspect * screenScale) / 2,
                y: (Double(viewSize.height) - screenScale) / 2)
    }

    public func tracking(fromVision p: CGPoint) -> CGPoint {
        CGPoint(x: Double(p.x) * aspect, y: 1 - Double(p.y))
    }

    /// Vision rectangles have their origin at the bottom-left corner.
    public func tracking(fromVision r: CGRect) -> CGRect {
        CGRect(x: Double(r.minX) * aspect, y: 1 - Double(r.maxY),
               width: Double(r.width) * aspect, height: Double(r.height))
    }

    public func screen(fromTracking p: CGPoint) -> CGPoint {
        CGPoint(x: Double(p.x) * screenScale + Double(screenOffset.x),
                y: Double(p.y) * screenScale + Double(screenOffset.y))
    }

    public func screen(fromTracking r: CGRect) -> CGRect {
        let origin = screen(fromTracking: r.origin)
        return CGRect(x: Double(origin.x), y: Double(origin.y),
                      width: Double(r.width) * screenScale, height: Double(r.height) * screenScale)
    }

    public func tracking(fromScreen p: CGPoint) -> CGPoint {
        CGPoint(x: (Double(p.x) - Double(screenOffset.x)) / screenScale,
                y: (Double(p.y) - Double(screenOffset.y)) / screenScale)
    }

    public func sensor(fromTracking p: CGPoint) -> CGPoint {
        let upright = CGPoint(x: Double(p.x) / aspect, y: Double(p.y))
        switch orientation {
        case .sensorNative: return upright
        case .rotated180: return CGPoint(x: 1 - upright.x, y: 1 - upright.y)
        }
    }
}
