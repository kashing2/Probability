import StrikeCore
import SwiftUI

struct ReticleView: View {
    let style: ReticleStyle
    let color: Color
    /// Spreads the lines while firing. Cosmetic: shots always go to the exact centre.
    var isActive = false
    /// 0...1
    var aim = 0.0
    /// Colour of the confirmed player under the reticle. Tells that a shot would count; aiming stays manual.
    var target: Color?

    var body: some View {
        ZStack {
            if target != nil {
                ForEach(0..<4, id: \.self) { i in
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: ui(8))); p.addLine(to: .zero); p.addLine(to: CGPoint(x: ui(8), y: 0))
                    }
                    .stroke(lineWidth: ui(2)).frame(width: ui(8), height: ui(8)).offset(x: ui(-22), y: ui(-22)).rotationEffect(.degrees(Double(i) * 90))
                }
            }
            switch style {
            case .cross:
                ForEach(0..<4, id: \.self) { i in
                    Rectangle().frame(width: ui(2), height: ui(9)).offset(y: ui(-(isActive ? 15 : 10) + aim * 4)).rotationEffect(.degrees(Double(i) * 90))
                }
                Circle().frame(width: ui(2.5), height: ui(2.5))
            case .circleDot:
                Circle().stroke(lineWidth: ui(1.6)).frame(width: ui(isActive ? 34 : 26), height: ui(isActive ? 34 : 26))
                Circle().frame(width: ui(3.5), height: ui(3.5))
            case .chevron:
                Path { p in
                    p.move(to: CGPoint(x: 0, y: ui(10))); p.addLine(to: CGPoint(x: ui(9), y: 0)); p.addLine(to: CGPoint(x: ui(18), y: ui(10)))
                }
                .stroke(lineWidth: ui(2)).frame(width: ui(18), height: ui(10)).offset(y: ui(5))
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Rectangle().frame(width: ui(16), height: ui(1.5)).offset(x: ui(side * (isActive ? 28 : 24)))
                }
            case .dot:
                Circle().frame(width: ui(5), height: ui(5))
                Circle().stroke(lineWidth: ui(1)).frame(width: ui(13), height: ui(13)).opacity(0.5)
            }
        }
        .foregroundStyle(target ?? color)
        .shadow(color: .black.opacity(0.8), radius: ui(1))
        .animation(.easeOut(duration: 0.08), value: isActive)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// What happened to the most recent shot.
enum ShotFeedback: Equatable {
    case pending
    case confirmed(damage: Int)
    case eliminated
    case blocked(String)
    case trackingUnavailable

    var duration: TimeInterval {
        switch self {
        case .pending: 0.6
        case .confirmed: 0.35
        case .eliminated: 0.9
        case .blocked, .trackingUnavailable: 0.8
        }
    }
}

struct HitMarkerView: View {
    let feedback: ShotFeedback?

    var body: some View {
        ZStack {
            switch feedback {
            case .pending: cross(Palette.muted.opacity(0.7), 12, 1.5)
            case .confirmed(let damage):
                cross(Palette.warmWhite, 16, 2.5)
                Text("\(damage)").font(.numeric(17)).foregroundStyle(Palette.warmWhite).offset(x: ui(38), y: ui(-22))
            case .eliminated:
                cross(Palette.damage, 21, 3.5)
                Text("ELIMINATED").font(.display(20)).foregroundStyle(Palette.damage).offset(y: ui(52))
            case .blocked(let reason): Text(reason).font(.label(13, weight: .bold)).foregroundStyle(Palette.muted).offset(y: ui(46))
            case .trackingUnavailable: Text("NO TRACKING").font(.label(13, weight: .bold)).foregroundStyle(Palette.amber).offset(y: ui(46))
            case nil: EmptyView()
            }
        }
        .shadow(color: .black.opacity(0.7), radius: ui(2))
        .allowsHitTesting(false)
    }

    private func cross(_ color: Color, _ radius: CGFloat, _ width: CGFloat) -> some View {
        ForEach(0..<4, id: \.self) { i in
            Capsule().fill(color).frame(width: ui(width), height: ui(9)).offset(y: ui(-radius)).rotationEffect(.degrees(45 + Double(i) * 90))
        }
    }
}

