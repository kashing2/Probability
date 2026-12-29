import Foundation
import Observation
import StrikeCore
import SwiftUI

/// What the HUD needs to know about the weapon. Published only when it changes.
struct WeaponDisplay: Equatable {
    var weapon: WeaponDefinition
    var ammo: AmmoCount
    var other: WeaponID?
    var isReloading = false
    var isEmpty = false
    var isReady = false
    var isOverheated = false
    var isOvercharged = false
    /// 0...1 in steps, nil when not reloading.
    var reloadProgress: Double?
    /// Where on that scale a second press finishes the reload.
    var quickRange: ClosedRange<Double>?
    /// 0...1 in steps, nil for weapons that do not heat up.
    var heat: Double?

    var isLow: Bool { ammo.magazine > 0 && Double(ammo.magazine) <= Double(weapon.magazineSize) * 0.25 }
}

/// A shot leaving the weapon.
struct FiredShot {
    var weapon: WeaponDefinition
    var at: TimeInterval
    /// 0...1 when it was fired.
    var spread: Double
    var isSteady: Bool
}

/// Runs the local weapon: input, state machine, animation, sound and haptics.
@MainActor
@Observable
final class WeaponController {
    private(set) var display: WeaponDisplay
    /// 0 = hip, 1 = aimed. Drives the sights.
    private(set) var aim = 0.0
    private(set) var spread = 0.0
    private(set) var steadiness: Double?
    var isAiming = false
    /// How the last attempt at a timed reload went, for a moment.
    private(set) var quickResult: Bool?

    @ObservationIgnored var onShot: ((FiredShot) -> Void)?
    @ObservationIgnored var onEvent: ((WeaponEvent, TimeInterval) -> Void)?
    @ObservationIgnored private var machine: WeaponStateMachine
    @ObservationIgnored private var animator: WeaponAnimator
    @ObservationIgnored private var isTriggerHeld = false
    @ObservationIgnored private let scene: GameScene
    @ObservationIgnored private let audio: AudioPlayer
    @ObservationIgnored private let haptics: HapticsPlayer
    @ObservationIgnored var settings: GameSettings
    @ObservationIgnored private var playedMagazineIn = true
    @ObservationIgnored private var quickResultUntil: TimeInterval = 0
    /// When a hand-worked bolt throws out the casing.
    @ObservationIgnored private var cyclesAt: TimeInterval?

    init(loadout: Loadout, scene: GameScene, audio: AudioPlayer, haptics: HapticsPlayer, settings: GameSettings) {
        let machine = WeaponStateMachine(loadout: loadout, now: GameClock.now)
        self.machine = machine
        self.scene = scene
        self.audio = audio
        self.haptics = haptics
        self.settings = settings
        animator = WeaponAnimator(definition: machine.definition)
        display = Self.makeDisplay(machine, now: GameClock.now)
        scene.setFittings(loadout)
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
        scene.setFittings(machine.loadout)
        animatorWeapon = machine.current
        animator = WeaponAnimator(definition: machine.definition)
        scene.showWeapon(machine.current)
    }

    func applySync(weapon: WeaponID, ammo: AmmoCount) { machine.applySync(weapon: weapon, ammo: ammo) }

    /// Faster fire without using ammunition.
    func overcharge(for duration: TimeInterval) { machine.overcharge(until: GameClock.now + duration) }

    func refill() { machine.refill() }

    /// Hits and blasts nearby shake the weapon. Never the aim.
    func knock(_ strength: Double) { animator.knock(strength, reducedMotion: settings.reducedMotion) }

    // MARK: Frame

