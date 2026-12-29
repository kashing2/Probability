import Foundation

/// Where a player's shot ended.
public enum ShotEnd: Equatable, Sendable {
    case foe(Vec3)
    /// A real wall, floor or piece of furniture.
    case surface(Vec3)
    case nothing

    public var point: Vec3? {
        switch self {
        case .foe(let p), .surface(let p): p
        case .nothing: nil
        }
    }
}

extension Ray {
    /// Distance along the ray to an upright or lying capsule, or nil when it misses.
    func distance(toSegmentFrom a: Vec3, to b: Vec3, radius: Double) -> Double? {
        let u = direction, v = b - a, w = origin - a
        let vv = v.dot(v), uv = u.dot(v), uw = u.dot(w), vw = v.dot(w)
        let determinant = vv - uv * uv
        // Closest points of the endless line and the segment.
        var s = determinant > 1e-9 ? (vw - uv * uw) / determinant : 0
        s = min(1, max(0, s))
        let along = max(0, uv * s - uw)
        s = vv > 1e-9 ? min(1, max(0, (along * uv + vw) / vv)) : 0
        let gap = (origin + u * along - (a + v * s)).length
        guard gap <= radius else { return nil }
        return max(0, along - (radius * radius - gap * gap).squareRoot())
    }
}

extension OperationState {
    /// Where a shot will probably end, for drawing it on a phone that does not decide.
    public func trace(_ ray: Ray, weapon: WeaponDefinition, map: SpaceMap) -> Vec3? {
        let wall = map.distance(along: ray, limit: 30), margin = weapon.aimTolerance * 0.16
        let foe = foes.lazy.filter(\.isPresent).compactMap { OperationSession.strike($0, ray, margin: margin)?.1 }.min()
        guard let distance = foe.map({ min($0, (wall ?? 30) + 0.18) }) ?? wall else { return nil }
        return ray.origin + ray.direction * distance
    }
}

extension OperationSession {
    // MARK: Shooting

    /// Fires along the reticle of a player. Real walls and furniture stop the shot.
    public mutating func fire(by id: PlayerID, ray: Ray, weapon: WeaponDefinition, spread: Double = 0, isSteady: Bool = false, isSilenced: Bool = false) -> (end: ShotEnd, events: [OperationEvent]) {
        guard let me = index(id), state.operatives[me].condition == .up, ray.origin.isFinite, ray.direction.isFinite, !state.isOver, state.phase != .ready else { return (.nothing, []) }
        state.operatives[me].shots += 1
        hear(ray.origin, radius: isSilenced ? 2 : 11)
        let wall = layout.map.distance(along: ray, limit: 30)
        // The plan is made of squares, so a foe leaning on a wall gets the benefit of the doubt.
        let limit = (wall ?? 30) + 0.18
        let isShotgun = weapon.aimTolerance >= 0.3, margin = weapon.aimTolerance * 0.16 * (1 - 0.7 * spread)

        struct Candidate {
            var distance: Double
            var foe: Int?
            var shot: Int?
            var zone = Foe.Zone.body
            var share = 1.0
        }
        var candidates: [Candidate] = []
        for s in state.shots where s.canBeShot {
            if let d = ray.distance(toSphereAt: s.position, radius: s.radius + 0.05 + margin) { candidates.append(Candidate(distance: d, shot: s.id)) }
        }
        for f in state.foes where f.isPresent && !(f.activity == .arriving && f.progress(at: time) < 0.35) {
            if let (zone, d) = Self.strike(f, ray, margin: margin) {
                candidates.append(Candidate(distance: d, foe: f.id, zone: zone))
            } else if isShotgun, let d = ray.distance(toSphereAt: f.chest, radius: 0.3 + 0.12 * (f.chest - ray.origin).length) {
                candidates.append(Candidate(distance: d, foe: f.id, share: 0.5))
            }
        }
        var events: [OperationEvent] = []
        candidates.removeAll { $0.distance > limit }
        candidates.sort { $0.distance < $1.distance }
        // The hostage is a real obstacle: shots have to be chosen with care.
        if let hostage = state.mission?.hostage, hostage.isAlive,
           let d = ray.distance(toSegmentFrom: hostage.position + Vec3(0, 0.2, 0), to: hostage.position + Vec3(0, hostage.isFree ? 1.55 : 0.95, 0), radius: 0.17), d < limit, d < candidates.first?.distance ?? .infinity {
            state.mission?.hostage?.health -= 34
            let now = time
            state.mission?.hostage?.hitAt = now
            return (.foe(ray.origin + ray.direction * d), [.hostageHurt])
        }
        guard let first = candidates.first(where: { $0.share == 1 }) ?? candidates.first else {
            return (wall.map { .surface(ray.origin + ray.direction * $0) } ?? .nothing, [])
        }
        let struck = weapon.pierces == true ? candidates : isShotgun ? candidates.filter { $0.shot == nil || $0.distance <= first.distance } : [first]
        state.operatives[me].hits += 1
        let o = state.operatives[me]
        for hit in struck {
            let point = ray.origin + ray.direction * hit.distance
            if let shot = hit.shot {
                state.shots.removeAll { $0.id == shot }
                events.append(.shotDestroyed(at: point))
                state.operatives[me].score += 20
            } else if let foe = hit.foe {
                var damage = Double(weapon.damage(zone: .torso, distance: hit.distance, isSteady: isSteady)) * hit.share * (1 + 0.2 * Double(o.level(.sharpRounds)))
                if isUsing(.radar, o) { damage *= 1.4 }
                if time < o.stimulatedUntil { damage *= 2 }
                events += wound(foe, damage: damage, at: point, zone: hit.zone, from: ray.direction, by: id)
            }
        }
        if state.operatives[me].hits.isMultiple(of: 5), o.level(.arcRounds) > 0, let id = struck.first(where: { $0.foe != nil })?.foe {
            let from = ray.origin + ray.direction * first.distance
            let near = state.foes.filter { $0.id != id && $0.isPresent && ($0.chest - from).length < 2.5 }.sorted { ($0.chest - from).length < ($1.chest - from).length }.prefix(2)
            for other in near {
                events.append(.arc(from: from, to: other.chest))
                events += wound(other.id, damage: 30 * Double(o.level(.arcRounds)), at: other.chest, zone: .legs, from: (other.chest - from).normalized, by: o.id, isBlast: true)
            }
        }
        return (.foe(ray.origin + ray.direction * first.distance), events)
    }

