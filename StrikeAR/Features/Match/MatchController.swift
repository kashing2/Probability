import CoreGraphics
import Foundation
import Observation
import StrikeCore

struct FeedEntry: Identifiable, Equatable {
    let id: Int
    var shooter: String
    var target: String
    var weapon: String
    var expiresAt: TimeInterval
}

/// Connects camera tracking, the local weapon and the room during a match.
@MainActor
@Observable
final class MatchController {
    private(set) var feedback: ShotFeedback?
    private(set) var isFiring = false
    private(set) var feed: [FeedEntry] = []
    /// 0...1, fades after each hit taken.
    private(set) var damageFlash = 0.0
    /// Where recent attackers are, in view or not.
    private(set) var damageHints: [DamageDirections.Hint] = []
    private(set) var secondsLeft = 0
    private(set) var countdown: Int?
    private(set) var respawnIn: Int?
    private(set) var isLoaded = false
    /// Name of the confirmed player under the reticle.
    private(set) var targetLabel: (name: String, isFriendly: Bool)?
    /// Players whose phones cannot be located, so they cannot be hit right now.
    private(set) var unlinked: [String] = []
    let scene: GameScene
    let weapon: WeaponController
    let room: RoomSession

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var resolver = HitResolver()
    @ObservationIgnored private var damageDirections = DamageDirections()
    @ObservationIgnored private var viewpoint = (position: Vec3.zero, yaw: 0.0)
    @ObservationIgnored private var shotID: UInt32
    @ObservationIgnored private var feedbackUntil: TimeInterval = 0
    @ObservationIgnored private var firingUntil: TimeInterval = 0
    @ObservationIgnored private var nextFeedID = 0
    @ObservationIgnored private var wasAlive = true
    @ObservationIgnored private var lastLabelAt: TimeInterval = 0
    @ObservationIgnored private var lastLowHealthAt: TimeInterval = 0
    @ObservationIgnored private var configuredRoster: [RosterEntry] = []
    @ObservationIgnored private var lastReport: (links: Set<PlayerID>, at: TimeInterval) = ([], 0)

    init(app: AppModel, room: RoomSession) {
        self.app = app
        self.room = room
        // IDs must stay unique if this controller is rebuilt mid-match after a reconnect.
        shotID = UInt32.random(in: 0..<1_000_000) * 1000
        scene = app.scene(for: room)
        weapon = WeaponController(loadout: room.localState?.loadout ?? app.profile.loadout, scene: scene,
                                  audio: app.audio, haptics: app.haptics, settings: app.settings)
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
        configureTracking()
        scene.beginMatch { [weak self] in self?.update($0) }
        weapon.onShot = { [weak self] in self?.fire($0, $1) }
        weapon.onEvent = { [weak self] in self?.forward($0, $1) }
        weapon.setEnabled(false)
        app.currentMatch = self
    }

    func load() async {
        room.onMatchEvent = { [weak self] in self?.handle($0) }
        await scene.preload((room.localState?.loadout ?? app.profile.loadout).weapons)
        guard app.currentMatch === self else { return }
        scene.showWeapon(weapon.display.weapon.id)
        isLoaded = true
    }

    func stop() {
        // After a rescan the next match may already be running when this one leaves the screen.
        guard app.currentMatch === self else { return }
        app.currentMatch = nil
        scene.endMatch()
        room.onMatchEvent = nil
    }

    // MARK: Linking phones

    private func configureTracking() {
        guard let roster = room.lobby?.roster, roster != configuredRoster else { return }
        configuredRoster = roster
        let spaces = roster.reduce(into: [PlayerID: UUID]()) { $0[$1.id] = $1.space }
        scene.tracking.configure(players: Set(roster.map(\.id)), spaces: spaces, localPlayer: room.playerID)
    }

    /// Repeats once a second, because messages are lost while reconnecting.
    private func updateLinks(now: TimeInterval) {
        configureTracking()
        let links = scene.tracking.linkedPlayers
        let missing = (room.snapshot?.players ?? []).filter {
            $0.id != room.playerID && $0.isConnected && !$0.hasForfeited && !links.contains($0.id)
        }.map(\.nickname)
        if missing != unlinked { unlinked = missing }
        guard room.status == .connected, now - lastReport.at > 1 || links != lastReport.links else { return }
        lastReport = (links, now)
        if let space = scene.space, room.localEntry?.space != space { room.announceSpace(space) }
        if case .linking = room.snapshot?.phase { room.reportLinks(links) }
    }

