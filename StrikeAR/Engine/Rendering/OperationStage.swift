import RealityKit
import StrikeCore
import UIKit

/// Draws an operation: the infected, soldiers, supplies, objectives and team marks. Knows nothing about the rules.
///
/// The rules use the coordinates of the host's phone. Everything here hangs on `space`, which lies where that
/// phone's coordinates begin, so all players see the same thing in the same real place.
@MainActor
final class OperationStage {
    private struct Actor {
        let kind: FoeKind
        let body: HumanoidEntity
        let shadow: ModelEntity
        let bar: Bar
        let isElite: Bool
        var shownHealth: Float = 1
        var isGone: Float = 0
    }

    private struct Bar {
        let root: Entity
        let fill: ModelEntity

        @MainActor init(isElite: Bool) {
            root = Entity()
            let back = ModelEntity(mesh: .generatePlane(width: 0.30, height: 0.026), materials: [UnlitMaterial(color: UIColor(white: 0.04, alpha: 1))])
            fill = ModelEntity(mesh: .generatePlane(width: 0.29, height: 0.016),
                               materials: [UnlitMaterial(color: isElite ? SpriteAtlas.Tint.gold.color : UIColor(red: 0.91, green: 0.29, blue: 0.27, alpha: 1))])
            fill.position.z = 0.001
            root.addChild(back)
            root.addChild(fill)
            root.isEnabled = false
        }
    }

    private struct Shot {
        let entity: ModelEntity
        let core: ModelEntity?
    }

    private struct Prop {
        let root: Entity
        /// Turns and bobs, to stand out from real things.
        let floating: Entity?
        let bar: ModelEntity?
    }

    private struct Gate {
        let root: Entity
        var age: Float = 0
    }

    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    /// The host's coordinates.
    private let space = Entity()
    private let scene: GameScene
    private(set) var frame = SpaceFrame.identity
    private var actors: [Int: Actor] = [:]
    private var bodies: [Actor] = []
    private var shots: [Int: Shot] = [:]
    private var props: [String: Prop] = [:]
    private var gates: [Gate] = []
    private var hostage: HumanoidEntity?
    /// Stand-ins for players who are not really there, against bots.
    private var stand: [PlayerID: HumanoidEntity] = [:]
    private var clock: Float = 0
    private var sinceFog: Float = 0
    /// Draws the floor plan on the floor while scanning.
    private var plan: ModelEntity?

    private static let plane = MeshResource.generatePlane(width: 1, height: 1)
    private static let sphere = MeshResource.generateSphere(radius: 1)

    init(scene: GameScene) {
        self.scene = scene
        root.addChild(space)
        scene.add(root)
        scene.addHeadlight()
    }

    // MARK: Loading

    static func load(_ mode: OperationMode, showsTeam: Bool) async {
        let foes: Set<FoeKind> = Set(FoeKind.allCases.filter { $0.isInfected == mode.isSurvival })
        var names = Set(foes.map(\.traits.model))
        if !mode.isSurvival { names.insert("hostage") }
        if showsTeam { names.insert("operator") }
        await HumanoidEntity.load(names)
        await WeaponProp.load(mode.isSurvival ? (showsTeam ? [.p12] : []) : [.k9, .raptor, .atlas, .p12])
    }

    static func unload() {
        HumanoidEntity.unload()
        WeaponProp.unload()
    }

    func clear() {
        for actor in Array(actors.values) + bodies { remove(actor) }
        for shot in shots.values {
            shot.entity.removeFromParent()
            shot.core?.removeFromParent()
        }
        props.values.forEach { $0.root.removeFromParent() }
        gates.forEach { $0.root.removeFromParent() }
        hostage?.root.removeFromParent()
        stand.values.forEach { $0.root.removeFromParent() }
        actors = [:]
        bodies = []
        shots = [:]
        props = [:]
        gates = []
        hostage = nil
        stand = [:]
        scene.effects.show([])
        showPlan(nil)
    }

    func remove() {
        clear()
        root.removeFromParent()
    }

    private func remove(_ actor: Actor) {
        actor.body.root.removeFromParent()
        actor.shadow.removeFromParent()
        actor.bar.root.removeFromParent()
    }

