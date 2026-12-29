import RealityKit
import StrikeCore
import UIKit

/// Draws a raid: enemies, their shots and what happens to both. Knows nothing about the rules.
@MainActor
final class RaidStage {
    private struct Shot {
        let kind: RaidProjectile.Kind
        let root: Entity
        let halo: ModelEntity
        let tail: ModelEntity
        var trail: Float = 0
        var age: Float = 0
    }

    private let root = AnchorEntity(world: SIMD3<Float>.zero)
    private let scene: GameScene
    private var monsters: [Int: MonsterEntity] = [:]
    private var shots: [Int: Shot] = [:]
    /// Bosses take a moment to fall apart.
    private var falling: (entity: MonsterEntity, age: Float, nextBlast: Float)?
    /// Dead, but still tumbling.
    private var bodies: [MonsterEntity] = []
    /// Stands still while the enemies are frozen.
    private var clock: Float = 0

    private static let sphere = MeshResource.generateSphere(radius: 1)
    private static let plane = MeshResource.generatePlane(width: 1, height: 1)
    private static let fall: Float = 1.6

    init(scene: GameScene) {
        self.scene = scene
        scene.add(root)
        scene.addHeadlight()
    }

    func clear() {
        monsters.values.forEach { $0.root.removeFromParent() }
        for shot in shots.values {
            shot.root.removeFromParent()
            shot.tail.removeFromParent()
        }
        falling?.entity.root.removeFromParent()
        bodies.forEach { $0.root.removeFromParent() }
        bodies = []
        monsters = [:]
        shots = [:]
        falling = nil
        scene.effects.show([])
    }

    // MARK: Frame

    func update(_ session: RaidSession, dt: Double) {
        let isFrozen = session.isUsing(.jammer), dt = Float(dt)
        if !isFrozen { clock += dt }
        let context = MonsterEntity.Context(time: clock, dt: isFrozen ? 0 : dt, camera: scene.cameraTransform, floor: Float(scene.floorHeight ?? 0),
                                            isBossShielded: session.isBossShielded, isFrozen: isFrozen)
        var seen: Set<Int> = []
        for monster in session.monsters {
            seen.insert(monster.id)
            entity(for: monster).update(monster, clock: session.time, context)
        }
        for (id, entity) in monsters where !seen.contains(id) {
            entity.root.removeFromParent()
            monsters[id] = nil
        }
        updateShots(session.projectiles, dt: dt)
        scene.effects.show(connections(session), dt: dt)
        updateRemains(dt)
    }

    /// Everything that no longer takes part. Goes on while the player picks an upgrade.
    func updateRemains(_ dt: Float) {
        let floor = Float(scene.floorHeight ?? 0)
        bodies.removeAll { body in
            let isVisible = body.updateFall(dt: dt, floor: floor) { point in
                scene.effects.puff(at: point, size: 0.22, opacity: 0.3)
                scene.effects.impact(at: point, strength: 0.5)
            }
            if !isVisible { body.root.removeFromParent() }
            return !isVisible
        }
        updateFall(dt)
    }

    private func leaveBody(of kind: MonsterKind, at point: SIMD3<Float>) {
        // The event has no number, but nothing else of this kind stands in the same place.
        guard let entry = monsters.filter({ $0.value.kind == kind }).min(by: { simd_length($0.value.position - point) < simd_length($1.value.position - point) }),
              simd_length(entry.value.position - point) < 0.5 else { return }
        monsters[entry.key] = nil
        entry.value.die(from: scene.cameraTransform.translation)
        bodies.append(entry.value)
        if bodies.count > 6 { bodies.removeFirst().root.removeFromParent() }
    }

    private func entity(for monster: Monster) -> MonsterEntity {
        if let known = monsters[monster.id] { return known }
        let new = MonsterEntity(monster)
        monsters[monster.id] = new
        root.addChild(new.root)
        return new
    }