struct HealthBar: View {
    let health: Int
    let maximum: Int

    private var fraction: Double { maximum > 0 ? min(1, max(0, Double(health) / Double(maximum))) : 0 }
    private var isLow: Bool { fraction <= 0.3 }

    var body: some View {
        HStack(spacing: ui(10)) {
            Text("\(health)").font(.numeric(26)).foregroundStyle(isLow ? Palette.damage : Palette.warmWhite).frame(width: ui(46), alignment: .trailing)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Palette.obsidian.opacity(0.6))
                    Rectangle().fill(isLow ? Palette.damage : Palette.warmWhite).frame(width: proxy.size.width * fraction)
                    HStack(spacing: 0) {
                        ForEach(1..<4, id: \.self) { _ in
                            Spacer()
                            Rectangle().fill(Palette.obsidian.opacity(0.7)).frame(width: ui(2))
                        }
                        Spacer()
                    }
                }
            }
            .frame(width: ui(170), height: ui(9))
            .animation(.easeOut(duration: 0.2), value: health)
        }
        .accessibilityElement()
        .accessibilityLabel("Health")
        .accessibilityValue("\(health) of \(maximum)")
    }
}

struct AmmoView: View {
    let display: WeaponDisplay

    private var tint: Color {
        display.ammo.magazine == 0 ? Palette.damage : display.isLow ? Palette.amber : Palette.warmWhite
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: ui(6)) {
                Text(display.weapon.name).font(.label(13, weight: .bold)).foregroundStyle(Palette.muted)
                if display.isReloading { Text("RELOADING").font(.label(12, weight: .bold)).foregroundStyle(Palette.amber) }
                else if display.isLow { Text("LOW").font(.label(12, weight: .bold)).foregroundStyle(Palette.amber) }
            }
            HStack(alignment: .firstTextBaseline, spacing: ui(5)) {
                Text("\(display.ammo.magazine)").font(.numeric(38)).foregroundStyle(tint).contentTransition(.numericText())
                    .accessibilityIdentifier("AMMO")
                Text("/ \(display.weapon.infiniteReserve ? "∞" : String(display.ammo.reserve))").font(.numeric(18)).foregroundStyle(Palette.muted)
            }
        }
        .shadow(color: .black.opacity(0.7), radius: ui(2))
        .accessibilityElement(children: .contain)
    }
}

/// Fires on touch-down and keeps reporting until release.
struct TriggerButton: View {
    let onPress: () -> Void
    let onRelease: () -> Void
    @State private var isPressed = false

    var body: some View {
        ZStack {
            Circle().fill(Palette.damage.opacity(isPressed ? 0.75 : 0.42))
            Circle().strokeBorder(Palette.warmWhite.opacity(0.85), lineWidth: ui(2))
            GameIconView(icon: .fire).padding(ui(20))
        }
        .frame(width: ui(84), height: ui(84))
        .scaleEffect(isPressed ? 0.94 : 1)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                guard !isPressed else { return }
                isPressed = true
                onPress()
            }
            .onEnded { _ in release() })
        // A cancelled gesture never ends, which would leave the trigger held.
        .onDisappear { release() }
        .accessibilityElement()
        .accessibilityLabel("Fire")
        .accessibilityIdentifier("FIRE")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            onPress()
            onRelease()
        }
    }

    private func release() {
        guard isPressed else { return }
        isPressed = false
        onRelease()
    }
}

struct HUDButton: View {
    let icon: GameIcon
    let label: String
    var isActive = false
    /// 0...1 ring around the button.
    var progress: Double?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(isActive ? Palette.amber.opacity(0.85) : Palette.gunmetal.opacity(0.6))
                Circle().strokeBorder(Palette.warmWhite.opacity(0.6), lineWidth: ui(1.5))
                if let progress {
                    Circle().trim(from: 0, to: progress).stroke(Palette.amber, lineWidth: ui(4)).rotationEffect(.degrees(-90)).padding(ui(2))
                }
                GameIconView(icon: icon).padding(ui(15)).foregroundStyle(isActive ? Palette.obsidian : Palette.warmWhite)
            }
            .frame(width: ui(58), height: ui(58))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(label.uppercased())
    }
}