    /// Which part of a body a ray meets first.
    static func strike(_ f: Foe, _ ray: Ray, margin: Double) -> (Foe.Zone, Double)? {
        let r = f.kind.traits.radius * f.scale
        var found: [(Foe.Zone, Double)] = []
        if let d = ray.distance(toSphereAt: f.head, radius: 0.125 * f.scale + margin * 0.4) { found.append((.head, d)) }
        if f.isCrawling {
            if let d = ray.distance(toSegmentFrom: f.position + f.facing * 0.3 + Vec3(0, 0.26, 0), to: f.position - f.facing * 0.55 + Vec3(0, 0.14, 0), radius: 0.2 + margin) { found.append((.body, d)) }
        } else {
            let hip = f.headHeight * 0.55
            if let d = ray.distance(toSegmentFrom: f.position + Vec3(0, hip + r * 0.5, 0), to: f.head - Vec3(0, 0.3, 0), radius: r + margin) { found.append((.body, d)) }
            if let d = ray.distance(toSegmentFrom: f.position + Vec3(0, 0.1, 0), to: f.position + Vec3(0, hip, 0), radius: r * 0.8 + margin) { found.append((.legs, d)) }
        }
        guard let first = found.min(by: { $0.1 < $1.1 }) else { return nil }
        // The weak point lies on the chest, so it wins when the shot goes through it.
        if let weak = f.weakPoint, f.facing.dot(ray.direction) < 0.2, let d = ray.distance(toSphereAt: weak.center, radius: weak.radius + margin * 0.5), d < first.1 + 0.35 { return (.weakPoint, d) }
        // Between chest and head the head counts: it is what people aim at.
        if let head = found.first(where: { $0.0 == .head }), head.1 < first.1 + 0.12 { return head }
        return first
    }