    /// Repairs and boss shields are visible as beams, so the player knows what to shoot first.
    private func connections(_ session: RaidSession) -> [EffectsPool.Line] {
        var lines: [EffectsPool.Line] = []
        let boss = session.boss
        for m in session.monsters where m.activity != .arriving {
            if m.kind == .pylon, let boss {
                lines.append(.init(from: SIMD3(m.position), to: SIMD3(boss.position), tint: .blue, width: 0.02))
            } else if let id = m.repairs, let patient = session.monsters.first(where: { $0.id == id }) {
                lines.append(.init(from: SIMD3(m.position), to: SIMD3(patient.position), tint: .green, width: 0.014))
            }
        }
        return lines
    }

    private func updateShots(_ list: [RaidProjectile], dt: Float) {
        var seen: Set<Int> = []
        for p in list {
            seen.insert(p.id)
            var shot = shots[p.id] ?? makeShot(p)
            let position = SIMD3<Float>(p.position)
            shot.age += dt
            // Swells as it leaves the muzzle.
            let grown = Float(Ease.overshoot(Double(shot.age / 0.18)))
            shot.root.position = position
            shot.halo.setOrientation(scene.cameraTransform.rotation, relativeTo: nil)
            shot.halo.scale = SIMD3(repeating: Float(p.radius) * (5.5 + sin(clock * 20) * 0.8) * max(0.1, grown))
            let velocity = SIMD3<Float>(p.velocity)
            scene.effects.stretch(shot.tail, from: position - velocity * min(shot.age, p.kind == .heavy ? 0.22 : 0.12), to: position, width: Float(p.radius) * 3.4)
            shot.trail += dt
            if shot.trail > 0.05 {
                shot.trail = 0
                scene.effects.mote(at: position + .random(in: -1...1) * Float(p.radius) * 0.5, Self.tint(p.kind), size: Float(p.radius) * 2, life: p.kind == .heavy ? 0.55 : 0.35)
            }
            shots[p.id] = shot
        }
        for (id, shot) in shots where !seen.contains(id) {
            shot.root.removeFromParent()
            shot.tail.removeFromParent()
            shots[id] = nil
        }
    }

    private static func tint(_ kind: RaidProjectile.Kind) -> SpriteAtlas.Tint {
        switch kind {
        case .bolt: .ember
        case .glob: .green
        case .heavy: .red
        }
    }