    /// Where the host's coordinates lie in this phone's own.
    func place(_ new: SpaceFrame) {
        frame = new
        space.position = SIMD3(new.offset)
        space.orientation = simd_quatf(angle: Float(new.yaw), axis: [0, 1, 0])
    }

    /// From the host's coordinates into this phone's.
    private func here(_ p: Vec3) -> SIMD3<Float> { SIMD3(frame.map(p)) }

    // MARK: Floor plan

    /// Paints what the scan has understood onto the real floor.
    func showPlan(_ layout: SpaceLayout?) {
        guard let map = layout?.map, !map.isEmpty, let picture = MapPicture.draw(map, fog: nil, style: .scan),
              let texture = try? TextureResource.generate(from: picture, options: .init(semantic: .color)) else {
            plan?.removeFromParent()
            plan = nil
            return
        }
        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        material.blending = .transparent(opacity: .init(floatLiteral: 0.75))
        material.writesDepth = false
        let size = SIMD2<Float>(Float(map.width), Float(map.depth)) * Float(SpaceMap.cellSize)
        let entity = plan ?? ModelEntity()
        entity.model = ModelComponent(mesh: .generatePlane(width: size.x, depth: size.y), materials: [material])
        let corner = map.center(of: map.origin)
        entity.position = [Float(corner.x - SpaceMap.cellSize / 2) + size.x / 2, Float(map.floor) + 0.035, Float(corner.z - SpaceMap.cellSize / 2) + size.y / 2]
        if plan == nil { space.addChild(entity) }
        plan = entity
    }

    // MARK: Frame

    /// - Parameter realPlayers: seen through the camera, so they need no body.
    func update(_ state: OperationState, me: PlayerID, layout: SpaceLayout, realPlayers: Bool, dt: Double) {
        let step = Float(dt)
        clock += step
        let isFrozen = state.operatives.contains { $0.skill == .jammer && state.time < $0.skillUntil }
        updateFoes(state, isFrozen: isFrozen, dt: dt)
        updateShots(state.shots)
        updateHostage(state, dt: dt)
        updateProps(state, me: me)
        if !realPlayers { updateStandIns(state, me: me, dt: dt) }
        updateGates(step)
        updateFog(state, dt: step)
        scene.effects.show(lines(state, layout: layout), dt: step)
    }

    private func updateFoes(_ state: OperationState, isFrozen: Bool, dt: Double) {
        var seen: Set<Int> = []
        for foe in state.foes where foe.activity != .vanished {
            seen.insert(foe.id)
            var actor = actors[foe.id] ?? makeActor(foe)
            let body = actor.body
            body.root.position = SIMD3(foe.position)
            body.root.orientation = simd_quatf(angle: Float(foe.yaw), axis: [0, 1, 0])
            body.update(.init(foe, time: state.time), dt: isFrozen && foe.isAlive ? 0 : dt)
            actor.shadow.position = SIMD3(foe.position) + [0, 0.02, 0]
            let wide = Float(foe.kind.traits.radius) * (foe.activity == .dead ? 5 : 4)
            actor.shadow.scale = SIMD3(repeating: wide)
            updateBar(&actor, foe, dt: Float(dt))
            if foe.activity == .dead {
                // Sinks away at the end, so nobody notices it being removed.
                let left = Float(foe.until - state.time)
                body.root.position.y -= max(0, 0.6 - left) * 0.5
                body.root.components.set(OpacityComponent(opacity: max(0, min(1, left / 0.6))))
                actor.shadow.isEnabled = left > 0.5
            }
            actors[foe.id] = actor
        }
        for (id, actor) in actors where !seen.contains(id) {
            remove(actor)
            actors[id] = nil
        }
    }

