import RealityKit
import SwiftUI

/// Hosts the scene's `ARView`. Dragging looks around in the Simulator.
struct SceneView: UIViewRepresentable {
    let scene: GameScene

    func makeUIView(context: Context) -> ARView {
        if scene.isSimulatedWorld {
            let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:)))
            scene.view.addGestureRecognizer(pan)
        }
        return scene.view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}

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