    private func makeShot(_ p: RaidProjectile) -> Shot {
        let holder = Entity()
        let core = ModelEntity(mesh: Self.sphere, materials: [UnlitMaterial(color: p.kind == .glob ? SpriteAtlas.Tint.green.color : SpriteAtlas.Tint.hot.color)])
        core.scale = SIMD3(repeating: Float(p.radius) * 0.75)
        let halo = ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.glow, Self.tint(p.kind))])
        holder.addChild(core)
        holder.addChild(halo)
        root.addChild(holder)
        let tail = ModelEntity(mesh: Self.plane, materials: [SpriteAtlas.material(.streak, Self.tint(p.kind))])
        root.addChild(tail)
        return Shot(kind: p.kind, root: holder, halo: halo, tail: tail)
    }

    private func updateFall(_ dt: Float) {
        guard var fall = falling else { return }
        fall.age += dt
        let fx = scene.effects, kind = fall.entity.kind, at = fall.entity.position, reach = Float(kind.traits.radius), t = fall.age / Self.fall
        fall.entity.tremble(min(1, t), clock: fall.age)
        // Blasts and rays of light, faster and faster, then the big one.
        if fall.age >= fall.nextBlast {
            fall.nextBlast = fall.age + 0.26 - 0.17 * min(1, t)
            let way = simd_normalize(SIMD3<Float>.random(in: -1...1) + [0, 0.01, 0])
            fx.explosion(at: at + way * reach * 0.8, radius: 0.22 + 0.16 * t, MonsterEntity.tint(kind), scraps: 3)
            fx.beam(from: at, to: at + way * (0.8 + 1.4 * t), .hot, width: 0.16, life: 0.34)
        }
        falling = fall
        guard fall.age >= Self.fall else { return }
        fx.explosion(at: at, radius: 1.5, MonsterEntity.tint(kind), scraps: 18)
        fx.dissolve(at: at, radius: 1.1, .gold)
        fx.ring(at: at, .hot, size: 3.4, life: 0.4)
        fx.ring(at: at, .blue, size: 6, life: 0.8, delay: 0.1)
        fx.coins(at: at, count: 8)
        fall.entity.root.removeFromParent()
        falling = nil
    }

    // MARK: Events

    func show(_ event: RaidEvent) {
        let fx = scene.effects
        switch event {
        case .arrived(_, let kind, let at):
            fx.rift(at: SIMD3(at), size: Float(kind.traits.radius) * 1.8 + 0.1, life: kind.isBoss ? 2.2 : 1.1)
        case .fired(let kind, let from):
            fx.ring(at: SIMD3(from), Self.tint(kind), size: kind == .heavy ? 0.8 : 0.35, life: 0.24)
            fx.mote(at: SIMD3(from), .hot, size: kind == .heavy ? 0.5 : 0.24, life: 0.12)
        case .hit(let id, let at, _, let isWeak):
            monsters[id]?.strike(isWeakPoint: isWeak)
            if isWeak { fx.ring(at: SIMD3(at), .gold, size: 0.35, life: 0.2) }
        case .blocked(let id, let at):
            monsters[id]?.strike(isWeakPoint: false)
            fx.ring(at: SIMD3(at), .blue, size: 0.5, life: 0.3)
        case .died(let kind, let at, let isElite, let coins):
            let point = SIMD3<Float>(at), radius = Float(kind.traits.radius) * (isElite ? 1.4 : 1)
            if kind.isBoss {
                // Taken over before the next frame would remove it.
                if let entry = monsters.first(where: { $0.value.kind == kind }) {
                    monsters[entry.key] = nil
                    falling = (entry.value, 0, 0)
                }
                return
            }
            let isMachine = [.drone, .brute, .mender, .pylon].contains(kind)
            // A wisp is all light; the others leave a body.
            if kind != .wisp { leaveBody(of: kind, at: point) }
            fx.explosion(at: point, radius: radius * (isMachine ? 1.3 : 1), MonsterEntity.tint(kind), scraps: isMachine ? 7 : 0, isLiving: !isMachine)
            if !isMachine { fx.dissolve(at: point, radius: radius * 1.6, .green) }
            fx.coins(at: point, count: coins)
        case .explosion(let at, let radius):
            fx.explosion(at: SIMD3(at), radius: Float(radius) * 0.6, .ember)
        case .arc(let from, let to):
            fx.lightning(from: SIMD3(from), to: SIMD3(to))
        case .projectileDestroyed(let at):
            fx.ring(at: SIMD3(at), .hot, size: 0.4, life: 0.22)
            fx.impact(at: SIMD3(at), strength: 0.7)
        case .bossPhase:
            if let boss = monsters.values.first(where: { $0.kind.isBoss }) {
                fx.ring(at: boss.position, .blue, size: 3.6, life: 0.7)
                fx.explosion(at: boss.position, radius: 0.6, .blue)
            }
        case .skillUsed(let skill): showSkill(skill)
        case .secondWind: showSkill(.heal)
        default: break
        }
    }

    private func showSkill(_ skill: SkillID) {
        let tint: SpriteAtlas.Tint = switch skill {
        case .shield, .jammer: .blue
        case .heal: .green
        case .overcharge: .gold
        case .radar: .red
        case .cloak: .violet
        }
        let ahead = scene.cameraTransform.translation + scene.cameraTransform.rotation.act([0, -0.1, -1.4])
        // Two waves run out from the player.
        scene.effects.ring(at: ahead, tint, size: 4.5, life: 0.55)
        scene.effects.ring(at: ahead, tint, size: 3, life: 0.5, delay: 0.12)
        if skill == .jammer || skill == .radar {
            for monster in monsters.values {
                // Reaches the far ones later.
                let away = simd_length(monster.position - scene.cameraTransform.translation)
                scene.effects.ring(at: monster.position, tint, size: Float(monster.kind.traits.radius) * 5, life: 0.5, delay: away * 0.06)
            }
        }
    }
}
