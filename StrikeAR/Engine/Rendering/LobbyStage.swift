import Combine
import RealityKit
import StrikeCore
import SwiftUI

/// Someone standing in the hangar.
struct LobbyMember: Equatable, Identifiable {
    let id: Int
    var weapon: WeaponID
    var fitting = Fitting()
    var finish = WeaponFinish.standard
    var accent: AccentColor
    var isReady = true
}

/// The hangar behind the menus, with the squad in it. Drag to turn yourself around.
struct LobbyStage: UIViewRepresentable {
    /// The player on this phone comes first.
    let members: [LobbyMember]
    var reducedMotion = false
    /// Called once somebody has been on the screen for a few frames. The first time takes a while to load.
    var onShown: () -> Void = {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView { context.coordinator.makeView() }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.onShown = onShown
        context.coordinator.reducedMotion = reducedMotion
        context.coordinator.show(members)
    }

    static func dismantleUIView(_ view: ARView, coordinator: Coordinator) { coordinator.stop() }

    /// One figure on the platform.
    @MainActor
    private final class Figure {
        let body: HumanoidEntity
        let ring: ModelEntity
        var member: LobbyMember
        var weapon: WeaponModel?
        var place: SIMD3<Float>
        var goal: SIMD3<Float>
        /// Half a turn looks at the camera.
        var yaw: Float = .pi
        var turn: Float = 0
        var stride = 0.0
        /// Weapon up, checking the sights.
        var isChecking = false
        var nextCheck: Double

        init(_ member: LobbyMember, at place: SIMD3<Float>, goal: SIMD3<Float>, clock: Double) {
            self.member = member
            self.place = place
            self.goal = goal
            nextCheck = clock + 4 + Double(member.id % 5) * 1.7
            body = HumanoidEntity(model: "operator")
            ring = ModelEntity(mesh: .generateCylinder(height: 0.004, radius: 0.40))
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var onShown: () -> Void = {}
        var reducedMotion = false
        private var view: ARView?
        private let world = AnchorEntity(world: SIMD3<Float>.zero)
        private let camera = PerspectiveCamera()
        private var figures: [Figure] = []
        private var wanted: [LobbyMember] = []
        private var isLoaded = false
        private var subscription: (any Cancellable)?
        private var motes: [(entity: ModelEntity, seed: Float)] = []
        private var clock = 0.0
        private var framesShown = 0
        private var spin: Float = 0
        private var isDragging = false

        /// Top of the platform.
        private static let floor: Float = 0.1
        private static let eye: SIMD3<Float> = [0, 1.45, 4.3]
        private static let focus: SIMD3<Float> = [0, 1.12, 0]

        func makeView() -> ARView {
            #if targetEnvironment(simulator)
            let view = ARView(frame: .zero)
            #else
            let view = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
            #endif
            view.environment.background = .color(UIColor(red: 0.035, green: 0.043, blue: 0.055, alpha: 1))
            view.environment.lighting.intensityExponent = 1.2
            // Full sharpness costs heat and shows no difference behind the menu.
            view.contentScaleFactor = min(UIScreen.main.scale, RuntimeEnvironment.isUITest ? 1.4 : 2)
            view.alpha = 0
            addLights()
            camera.camera.fieldOfViewOrientation = .horizontal
            camera.camera.fieldOfViewInDegrees = 66
            camera.look(at: Self.focus, from: Self.eye, relativeTo: nil)
            world.addChild(camera)
            view.scene.addAnchor(world)
            view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
            subscription = view.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in self?.update(dt: min(0.1, event.deltaTime)) }
            self.view = view
            Task { [weak self] in await self?.load() }
            return view
        }

        func stop() {
            subscription?.cancel()
            subscription = nil
        }

        // MARK: Set

        private func load() async {
            async let environment = Hangar.environment()
            async let hangar = Hangar.load()
            await HumanoidEntity.load(["operator"])
            if let hangar = await hangar { world.addChild(hangar) } else { world.addChild(ArmorySet.makeRoom(size: 12)) }
            if let environment = await environment { view?.environment.lighting.resource = environment }
            addMotes()
            isLoaded = true
            arrange(isFirst: true)
            appear()
        }

        private func appear() {
            UIView.animate(withDuration: reducedMotion ? 0 : 0.35) { self.view?.alpha = 1 }
        }

