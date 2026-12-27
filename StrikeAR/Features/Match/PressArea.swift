import SwiftUI
import UIKit

/// Reports a finger the moment it lands and until it lifts.
///
/// SwiftUI gestures have to win against other gestures first, and may only report a short tap once it is
/// over. Touches delivered to a plain view have no such delay.
struct PressArea: UIViewRepresentable {
    let label: String
    let onPress: () -> Void
    let onRelease: () -> Void

    func makeUIView(context: Context) -> PressView {
        let view = PressView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = true
        view.accessibilityLabel = label
        view.accessibilityIdentifier = label.uppercased()
        view.accessibilityTraits = .button
        return view
    }

    func updateUIView(_ view: PressView, context: Context) {
        view.onPress = onPress
        view.onRelease = onRelease
    }

    static func dismantleUIView(_ view: PressView, coordinator: ()) { view.release() }
}

final class PressView: UIView {
    var onPress: (() -> Void)?
    var onRelease: (() -> Void)?
    /// Later fingers on the same button are ignored.
    private var finger: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard finger == nil else { return }
        finger = touches.first
        onPress?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { lift(touches) }

    /// The button can disappear under the finger, for example when the player is eliminated.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { release() }
    }

    override func accessibilityActivate() -> Bool {
        onPress?()
        onRelease?()
        return true
    }

    func release() {
        guard finger != nil else { return }
        finger = nil
        onRelease?()
    }

    private func lift(_ touches: Set<UITouch>) {
        if let finger, touches.contains(finger) { release() }
    }
}