    /// Settings can change while playing, and heat can lower the quality.
    func applySettings() {
        weapon.settings = app.settings
        scene.apply(app.performance.profile(for: app.settings.quality), settings: app.settings)
    }

    var names: [PlayerID: String] {
        Dictionary(uniqueKeysWithValues: (room.snapshot?.players ?? []).map { ($0.id, $0.nickname) })
    }

    // MARK: Shooting

    private func fire(_ definition: WeaponDefinition, _ now: TimeInterval) {
        firingUntil = now + 0.1
        if !isFiring { isFiring = true }
        shotID += 1
        let resolution = resolve(now: now)
        var claim: HitClaim?
        switch resolution {
        case .hit(let hit):
            claim = hit
            // Only the host can confirm; until then this is a pending mark.
            show(.pending, now)
            scene.launchTracer(to: scene.aimRay.map { $0.origin + $0.direction * (hit.distance ?? 4) })
        case .miss: block("MISS", now)
        case .unidentifiedTarget: block("NOT IDENTIFIED", now)
        case .ambiguousTarget: block("TARGETS OVERLAP", now)
        case .obstructed: block("OBSTRUCTED", now)
        case .trackingUnavailable:
            show(.trackingUnavailable, now)
            scene.launchTracer(to: nil)
        }
        room.reportShot(ShotReport(shotID: shotID, weapon: definition.id, firedAt: room.hostTime(now), claim: claim))
    }

    private func resolve(now: TimeInterval) -> ShotResolution {
        if scene.status.warning?.blocksShooting == true { return .trackingUnavailable }
        let reticle = scene.mapper.tracking(fromScreen: scene.reticlePoint)
        return resolver.resolve(reticle: reticle, snapshot: scene.tracking.snapshot,
                                reticleDepth: scene.tracking.depth(at: reticle), now: now)
    }

    private func block(_ reason: String, _ now: TimeInterval) {
        show(.blocked(reason), now)
        scene.launchTracer(to: nil)
    }

    private func forward(_ event: WeaponEvent, _ now: TimeInterval) {
        switch event {
        case .reloadStarted(let id, _): room.reportReload(id, at: now)
        case .reloadCancelled(let id): room.reportReloadCancelled(id, at: now)
        default: break
        }
    }

    // MARK: Authoritative events

    private func handle(_ event: MatchEvent) {
        let now = GameClock.now
        let me = room.playerID
        switch event {
        case .damage(let shooter, let target, let weaponID, let amount, _, let remaining):
            if shooter == me {
                show(.confirmed(damage: amount), now)
                app.audio.play(.hitConfirm)
                app.haptics.play(.hitConfirmed)
            }
            if target == me {
                damageFlash = 1
                damageDirections.add(shooter, at: now)
                updateDamageHints(now: now)
                // Heard from where the shot came, quieter than the player's own weapon.
                let pan = damageHints.first { $0.id == shooter }.map { sin($0.angle) } ?? 0
                app.audio.play(.shot(weaponID), gain: 0.55, pan: pan)
                app.audio.play(.damageTaken, pan: pan)
                app.haptics.play(remaining > 0 && remaining <= 30 ? .lowHealth : .damage)
            }
        case .elimination(let shooter, let target, let weaponID, _):
            addFeed(shooter, target, weaponID, now)
            if shooter == me {
                show(.eliminated, now)
                app.audio.play(.elimination)
            }
            if target == me { weapon.eliminate() }
        case .respawn(let id) where id == me:
            weapon.respawn()
            damageFlash = 0
            damageDirections.removeAll()
        case .shotRejected(_, _, let reason):
            if let text = Self.explain(reason) { show(.blocked(text), now) }
        case .ammoSync(_, let id, let ammo):
            weapon.applySync(weapon: id, ammo: ammo)
        case .phaseChanged(.active):
            app.audio.play(.matchStart)
        default:
            break
        }
    }