    private func makeActor(_ foe: Foe) -> Actor {
        let body = HumanoidEntity(model: foe.kind.traits.model)
        if foe.isElite { body.root.scale = SIMD3(repeating: 1.12) }
        switch foe.kind {
        case .vanta: body.hold(WeaponProp.make(.k9))
        case .marksman: body.hold(WeaponProp.make(.raptor))
        case .vanguard: body.hold(WeaponProp.make(.atlas))
        default: break
        }
        let shadow = ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.shadow, .black)])
        shadow.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        let bar = Bar(isElite: foe.isElite || foe.kind.isBoss)
        space.addChild(body.root)
        space.addChild(shadow)
        space.addChild(bar.root)
        return Actor(kind: foe.kind, body: body, shadow: shadow, bar: bar, isElite: foe.isElite)
    }

    private func updateBar(_ actor: inout Actor, _ foe: Foe, dt: Float) {
        let fraction = Float(foe.fraction)
        // Bosses have a large one at the top of the screen.
        let isVisible = foe.isPresent && fraction < 0.995 && !foe.kind.isBoss
        actor.bar.root.isEnabled = isVisible
        guard isVisible else { return }
        actor.shownHealth += (fraction - actor.shownHealth) * min(1, dt * 14)
        actor.bar.root.position = SIMD3(foe.position) + [0, Float(foe.headHeight) + 0.24, 0]
        actor.bar.root.setOrientation(scene.cameraTransform.rotation, relativeTo: nil)
        actor.bar.fill.scale.x = max(0.001, actor.shownHealth)
        actor.bar.fill.position.x = -0.145 * (1 - actor.shownHealth)
    }

    private func updateShots(_ list: [FoeShot]) {
        var seen: Set<Int> = []
        for shot in list {
            seen.insert(shot.id)
            let entry = shots[shot.id] ?? makeShot(shot)
            shots[shot.id] = entry
            let at = SIMD3<Float>(shot.position), velocity = SIMD3<Float>(shot.velocity)
            let length: Float = shot.kind == .spit || shot.kind == .debris ? 0.07 : 0.045
            // Drawn in this phone's own coordinates, because the streak turns towards the camera.
            scene.effects.stretch(entry.entity, from: here(shot.position - shot.velocity * Double(length)), to: here(shot.position), width: Float(shot.radius) * (shot.canBeShot ? 3 : 1.3))
            entry.core?.position = at
            if shot.kind == .debris { entry.core?.orientation = simd_quatf(angle: clock * 6, axis: simd_normalize([1, 0.4, 0.2])) }
            if shot.kind == .spit, simd_length(velocity) > 0.1, Int(clock * 60) % 4 == 0 { scene.effects.mote(at: here(shot.position), .green, size: 0.12, life: 0.35) }
        }
        for (id, shot) in shots where !seen.contains(id) {
            shot.entity.removeFromParent()
            shot.core?.removeFromParent()
            shots[id] = nil
        }
    }

    private func makeShot(_ shot: FoeShot) -> Shot {
        let tint: SpriteAtlas.Tint = switch shot.kind { case .round: .hot; case .heavyRound: .red; case .spit: .green; case .debris: .smoke }
        let streak = ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.streak, tint)])
        root.addChild(streak)
        var core: ModelEntity?
        switch shot.kind {
        case .spit: core = ModelEntity(mesh: Self.sphere, materials: [UnlitMaterial(color: SpriteAtlas.Tint.green.color)])
        case .debris: core = ModelEntity(mesh: .generateBox(size: [1.6, 1.1, 1.3], cornerRadius: 0.2), materials: [SimpleMaterial(color: UIColor(white: 0.3, alpha: 1), roughness: 0.95, isMetallic: false)])
        default: break
        }
        if let core {
            core.scale = SIMD3(repeating: Float(shot.radius))
            space.addChild(core)
        }
        return Shot(entity: streak, core: core)
    }

    private func updateHostage(_ state: OperationState, dt: Double) {
        guard let person = state.mission?.hostage else {
            hostage?.root.removeFromParent()
            hostage = nil
            return
        }
        let body = hostage ?? HumanoidEntity(model: "hostage")
        if hostage == nil {
            hostage = body
            space.addChild(body.root)
        }
        body.root.position = SIMD3(person.position)
        body.root.orientation = simd_quatf(angle: Float(person.yaw), axis: [0, 1, 0])
        guard person.isAlive else { return body.updateDowned(time: state.time, dt: dt) }
        var input = HumanoidAnimator.Input(manner: .hostage)
        input.time = state.time
        input.activity = person.pace > 0.05 ? .walking : .idle
        input.pace = person.pace
        input.stride = person.stride
        input.isBound = !person.isFree
        input.hitAge = state.time - person.hitAt
        body.update(input, dt: dt)
    }

    private func updateStandIns(_ state: OperationState, me: PlayerID, dt: Double) {
        var seen: Set<PlayerID> = []
        for o in state.operatives where o.id != me && o.condition != .out {
            seen.insert(o.id)
            let body: HumanoidEntity
            if let known = stand[o.id] { body = known } else {
                body = HumanoidEntity(model: "operator")
                body.hold(WeaponProp.make(.p12))
                space.addChild(body.root)
                stand[o.id] = body
            }
            var floor = o.position
            floor.y = scene.scan?.layout.map.floor ?? o.position.y - 1.4
            body.root.position = SIMD3(floor)
            body.root.orientation = simd_quatf(angle: Float(o.yaw), axis: [0, 1, 0])
            if o.condition == .down { body.updateDowned(time: state.time, dt: dt) } else {
                var input = HumanoidAnimator.Input(manner: .armed)
                input.activity = .idle
                input.time = state.time
                input.isAiming = true
                input.aimPitch = o.pitch
                body.update(input, dt: dt)
            }
        }
        for (id, body) in stand where !seen.contains(id) {
            body.root.removeFromParent()
            stand[id] = nil
        }
    }

    // MARK: Things

    private func updateProps(_ state: OperationState, me: PlayerID) {
        var seen: Set<String> = []
        func show(_ id: String, at point: Vec3, _ make: () -> Prop) -> Prop {
            seen.insert(id)
            let prop = props[id] ?? make()
            if props[id] == nil { space.addChild(prop.root) }
            props[id] = prop
            prop.root.position = SIMD3(point)
            if let floating = prop.floating {
                floating.orientation = simd_quatf(angle: clock * 1.1, axis: [0, 1, 0])
                floating.position.y = 0.16 + sin(clock * 2.2) * 0.025
            }
            return prop
        }
        for supply in state.supplies { _ = show("s\(supply.id)", at: supply.position) { Self.crate(supply.kind) } }
        for objective in state.mission?.objectives ?? [] {
            guard let position = objective.position, objective.kind != .hostage, !objective.isDone || objective.kind != .files && objective.kind != .crate else { continue }
            let prop = show("t\(objective.id).\(objective.isDone)", at: position) { Self.objective(objective) }
            if let bar = prop.bar {
                bar.scale.x = max(0.001, Float(objective.progress))
                bar.parent?.setOrientation(scene.cameraTransform.rotation, relativeTo: nil)
            }
        }
        for mark in state.marks { _ = show("m\(mark.id)", at: mark.position) { Self.beacon(mark.isDanger ? .red : .blue, height: 1.4) } }
        for o in state.operatives where o.id != me && o.condition == .down {
            var floor = o.position
            floor.y = (scene.scan?.layout.map.floor).map { frame.inverse.map(Vec3(0, $0, 0)).y } ?? o.position.y - 1.2
            _ = show("d\(o.id.rawValue)", at: floor) { Self.beacon(.red, height: 2) }
        }
        for (id, prop) in props where !seen.contains(id) {
            prop.root.removeFromParent()
            props[id] = nil
        }
    }

    private static func box(_ size: SIMD3<Float>, _ white: CGFloat, at y: Float) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: min(size.x, size.y, size.z) * 0.12), materials: [SimpleMaterial(color: UIColor(white: white, alpha: 1), roughness: 0.55, isMetallic: true)])
        entity.position.y = y
        return entity
    }

    private static func glow(_ size: SIMD3<Float>, _ tint: SpriteAtlas.Tint, at y: Float) -> ModelEntity {
        let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: 0.004), materials: [UnlitMaterial(color: tint.color)])
        entity.position.y = y
        return entity
    }

    /// Lies flat on the floor.
    private static func floorRing(_ tint: SpriteAtlas.Tint, size: Float) -> ModelEntity {
        let ring = ModelEntity(mesh: plane, materials: [SpriteAtlas.material(.ring, tint)])
        ring.orientation = simd_quatf(angle: -.pi / 2, axis: [1, 0, 0])
        ring.scale = SIMD3(repeating: size)
        ring.position.y = 0.035
        return ring
    }

    private static func column(_ tint: SpriteAtlas.Tint, height: Float, width: Float) -> Entity {
        let holder = Entity()
        for i in 0..<2 {
            let side = ModelEntity(mesh: plane, materials: [SpriteAtlas.material(.streak, tint)])
            // The picture runs from left to right.
            side.orientation = simd_quatf(angle: Float(i) * .pi / 2, axis: [0, 1, 0]) * simd_quatf(angle: .pi / 2, axis: [0, 0, 1])
            side.scale = [height, width, 1]
            side.position.y = height / 2
            holder.addChild(side)
        }
        return holder
    }

    static func tint(_ kind: Supply.Kind) -> SpriteAtlas.Tint {
        switch kind {
        case .ammo: .gold
        case .medkit: .green
        case .armor: .blue
        case .grenade: .red
        case .stimulant: .violet
        case .coins: .hot
        }
    }

    private static func crate(_ kind: Supply.Kind) -> Prop {
        let root = Entity(), floating = Entity(), tint = tint(kind)
        root.addChild(floorRing(tint, size: 0.7))
        floating.addChild(box([0.26, 0.17, 0.18], 0.16, at: 0.05))
        floating.addChild(glow([0.265, 0.022, 0.185], tint, at: 0.085))
        // A sign on the lid tells them apart from above as well.
        switch kind {
        case .medkit:
            floating.addChild(glow([0.10, 0.006, 0.03], tint, at: 0.138))
            floating.addChild(glow([0.03, 0.006, 0.10], tint, at: 0.138))
        case .ammo: for i in -1...1 { let round = glow([0.022, 0.05, 0.022], tint, at: 0.155); round.position.x = Float(i) * 0.05; floating.addChild(round) }
        case .armor: floating.addChild(glow([0.12, 0.008, 0.10], tint, at: 0.138))
        case .grenade:
            let ball = ModelEntity(mesh: .generateSphere(radius: 0.035), materials: [UnlitMaterial(color: tint.color)])
            ball.position.y = 0.165
            floating.addChild(ball)
        case .stimulant: floating.addChild(glow([0.022, 0.09, 0.022], tint, at: 0.175))
        case .coins: for i in 0..<3 { floating.addChild(glow([0.07, 0.008, 0.07], tint, at: 0.14 + Float(i) * 0.014)) }
        }
        root.addChild(floating)
        root.addChild(column(tint, height: 0.9, width: 0.05))
        return Prop(root: root, floating: floating, bar: nil)
    }

    private static func objective(_ o: Objective) -> Prop {
        let root = Entity()
        var floating: Entity?
        let tint: SpriteAtlas.Tint = o.isDone ? .green : o.kind == .extraction ? .green : .gold
        switch o.kind {
        case .files:
            let holder = Entity()
            holder.addChild(box([0.34, 0.08, 0.25], 0.12, at: 0.05))
            holder.addChild(glow([0.10, 0.012, 0.26], tint, at: 0.09))
            root.addChild(holder)
            floating = holder
        case .crate:
            root.addChild(box([0.46, 0.34, 0.34], 0.17, at: 0.17))
            root.addChild(glow([0.47, 0.03, 0.35], tint, at: 0.24))
        case .terminal:
            root.addChild(box([0.34, 0.78, 0.26], 0.13, at: 0.39))
            let screen = glow([0.28, 0.19, 0.012], tint, at: 0.92)
            screen.orientation = simd_quatf(angle: -0.35, axis: [1, 0, 0])
            root.addChild(screen)
            root.addChild(box([0.31, 0.22, 0.02], 0.08, at: 0.90))
        case .beacon:
            root.addChild(box([0.18, 0.05, 0.18], 0.12, at: 0.025))
            root.addChild(box([0.06, 0.7, 0.06], 0.2, at: 0.37))
            let lamp = ModelEntity(mesh: .generateSphere(radius: 0.055), materials: [UnlitMaterial(color: (o.isDone ? SpriteAtlas.Tint.green : .red).color)])
            lamp.position.y = 0.76
            root.addChild(lamp)
        case .uplink:
            root.addChild(box([0.4, 0.3, 0.3], 0.14, at: 0.15))
            root.addChild(box([0.04, 0.9, 0.04], 0.25, at: 0.7))
            let dish = ModelEntity(mesh: .generateCylinder(height: 0.02, radius: 0.24), materials: [SimpleMaterial(color: UIColor(white: 0.5, alpha: 1), roughness: 0.4, isMetallic: true)])
            dish.position.y = 1.18
            dish.orientation = simd_quatf(angle: 0.7, axis: [1, 0, 0])
            root.addChild(dish)
            root.addChild(glow([0.41, 0.025, 0.31], tint, at: 0.22))
        case .extraction, .hostage, .commander, .hostiles: break
        }
        root.addChild(floorRing(tint, size: Float(o.radius) * 2))
        if !o.isDone { root.addChild(column(tint, height: o.kind == .extraction ? 2.6 : 1.8, width: o.kind == .extraction ? 0.35 : 0.08)) }
        guard o.kind == .uplink || o.kind == .terminal else { return Prop(root: root, floating: floating, bar: nil) }
        let holder = Entity(), back = ModelEntity(mesh: .generatePlane(width: 0.5, height: 0.05), materials: [UnlitMaterial(color: UIColor(white: 0.05, alpha: 1))])
        let bar = ModelEntity(mesh: .generatePlane(width: 0.48, height: 0.032), materials: [UnlitMaterial(color: tint.color)])
        bar.position.z = 0.002
        holder.position.y = 1.5
        holder.addChild(back)
        holder.addChild(bar)
        root.addChild(holder)
        return Prop(root: root, floating: floating, bar: bar)
    }

    private static func beacon(_ tint: SpriteAtlas.Tint, height: Float) -> Prop {
        let root = Entity()
        root.addChild(floorRing(tint, size: 0.8))
        root.addChild(column(tint, height: height, width: 0.09))
        return Prop(root: root, floating: nil, bar: nil)
    }

    // MARK: Gates

    /// The dark opening an infected climbs out of, on the real door or window.
    private func openGate(at point: Vec3, facing: Vec3, isWindow: Bool) {
        // Several often use the same door at once.
        guard !gates.contains(where: { simd_length($0.root.position - SIMD3<Float>(point)) < 0.5 && $0.age < 2 }) else { return }
        let holder = Entity(), size: SIMD2<Float> = isWindow ? [0.95, 1.0] : [0.95, 2.0]
        let dark = ModelEntity(mesh: .generatePlane(width: size.x, height: size.y), materials: [UnlitMaterial(color: UIColor(red: 0.012, green: 0.01, blue: 0.012, alpha: 1))])
        let haze = ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.vortex, .red)])
        haze.scale = [size.x * 1.5, size.y * 1.25, 1]
        haze.position.z = 0.01
        holder.addChild(dark)
        holder.addChild(haze)
        for side in [-1, 1] as [Float] {
            let edge = ModelEntity(mesh: .generateBox(size: [0.03, size.y, 0.03]), materials: [UnlitMaterial(color: UIColor(red: 0.75, green: 0.12, blue: 0.05, alpha: 1))])
            edge.position.x = side * size.x / 2
            holder.addChild(edge)
        }
        holder.position = SIMD3(point) + SIMD3(facing) * 0.05 + [0, size.y / 2 + (isWindow ? 0.85 : 0), 0]
        holder.orientation = simd_quatf(angle: atan2(Float(facing.x), Float(facing.z)), axis: [0, 1, 0])
        space.addChild(holder)
        gates.append(Gate(root: holder))
        let middle = here(point + facing * 0.15 + Vec3(0, isWindow ? 1.3 : 1, 0))
        scene.effects.explosion(at: middle, radius: 0.35, .ember, scraps: 14)
        for _ in 0..<3 { scene.effects.puff(at: middle, size: 0.4, opacity: 0.5) }
    }

    private func updateGates(_ dt: Float) {
        for i in gates.indices {
            gates[i].age += dt
            let age = gates[i].age
            gates[i].root.scale = [min(1, age * 7), 1, 1]
            gates[i].root.components.set(OpacityComponent(opacity: age < 3.2 ? 1 : max(0, 1 - (age - 3.2) / 0.8)))
        }
        gates.removeAll { gate in
            if gate.age > 4 { gate.root.removeFromParent() }
            return gate.age > 4
        }
    }

    // MARK: Air and light

    private func updateFog(_ state: OperationState, dt: Float) {
        sinceFog += dt
        guard sinceFog > 0.16 else { return }
        sinceFog = 0
        // `GadgetStage` draws the smoke of thrown grenades.
        for hazard in state.hazards where hazard.kind == .poison && state.time < hazard.until - 0.6 {
            for _ in 0..<2 {
                let turn = Float.random(in: 0...(2 * .pi)), out = Float(hazard.radius) * sqrt(.random(in: 0...1))
                let at = here(hazard.center) + [cos(turn) * out, .random(in: 0.1...1.1), sin(turn) * out]
                scene.effects.fog(at: at, .green, size: 0.75)
            }
        }
    }

    /// The red line of a marksman, and the line from a downed friend to whoever helps.
    private func lines(_ state: OperationState, layout: SpaceLayout) -> [EffectsPool.Line] {
        var list: [EffectsPool.Line] = []
        for foe in state.foes where foe.kind == .marksman && foe.activity == .windingUp {
            let from = foe.position + Vec3(0, 1.45, 0) + foe.facing * 0.55
            let way = foe.facing * cos(foe.aimPitch) + Vec3(0, sin(foe.aimPitch), 0)
            let reach = layout.map.distance(along: Ray(origin: from, direction: way), limit: 14) ?? 14
            list.append(.init(from: here(from), to: here(from + way * reach), tint: .red, width: 0.004 + 0.006 * Float(foe.progress(at: state.time))))
        }
        return list
    }

    // MARK: Events

    func show(_ event: OperationEvent) {
        let fx = scene.effects
        switch event {
        case .breach(let at, let facing, let isWindow): openGate(at: at, facing: facing, isWindow: isWindow)
        case .arrived(_, let kind, let at):
            if kind.isInfected { for _ in 0..<2 { fx.puff(at: here(at) + [0, 0.15, 0], size: 0.4, opacity: 0.4) } }
        case .scream(let at):
            for i in 0..<3 { fx.ring(at: here(at), .violet, size: 2.5 + Float(i), life: 0.6, delay: Float(i) * 0.16) }
        case .slam(let at, let radius):
            fx.ring(at: here(at) + [0, 0.1, 0], .ember, size: Float(radius) * 2.4, life: 0.4)
            fx.explosion(at: here(at) + [0, 0.1, 0], radius: 0.4, .ember, scraps: 12)
        case .gunshot(let from, let isHeavy):
            fx.mote(at: here(from), .hot, size: isHeavy ? 0.5 : 0.28, life: 0.07)
            fx.puff(at: here(from), size: 0.07, opacity: 0.3)
        case .spat(let from): fx.mote(at: here(from), .green, size: 0.35, life: 0.2)
        case .hit(let id, let at, _, let zone, _, let isArmored):
            let point = here(at), isInfected = actors[id]?.kind.isInfected ?? true
            if isArmored { fx.impact(at: point, strength: 0.9) } else if isInfected {
                fx.splash(at: point, .green, size: zone == .head || zone == .weakPoint ? 0.3 : 0.18)
            } else { fx.impact(at: point, strength: 0.6) }
            if zone == .weakPoint { fx.ring(at: point, .gold, size: 0.4, life: 0.2) }
        case .crippled(_, let at): fx.splash(at: here(at), .green, size: 0.35)
        case .died(_, let kind, let at, _, let isHeadshot):
            let point = here(at)
            if kind.isBoss {
                fx.explosion(at: point, radius: 1, .ember, scraps: 18)
                fx.dissolve(at: point, radius: 1.1, .gold)
                fx.ring(at: point, .hot, size: 4, life: 0.6)
            } else if kind.isInfected {
                fx.splash(at: point, .green, size: isHeadshot ? 0.5 : 0.3)
                if isHeadshot { fx.dissolve(at: point, radius: 0.3, .green) }
            }
        case .explosion(let at, let radius): fx.explosion(at: here(at), radius: Float(radius) * 0.55, .green, scraps: 8)
        case .arc(let from, let to): fx.lightning(from: here(from), to: here(to))
        case .burst(let at): fx.explosion(at: here(at), radius: 0.4, .ember)
        case .impact(let at): fx.impact(at: here(at), strength: 0.6)
        case .shotDestroyed(let at): fx.ring(at: here(at), .hot, size: 0.4, life: 0.22)
        case .objectiveDone(_, let at): fx.ring(at: here(at) + [0, 0.5, 0], .gold, size: 1.6, life: 0.5)
        case .marked(_, let at, let isDanger): fx.ring(at: here(at), isDanger ? .red : .blue, size: 1, life: 0.4)
        default: break
        }
    }
}