        private func addLights() {
            func spot(from: SIMD3<Float>, _ color: UIColor, _ intensity: Float) {
                let light = SpotLight()
                light.light.color = color
                light.light.intensity = intensity
                light.light.innerAngleInDegrees = 40
                light.light.outerAngleInDegrees = 75
                light.light.attenuationRadius = 14
                light.look(at: [0, 1, 0], from: from, relativeTo: nil)
                world.addChild(light)
            }
            // The same directions as in the baked pictures: evening sun from behind, lamps from above, a cool window in front.
            spot(from: [-1.6, 3.0, -4.6], UIColor(red: 1, green: 0.62, blue: 0.34, alpha: 1), 260_000)
            spot(from: [2.6, 4.2, 2.4], UIColor(red: 1, green: 0.90, blue: 0.76, alpha: 1), 170_000)
            spot(from: [-2.6, 2.2, 3.6], UIColor(red: 0.70, green: 0.82, blue: 1, alpha: 1), 120_000)
        }

        /// Dust in the evening light.
        private func addMotes() {
            let material = SpriteAtlas.material(.glow, .ember)
            for i in 0..<28 {
                let mote = ModelEntity(mesh: .generatePlane(width: 0.018, height: 0.018), materials: [material])
                world.addChild(mote)
                motes.append((mote, Float(i) * 7.31))
            }
        }

        // MARK: Squad

        func show(_ members: [LobbyMember]) {
            guard members != wanted else { return }
            wanted = members
            if isLoaded { arrange(isFirst: false) }
        }

        /// The player in the middle, the others behind to both sides.
        private static func spot(_ index: Int) -> SIMD3<Float> {
            let side: Float = index % 2 == 1 ? -1 : 1, row = Float((index + 1) / 2)
            return index == 0 ? [0, floor, 0.15] : [side * (0.10 + 0.44 * row), row > 1 ? 0 : floor, 0.05 - 0.95 * row]
        }

        private func arrange(isFirst: Bool) {
            for figure in figures where !wanted.contains(where: { $0.id == figure.member.id }) { remove(figure) }
            figures.removeAll { figure in !wanted.contains { $0.id == figure.member.id } }
            for (index, member) in wanted.enumerated() {
                let goal = Self.spot(index)
                if let figure = figures.first(where: { $0.member.id == member.id }) {
                    figure.goal = goal
                    let old = figure.member
                    figure.member = member
                    if old.weapon != member.weapon { equip(figure) } else if old.fitting != member.fitting || old.finish != member.finish {
                        figure.weapon?.dress(member.fitting, finish: member.finish)
                    }
                    if old.isReady != member.isReady || old.accent != member.accent { paint(figure) }
                } else {
                    // Whoever joins later walks in through the door.
                    let start: SIMD3<Float> = isFirst || reducedMotion ? goal : [goal.x * 0.4, 0, -7.6]
                    let figure = Figure(member, at: start, goal: goal, clock: clock)
                    world.addChild(figure.body.root)
                    figure.body.root.addChild(figure.ring)
                    figure.ring.position.y = 0.004
                    addShadow(to: figure)
                    figures.append(figure)
                    paint(figure)
                    equip(figure)
                    move(figure, dt: 0)
                }
            }
        }

        private func remove(_ figure: Figure) { figure.body.root.removeFromParent() }

        private func paint(_ figure: Figure) {
            var material = UnlitMaterial(color: figure.member.isReady ? UIColor(figure.member.accent.color) : UIColor(white: 0.35, alpha: 1))
            material.blending = .transparent(opacity: .init(floatLiteral: 0.55))
            figure.ring.model?.materials = [material]
        }

        /// Grounds the figure. The hangar's own light is baked, so real shadows would not fall on it.
        private func addShadow(to figure: Figure) {
            let shadow = ModelEntity(mesh: .generatePlane(width: 1.15, depth: 0.95), materials: [SpriteAtlas.material(.shadow, .black)])
            shadow.position = [0, 0.010, 0]
            figure.body.root.addChild(shadow)
        }

        private func equip(_ figure: Figure) {
            let id = figure.member.weapon
            Task {
                let model = await WeaponModel.load(id)
                // The choice may have changed while loading.
                guard figure.member.weapon == id else { return }
                model.dress(figure.member.fitting, finish: figure.member.finish)
                figure.weapon = model
                figure.body.hold(model.root)
                figure.isChecking = !reducedMotion && framesShown > 9
                figure.nextCheck = clock + 1.6
            }
        }

        // MARK: Frame