/// The four combat controls, placed by the player's layout.
struct CombatControls: View {
    let weapon: WeaponController
    let settings: GameSettings

    var body: some View {
        GeometryReader { proxy in
            place(.fire, in: proxy.size) { TriggerButton(onPress: weapon.pressTrigger, onRelease: weapon.releaseTrigger) }
            place(.aim, in: proxy.size) {
                HUDButton(icon: .aim, label: "Aim", isActive: weapon.isAiming) { weapon.isAiming.toggle() }
            }
            place(.reload, in: proxy.size) {
                HUDButton(icon: .reload, label: "Reload", progress: weapon.display.reloadProgress, action: weapon.reload)
            }
            if weapon.display.other != nil {
                place(.switchWeapon, in: proxy.size) { HUDButton(icon: .swap, label: "Switch", action: weapon.switchWeapon) }
            }
        }
        .opacity(settings.hud.opacity)
    }

    private func place(_ element: HUDElement, in size: CGSize, @ViewBuilder content: () -> some View) -> some View {
        let p = settings.hud.placement(for: element, leftHanded: settings.leftHanded)
        return content().scaleEffect(p.scale).position(x: size.width * p.x, y: size.height * p.y)
    }
}

/// Camera picture plus reticle, magnified together while aiming.
struct SightView<Overlay: View>: View {
    let scene: GameScene
    let weapon: WeaponController
    let settings: GameSettings
    var isActive = false
    var target: Color?
    @ViewBuilder var overlay: Overlay

    var body: some View {
        ZStack {
            ZStack {
                SceneView(scene: scene)
                overlay.allowsHitTesting(false)
            }
            .scaleEffect(1 + (weapon.display.weapon.aimZoom - 1) * weapon.aim)
            ReticleView(style: settings.reticleStyle ?? weapon.display.weapon.reticle, color: settings.reticleColor.color,
                        isActive: isActive, aim: weapon.aim, target: target)
        }
        .ignoresSafeArea()
    }
}

/// Red screen edges; stronger at low health.
struct DamageVignette: View {
    let intensity: Double

    var body: some View {
        Rectangle()
            .fill(RadialGradient(colors: [.clear, Palette.damage.opacity(0.55)], center: .center, startRadius: ui(190), endRadius: ui(520)))
            .opacity(intensity).ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Points at an attacker around the reticle: up is ahead, down is behind. Turns with the player.
struct DamageDirectionView: View {
    let hint: DamageDirections.Hint

    var body: some View {
        ZStack {
            // The arc is centred on the left; a quarter turn puts it at the top.
            Circle().trim(from: 0.43, to: 0.57).stroke(Palette.damage, style: StrokeStyle(lineWidth: ui(8), lineCap: .butt))
                .rotationEffect(.degrees(90))
            Path { p in
                p.move(to: CGPoint(x: ui(11), y: 0)); p.addLine(to: CGPoint(x: ui(22), y: ui(14))); p.addLine(to: CGPoint(x: 0, y: ui(14)))
                p.closeSubpath()
            }
            .fill(Palette.damage).frame(width: ui(22), height: ui(14)).offset(y: ui(-110))
        }
        .frame(width: ui(190), height: ui(190)).rotationEffect(.radians(hint.angle))
        .shadow(color: .black.opacity(0.6), radius: ui(2))
        .opacity(min(1, hint.strength * 2))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct WarningBanner: View {
    let message: String
    var showsSettings = false

    var body: some View {
        HStack(spacing: ui(12)) {
            Text(message).font(.label(13, weight: .bold)).foregroundStyle(Palette.obsidian)
            if showsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Link("OPEN SETTINGS", destination: url).font(.label(13, weight: .bold)).foregroundStyle(Palette.obsidian).underline()
            }
        }
        .padding(.horizontal, ui(14)).padding(.vertical, ui(6)).background(Palette.amber)
    }
}

extension TimeInterval {
    /// 4:05
    var clockText: String {
        let total = Int(max(0, self).rounded(.up))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}
