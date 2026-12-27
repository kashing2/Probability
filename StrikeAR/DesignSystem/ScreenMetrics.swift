import Observation
import StrikeCore
import SwiftUI

/// Current screen layout. Views that call `ui(_:)` redraw when it changes.
@Observable
final class ScreenMetrics {
    static let shared = ScreenMetrics()
    private(set) var layout = ScreenLayout(width: 932, height: 430)

    func update(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let new = ScreenLayout(width: size.width, height: size.height)
        if new != layout { layout = new }
    }
}

/// Converts a length designed for a large iPhone to this screen.
func ui(_ points: CGFloat) -> CGFloat { points * ScreenMetrics.shared.layout.scale }