        private func update(dt: Double) {
            clock += dt
            if framesShown < 10, figures.first?.weapon != nil {
                framesShown += 1
                if framesShown == 10 { onShown() }
            }
            if let view, view.bounds.height > 0 {
                // Squarer screens come closer, so that the squad does not get lost under the roof.
                camera.camera.fieldOfViewInDegrees = view.bounds.width / view.bounds.height > 1.7 ? 66 : 56
            }
            let t = Float(clock), sway: Float = reducedMotion ? 0 : 1
            camera.look(at: Self.focus, from: Self.eye + [sin(t * 0.17) * 0.16 * sway, sin(t * 0.23) * 0.035 * sway, 0], relativeTo: nil)
            if !isDragging, let me = figures.first {
                spin *= exp(-3 * Float(dt))
                me.turn += spin * Float(dt)
                // Turns back to the camera when left alone.
                me.turn = remainder(me.turn, 2 * .pi)
                me.turn -= me.turn * min(1, Float(dt) * 0.7)
            }
            for figure in figures { move(figure, dt: dt) }
            for mote in motes {
                let s = mote.seed, drift = t * 0.05 + s
                mote.entity.position = [sin(drift * 1.3 + s) * 2.6, 0.5 + (s * 0.37 + t * 0.03).truncatingRemainder(dividingBy: 2.4), -1.2 + cos(drift) * 2.2]
                mote.entity.scale = SIMD3(repeating: 0.6 + 0.4 * sin(t * 1.1 + s))
            }
        }

        private func move(_ figure: Figure, dt: Double) {
            let way = figure.goal - figure.place, distance = simd_length(SIMD2(way.x, way.z)), isWalking = distance > 0.04
            var input = HumanoidAnimator.Input(manner: .armed)
            input.time = clock + Double(figure.member.id) * 3.7
            input.seed = figure.member.id
            if isWalking {
                let step = min(distance, 1.5 * Float(dt))
                figure.place += way / distance * step
                figure.place.y = figure.place.z > -1.3 ? Self.floor : 0
                figure.stride += Double(step)
                figure.yaw = atan2(-way.x, -way.z)
                input.stride = figure.stride
                input.pace = 1.5
            } else {
                figure.place = figure.goal
                let back = remainder(.pi - figure.yaw, 2 * .pi)
                figure.yaw += back * min(1, Float(dt) * 5)
                if clock > figure.nextCheck, !reducedMotion {
                    figure.isChecking.toggle()
                    figure.nextCheck = clock + (figure.isChecking ? 2.2 : 9 + Double(figure.member.id % 4) * 2.3)
                    figure.body.ease(over: 0.45)
                }
                input.isAiming = figure.isChecking
            }
            figure.body.root.position = figure.place
            figure.body.root.orientation = simd_quatf(angle: figure.yaw + figure.turn, axis: [0, 1, 0])
            figure.body.update(input, dt: dt)
        }

        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            guard let me = figures.first else { return }
            let move = gesture.translation(in: gesture.view)
            gesture.setTranslation(.zero, in: gesture.view)
            me.turn += Float(move.x) * 0.010
            isDragging = gesture.state == .began || gesture.state == .changed
            if gesture.state == .ended { spin = Float(gesture.velocity(in: gesture.view).x) * 0.010 }
        }
    }
}

/// The baked set. See `Scripts/assets/generate_lobby.py`.
@MainActor
enum Hangar {
    static let parts = ["floor", "walls", "props", "sky"]

    /// Kept between the menu screens, so that the next one opens at once. Dropped when a game needs the memory.
    private static var template: Entity?
    private static var light: EnvironmentResource?

    static func unload() {
        template = nil
        light = nil
    }

    static func environment() async -> EnvironmentResource? {
        if light == nil { light = await ModelLoader.shared.attempt("reflections", within: 20) { await ArmorySet.makeEnvironment() } }
        return light
    }

    static func load() async -> Entity? {
        if template == nil { template = await ModelLoader.shared.attempt("hangar pictures", within: 40) { await read() } }
        return template?.clone(recursive: true)
    }

    private static func read() async -> Entity? {
        guard let set = await ModelLoader.shared.load("hangar") else { return nil }
        for part in parts {
            guard let entity = set.findEntity(named: part), let picture = Bundle.main.url(forResource: "hangar_\(part)", withExtension: "jpg"),
                  let texture = try? await TextureResource(contentsOf: picture, options: .init(semantic: .color)) else { return nil }
            // The film look is already in the pictures.
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: .white, texture: .init(texture))
            paint(entity, material)
        }
        return set
    }

    private static func paint(_ entity: Entity, _ material: UnlitMaterial) {
        if let model = entity as? ModelEntity, let count = model.model?.mesh.expectedMaterialCount { model.model?.materials = Array(repeating: material, count: max(1, count)) }
        entity.children.forEach { paint($0, material) }
    }
}