    /// `direction` is where the shot flies to.
    mutating func wound(_ id: Int, damage raw: Double, at point: Vec3, zone: Foe.Zone, from direction: Vec3, by player: PlayerID?, isBlast: Bool = false) -> [OperationEvent] {
        guard let i = state.foes.firstIndex(where: { $0.id == id }), state.foes[i].isPresent else { return [] }
        let f = state.foes[i], t = f.kind.traits
        let isFromFront = f.facing.dot(direction.flat.normalized) < -0.25
        let eye = player.flatMap(state.operative)
        var damage = raw, isArmored = false
        switch zone {
        case .head:
            damage *= 2.4 * t.headArmor + 0.25 * Double(eye?.level(.criticalEye) ?? 0)
            isArmored = t.headArmor < 1
        case .weakPoint: damage *= 1.9 + 0.5 * Double(eye?.level(.criticalEye) ?? 0)
        case .body where isFromFront && !isBlast && !f.isCrawling:
            damage *= t.armor
            isArmored = t.armor < 0.75
        case .body: break
        case .legs: damage *= isBlast ? 1 : 0.75
        }
        if f.activity == .stunned { damage *= 1.3 }
        // Someone who has not noticed anything is defenceless.
        if f.kind.isSoldier, f.awareness == .calm, !isBlast { damage *= 2 }
        state.foes[i].health -= damage
        state.foes[i].hitAt = time
        state.foes[i].hitZone = zone
        state.foes[i].hitYaw = direction.heading
        state.foes[i].spottedUntil = max(f.spottedUntil, time + 4)
        if let player, let me = index(player), time >= state.operatives[me].skillUntil {
            state.operatives[me].skillCharge = min(1, state.operatives[me].skillCharge + min(damage, 150) / 1100 * (1 + 0.4 * Double(state.operatives[me].level(.quickCharge))))
        }
        var events: [OperationEvent] = []
        if let player { events.append(.hit(id: id, at: point, damage: max(1, Int(damage.rounded())), zone: zone, by: player, isArmored: isArmored)) }
        if state.foes[i].health <= 0 { return events + kill(i, by: player, isHeadshot: zone == .head) }

        if f.kind.isSoldier { alert(i, to: player.flatMap(state.operative)?.position) }
        if zone == .legs, f.kind.isInfected, !f.kind.isBoss, !f.isCrawling, f.kind != .bloater {
            minds[id]?.legDamage += damage
            if minds[id]?.legDamage ?? 0 > f.maxHealth * 0.45 {
                state.foes[i].isCrawling = true
                stun(i, for: 0.8)
                events.append(.crippled(id: id, at: f.position + Vec3(0, 0.4, 0)))
            }
        } else if damage > f.maxHealth * 0.45, !f.kind.isBoss, f.activity != .stunned {
            stun(i, for: 0.7)
        } else if f.activity == .screaming, damage > 12 {
            // Can be silenced in time.
            stun(i, for: 1)
            let later = time + 5
            minds[id]?.nextAttack = later
        }
        return events
    }

    private mutating func kill(_ i: Int, by player: PlayerID?, isHeadshot: Bool) -> [OperationEvent] {
        let f = state.foes[i], t = f.kind.traits
        begin(i, .dead, for: f.kind.isBoss ? 6 : 4)
        state.foes[i].health = 0
        state.foes[i].pace = 0
        let worth = Int((Double(t.coins) * (f.isElite ? 2 : 1) * difficulty.coins).rounded())
        for j in state.operatives.indices {
            // The whole team is paid, so nobody has to race for the last shot.
            state.operatives[j].coins += worth
            if state.operatives[j].id == player {
                state.operatives[j].kills += 1
                state.operatives[j].score += Int(Double(t.score) * (f.isElite ? 2 : 1) * (isHeadshot ? 1.5 : 1))
            }
        }
        var events: [OperationEvent] = [.died(id: f.id, kind: f.kind, at: f.chest, by: player, isHeadshot: isHeadshot)]
        if let player, let me = index(player), state.operatives[me].level(.leech) > 0 { _ = heal(me, 3 * Double(state.operatives[me].level(.leech))) }
        if f.kind == .bloater {
            events += explode(at: f.chest, radius: 1.6, damage: 110, by: player)
            addHazard(.poison, at: f.position, radius: 1.1, for: 7)
            for o in state.operatives where (o.position - f.position).flat.length < 1.2 { events += hurt(o.id, 14, from: f.chest) }
        }
        if let player, let me = index(player), state.operatives[me].level(.blastRounds) > 0 {
            let level = Double(state.operatives[me].level(.blastRounds))
            events += explode(at: f.chest, radius: 0.9 + 0.1 * level, damage: 35 * level, by: player)
        }
        if f.kind.isBoss {
            for _ in 0..<3 { maybeDrop(at: f.position) }
        } else {
            maybeDrop(at: f.position)
        }
        return events
    }

    /// Hurts foes only.
    mutating func explode(at center: Vec3, radius: Double, damage: Double, by player: PlayerID?) -> [OperationEvent] {
        var events: [OperationEvent] = [.explosion(at: center, radius: radius)]
        hear(center, radius: 12)
        let reached = state.foes.filter { $0.isPresent && $0.health > 0 }.compactMap { f -> (Int, Double)? in
            let d = min((f.chest - center).length, (f.position + Vec3(0, 0.3, 0) - center).length)
            return d < radius + f.kind.traits.radius ? (f.id, d) : nil
        }
        for (id, d) in reached {
            guard let f = state.foes.first(where: { $0.id == id }), f.isPresent else { continue }
            events += wound(id, damage: damage * (1 - 0.65 * max(0, d - 0.5) / radius), at: f.chest, zone: .body, from: (f.position - center).flat.normalized, by: player, isBlast: true)
        }
        return events
    }
}
