import Foundation
import Observation
import StrikeCore

/// What the HUD needs to know about the weapon. Published only when it changes.
struct WeaponDisplay: Equatable {
    var weapon: WeaponDefinition
    var ammo: AmmoCount
    var other: WeaponID?
    var isReloading = false
    var isEmpty = false
    var isReady = false
    /// 0...1 in steps, nil when not reloading.
    var reloadProgress: Double?

    var isLow: Bool { ammo.magazine > 0 && Double(ammo.magazine) <= Double(weapon.magazineSize) * 0.25 }
}

/// Runs the local weapon: input, state machine, animation, sound and haptics.
@MainActor
@Observable
final class WeaponController {
    private(set) var display: WeaponDisplay
    /// 0 = hip, 1 = aimed. Drives the zoom.
    private(set) var aim = 0.0
    var isAiming = false

    @ObservationIgnored var onShot: ((WeaponDefinition, TimeInterval) -> Void)?
    @ObservationIgnored var onEvent: ((WeaponEvent, TimeInterval) -> Void)?
    @ObservationIgnored private var machine: WeaponStateMachine
    @ObservationIgnored private var animator: WeaponAnimator
    @ObservationIgnored private var isTriggerHeld = false
    @ObservationIgnored private let scene: GameScene
    @ObservationIgnored private let audio: AudioPlayer
    @ObservationIgnored private let haptics: HapticsPlayer
    @ObservationIgnored var settings: GameSettings
    @ObservationIgnored private var playedMagazineIn = true

    init(loadout: Loadout, scene: GameScene, audio: AudioPlayer, haptics: HapticsPlayer, settings: GameSettings) {
        let machine = WeaponStateMachine(loadout: loadout, now: GameClock.now)
        self.machine = machine
        self.scene = scene
        self.audio = audio
        self.haptics = haptics
        self.settings = settings
        animator = WeaponAnimator(definition: machine.definition)
        display = Self.makeDisplay(machine, now: GameClock.now)
    }

    // MARK: Input

    func pressTrigger() {
        isTriggerHeld = true
        fire(now: GameClock.now)
    }

    func releaseTrigger() { isTriggerHeld = false }

    func reload() { handle(machine.reload(now: GameClock.now), now: GameClock.now) }

    func switchWeapon() {
        guard let other = display.other else { return }
        handle(machine.switchWeapon(to: other, now: GameClock.now), now: GameClock.now)
    }

    // MARK: Match state

    func setEnabled(_ enabled: Bool) {
        if !enabled { isTriggerHeld = false }
        machine.setDisabled(!enabled)
    }

    func eliminate() {
        isTriggerHeld = false
        isAiming = false
        machine.eliminate()
    }

    var loadout: Loadout { machine.loadout }

    func respawn(with loadout: Loadout? = nil) {
        isTriggerHeld = false
        machine.respawn(with: loadout, now: GameClock.now)
        animatorWeapon = machine.current
        animator = WeaponAnimator(definition: machine.definition)
        scene.showWeapon(machine.current)
    }

    func applySync(weapon: WeaponID, ammo: AmmoCount) { machine.applySync(weapon: weapon, ammo: ammo) }

    // MARK: Frame

    func update(_ frame: GameScene.Frame) {
        handle(machine.update(now: frame.now), now: frame.now)
        if isTriggerHeld, machine.definition.isAutomatic { fire(now: frame.now) }
        playReloadSound(now: frame.now)

        let pose = animator.update(.init(state: machine.state, isAiming: isAiming, cameraYawRate: frame.yawRate,
                                         cameraPitchRate: frame.pitchRate, reducedMotion: settings.reducedMotion,
                                         swayScale: settings.swaySensitivity), now: frame.now, dt: frame.dt)
        scene.applyWeaponPose(pose, dt: frame.dt)
        if abs(pose.aim - aim) > 0.001 { aim = pose.aim }
        let new = Self.makeDisplay(machine, now: frame.now)
        if new != display { display = new }
    }

    private func fire(now: TimeInterval) {
        // An empty weapon reloads instead of clicking forever while the trigger is held.
        let events = machine.fire(now: now)
        handle(events, now: now)
        if events.contains(where: { if case .dryFire = $0 { true } else { false } }) {
            handle(machine.reload(now: now), now: now)
        }
    }

    private func handle(_ events: [WeaponEvent], now: TimeInterval) {
        for event in events {
            switch event {
            case .fired(let id, _):
                animator.fire(reducedMotion: settings.reducedMotion)
                audio.play(.shot(id))
                haptics.play(.fire(heavy: machine.definition.isHeavy))
                onShot?(machine.definition, now)
            case .dryFire:
                audio.play(.dryFire)
            case .reloadStarted:
                playedMagazineIn = false
                audio.play(.magazineOut)
            case .reloadCompleted:
                audio.play(.reloadComplete)
                haptics.play(.reloadComplete)
            case .reloadCancelled:
                playedMagazineIn = true
            case .switchStarted:
                audio.play(.weaponSwitch)
            case .equipped(let id):
                scene.showWeapon(id)
            }
            onEvent?(event, now)
        }
        // The new model appears as soon as the old one is lowered.
        if case .equipping = machine.state {
            if animatorWeapon != machine.current {
                animatorWeapon = machine.current
                animator = WeaponAnimator(definition: machine.definition)
            }
            scene.showWeapon(machine.current)
        }
    }
    @ObservationIgnored private var animatorWeapon: WeaponID?

    private func playReloadSound(now: TimeInterval) {
        guard !playedMagazineIn, let progress = machine.reloadProgress(now: now), progress > 0.76 else { return }
        playedMagazineIn = true
        audio.play(.magazineIn)
    }

    private static func makeDisplay(_ machine: WeaponStateMachine, now: TimeInterval) -> WeaponDisplay {
        var display = WeaponDisplay(weapon: machine.definition, ammo: machine.currentAmmo,
                                    other: machine.loadout.weapons.first { $0 != machine.current })
        display.isEmpty = machine.state == .empty
        switch machine.state {
        case .idle, .firing: display.isReady = true
        case .reloading:
            display.isReloading = true
            display.reloadProgress = machine.reloadProgress(now: now).map { ($0 * 40).rounded() / 40 }
        default: break
        }
        return display
    }
}
