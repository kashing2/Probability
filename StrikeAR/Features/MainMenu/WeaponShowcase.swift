import Combine
import RealityKit
import StrikeCore
import SwiftUI

/// Interactive weapon display in the armory: drag to rotate, drifts slowly when left alone.
struct WeaponShowcase: UIViewRepresentable {
    let weapon: WeaponID
    var fitting = Fitting()
    var finish = WeaponFinish.standard
    var reducedMotion = false
    /// Called once a weapon has been on the screen for a few frames. The first one can take a while to load.
    var onShown: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView { context.coordinator.makeView() }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.onShown = onShown
        context.coordinator.show(weapon, fitting: fitting, finish: finish, reducedMotion: reducedMotion)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor
    final class Coordinator: NSObject {
        private var view: ARView?
        private let pivot = Entity()
        private var current: WeaponID?
        private var models: [WeaponID: WeaponModel] = [:]
        private var subscription: (any Cancellable)?
        private var yaw: Float = 0.9
        private var pitch: Float = 0.08
        private var spin: Float = 0
        private var clock: Float = 0
        private var isDragging = false
        private var reducedMotion = false
        /// 1 right after something changed, settling to 0.
        private var reveal = DampedSpring(stiffness: 120, damping: 14)
        private var size: Float = 1
        var onShown: () -> Void = {}
        private var framesShown = 0

        func makeView() -> ARView {
            #if targetEnvironment(simulator)
            let view = ARView(frame: .zero)
            #else
            let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
            #endif
            view.environment.lighting.intensityExponent = 1.5
            view.environment.background = .color(UIColor(red: 0.035, green: 0.043, blue: 0.055, alpha: 1))
            let world = AnchorEntity(world: SIMD3<Float>.zero)
            let center: SIMD3<Float> = [0, 1.3, 0]
            world.addChild(ArmorySet.makeRoom())
            ArmorySet.makeLights(target: center).forEach { world.addChild($0) }
            pivot.position = center
            world.addChild(pivot)
            let camera = PerspectiveCamera()
            // Horizontal, so the weapon fits between the side panels on every screen shape.
            camera.camera.fieldOfViewOrientation = .horizontal
            camera.camera.fieldOfViewInDegrees = 67
            camera.look(at: center + [0, -0.03, 0], from: center + [0, 0.05, 1.25], relativeTo: nil)
            world.addChild(camera)
            view.scene.addAnchor(world)
            view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
            subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
                self?.update(dt: Float(event.deltaTime))
            }
            Task { [weak view] in
                if let environment = await ArmorySet.makeEnvironment() { view?.environment.lighting.resource = environment }
            }
            self.view = view
            return view
        }

        private var look = (fitting: Fitting(), finish: WeaponFinish.standard)

        func show(_ weapon: WeaponID, fitting: Fitting, finish: WeaponFinish, reducedMotion: Bool) {
            self.reducedMotion = reducedMotion
            if weapon == current, look.fitting != fitting || look.finish != finish {
                models[weapon]?.dress(fitting, finish: finish)
                // A short nudge shows that the new part has clicked on.
                if !reducedMotion { reveal.velocity += 1.6 }
            }
            look = (fitting, finish)
            guard weapon != current else { return }
            current = weapon
            Task {
                let model: WeaponModel
                if let cached = models[weapon] { model = cached } else { model = await WeaponModel.load(weapon) }
                // Browsing the whole armory must not keep every texture in memory.
                if models.count > 3 { models = models.filter { $0.key == current } }
                models[weapon] = model
                // The selection may have changed while loading.
                guard current == weapon else { return }
                pivot.children.removeAll()
                model.dress(look.fitting, finish: look.finish)
                let bounds = model.root.visualBounds(relativeTo: model.root)
                model.root.position = -bounds.center
                pivot.addChild(model.root)
                size = min(1.6, 0.5 / max(0.1, bounds.extents.z))
                pivot.scale = SIMD3(repeating: size)
                if !reducedMotion { reveal.value = 1 }
            }
        }

        func stop() {
            subscription?.cancel()
            subscription = nil
        }

        private func update(dt: Float) {
            clock += dt
            if framesShown < 10, !pivot.children.isEmpty {
                framesShown += 1
                if framesShown == 10 { onShown() }
            }
            if !isDragging {
                spin *= exp(-3 * dt)
                yaw += (spin + (reducedMotion ? 0 : 0.12)) * dt
                pitch += (0.08 - pitch) * min(1, dt * 1.5)
            }
            reveal.step(Double(dt))
            let turn = Float(reveal.value)
            pivot.scale = SIMD3(repeating: size * (1 - 0.22 * turn))
            pivot.orientation = simd_quatf(angle: pitch, axis: [1, 0, 0]) * simd_quatf(angle: yaw - 1.1 * turn, axis: [0, 1, 0])
            if !reducedMotion { pivot.position.y = 1.3 + sin(clock * 0.8) * 0.006 }
        }

        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            let move = gesture.translation(in: gesture.view), velocity = gesture.velocity(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            yaw += Float(move.x) * 0.008
            pitch = min(0.9, max(-0.9, pitch + Float(move.y) * 0.006))
            isDragging = gesture.state == .began || gesture.state == .changed
            if gesture.state == .ended { spin = Float(velocity.x) * 0.008 }
        }
    }
}
