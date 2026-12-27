import RealityKit
import SwiftUI

/// Hosts the scene's `ARView`. Dragging looks around in the Simulator.
struct SceneView: UIViewRepresentable {
    let scene: GameScene

    /// A room's `ARView` outlives this view. In a container, a screen that is still leaving
    /// cannot take the picture away from the next one.
    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        scene.view.frame = container.bounds
        scene.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(scene.view)
        if scene.isSimulatedWorld {
            container.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:))))
        }
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(scene: scene) }

    @MainActor
    final class Coordinator: NSObject {
        private let scene: GameScene
        init(scene: GameScene) { self.scene = scene }

        @objc func pan(_ gesture: UIPanGestureRecognizer) {
            let move = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            scene.look(deltaX: Double(move.x), deltaY: Double(move.y))
        }
    }
}