    private static func explain(_ reason: ShotRejection) -> String? {
        switch reason {
        case .targetProtected: "PROTECTED"
        case .friendlyFire: "TEAMMATE"
        case .targetEliminated: "ALREADY DOWN"
        case .lowConfidence, .staleTracking: "NOT CONFIRMED"
        default: nil
        }
    }

    private func addFeed(_ shooter: PlayerID, _ target: PlayerID, _ weaponID: WeaponID, _ now: TimeInterval) {
        nextFeedID += 1
        let names = names
        feed.append(FeedEntry(id: nextFeedID, shooter: names[shooter] ?? "?", target: names[target] ?? "?",
                              weapon: WeaponCatalog.standard[weaponID].name, expiresAt: now + 5))
        if feed.count > 4 { feed.removeFirst() }
    }

    /// Follows the attackers while the player turns towards them.
    private func updateDamageHints(now: TimeInterval) {
        let hints = damageDirections.hints(phones: scene.tracking.snapshot.phones, from: viewpoint.position, yaw: viewpoint.yaw, now: now)
        if hints != damageHints { damageHints = hints }
    }

    // MARK: Frame

    private func update(_ frame: GameScene.Frame) {
        syncWithMatch(now: frame.now)
        weapon.update(frame)
        if feedback != nil, frame.now > feedbackUntil { feedback = nil }
        if isFiring, frame.now > firingUntil { isFiring = false }
        if damageFlash > 0 {
            damageFlash = max(0, damageFlash - frame.dt * 1.4)
        }
        viewpoint = (frame.cameraPosition, frame.cameraYaw)
        updateDamageHints(now: frame.now)
        if let oldest = feed.first, frame.now > oldest.expiresAt { feed.removeFirst() }
        if frame.now - lastLabelAt > 0.1 {
            lastLabelAt = frame.now
            updateTargetLabel(now: frame.now)
            updateLinks(now: frame.now)
        }
    }

    private func syncWithMatch(now: TimeInterval) {
        guard let snapshot = room.snapshot else { return }
        let hostNow = room.hostNow
        switch snapshot.phase {
        case .countdown(let startsAt):
            let left = max(1, Int((startsAt - hostNow).rounded(.up)))
            if countdown != left {
                countdown = left
                app.audio.play(.countdownTick)
            }
        case .active(let endsAt):
            if countdown != nil { countdown = nil }
            setSeconds(Int(max(0, endsAt - hostNow).rounded(.up)))
        case .paused(let remaining):
            setSeconds(Int(remaining.rounded(.up)))
        case .lobby, .linking, .ended:
            break
        }

        // The snapshot is the source of truth; events only make changes feel immediate.
        let isAlive = room.localState?.isAlive ?? true
        if wasAlive, !isAlive { weapon.eliminate() }
        if !wasAlive, isAlive { weapon.respawn() }
        wasAlive = isAlive
        if isAlive { weapon.setEnabled(snapshot.phase.isActive && isLoaded && room.status == .connected) }

        let wait = room.localState?.respawnAt.map { max(1, Int(($0 - hostNow).rounded(.up))) }
        if wait != respawnIn { respawnIn = wait }

        if let me = room.localState, isAlive, me.health <= 30, snapshot.phase.isActive, now - lastLowHealthAt > 1.6 {
            lastLowHealthAt = now
            app.audio.play(.lowHealth, gain: 0.6)
        }
    }

    private func setSeconds(_ value: Int) { if value != secondsLeft { secondsLeft = value } }

    private func updateTargetLabel(now: TimeInterval) {
        var label: (name: String, isFriendly: Bool)?
        if case .hit(let claim) = resolve(now: now), let state = room.snapshot?.player(claim.target) {
            let isTeam = room.snapshot?.config.mode.isTeamBased == true
            label = (state.nickname, isTeam && state.team == room.localState?.team)
        }
        if label?.name != targetLabel?.name || label?.isFriendly != targetLabel?.isFriendly { targetLabel = label }
    }

    private func show(_ new: ShotFeedback, _ now: TimeInterval) {
        feedback = new
        feedbackUntil = now + new.duration
    }
}