    func update(_ frame: GameScene.Frame) {
        handle(machine.update(now: frame.now), now: frame.now)
        machine.setAiming(isAiming && aim > 0, now: frame.now)
        if isTriggerHeld, machine.definition.isAutomatic { fire(now: frame.now) }
        if quickResult != nil, frame.now > quickResultUntil { quickResult = nil }
        playReloadSound(now: frame.now)
        if let at = cyclesAt, frame.now >= at {
            cyclesAt = nil
            audio.play(.boltAction)
            haptics.play(.bolt)
            scene.ejectCasing()
        }

        let pose = animator.update(.init(state: machine.state, isAiming: isAiming, cameraYawRate: frame.yawRate,
                                         cameraPitchRate: frame.pitchRate, reducedMotion: settings.reducedMotion,
                                         swayScale: settings.swaySensitivity), now: frame.now, dt: frame.dt)
        scene.applyWeaponPose(pose, of: machine.definition, reticle: UIColor(settings.reticleColor.color), dt: frame.dt)
        if case .overheated = machine.state { scene.smokeFromMuzzle() }
        if abs(pose.aim - aim) > 0.001 { aim = pose.aim }
        let newSpread = (machine.spreadLevel(now: frame.now) * 12).rounded() / 12
        if newSpread != spread { spread = newSpread }
        let newSteadiness = machine.steadiness(now: frame.now).map { ($0 * 20).rounded(.down) / 20 }
        if newSteadiness != steadiness { steadiness = newSteadiness }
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
                let weapon = machine.definition
                animator.fire(reducedMotion: settings.reducedMotion)
                audio.play(.shot(id), gain: isSilenced ? 0.45 : 1)
                haptics.play(.fire(id))
                if weapon.isManuallyCycled == true { cyclesAt = now + weapon.fireInterval * 0.42 } else { scene.ejectCasing() }
                onShot?(FiredShot(weapon: weapon, at: now, spread: machine.spreadLevel(now: now), isSteady: machine.wasSteady))
            case .dryFire:
                audio.play(.dryFire)
            case .reloadStarted:
                playedMagazineIn = false
                if machine.definition.loadsSingly != true { audio.play(.magazineOut) }
            case .roundLoaded:
                audio.play(.shellIn, gain: 0.8)
                haptics.play(.roundLoaded)
            case .reloadCompleted:
                audio.play(.reloadComplete)
                haptics.play(.reloadComplete)
            case .reloadCancelled:
                playedMagazineIn = true
            case .reloadPerfected:
                playedMagazineIn = true
                audio.play(.perfectReload)
                haptics.play(.weakPoint)
                animator.knock(-1.2, reducedMotion: settings.reducedMotion)
                show(quick: true, now: now)
            case .reloadJammed:
                audio.play(.dryFire)
                haptics.play(.overheated)
                animator.knock(1, reducedMotion: settings.reducedMotion)
                show(quick: false, now: now)
            case .overheated:
                audio.play(.overheat)
                haptics.play(.overheated)
            case .cooledDown:
                audio.play(.boltAction, gain: 0.7)
            case .switchStarted:
                cyclesAt = nil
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

    private func show(quick isPerfect: Bool, now: TimeInterval) {
        quickResult = isPerfect
        quickResultUntil = now + 0.8
    }

    private var isSilenced: Bool { machine.loadout[fitting: machine.current][.muzzle] == .suppressor }

    private func playReloadSound(now: TimeInterval) {
        guard !playedMagazineIn, machine.definition.loadsSingly != true,
              let progress = machine.reloadProgress(now: now), progress > 0.76 else { return }
        playedMagazineIn = true
        audio.play(.magazineIn)
    }

    private static func makeDisplay(_ machine: WeaponStateMachine, now: TimeInterval) -> WeaponDisplay {
        var display = WeaponDisplay(weapon: machine.definition, ammo: machine.currentAmmo,
                                    other: machine.loadout.weapons.first { $0 != machine.current })
        display.isEmpty = machine.state == .empty
        display.isOvercharged = machine.isOvercharged(now: now)
        if machine.definition.heat != nil { display.heat = (machine.heatLevel(now: now) * 24).rounded() / 24 }
        switch machine.state {
        case .idle, .firing: display.isReady = true
        case .overheated: display.isOverheated = true
        case .reloading:
            display.isReloading = true
            display.reloadProgress = machine.reloadProgress(now: now).map { ($0 * 60).rounded() / 60 }
            display.quickRange = machine.quickReloadRange
        default: break
        }
        return display
    }
}
