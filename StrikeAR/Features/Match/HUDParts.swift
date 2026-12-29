import StrikeCore
import SwiftUI

struct ReticleView: View {
    let style: ReticleStyle
    let color: Color
    /// While aiming, the weapon's own sight takes over.
    var sight = SightKind.iron
    /// Spreads the lines while firing. Cosmetic: shots always go to the exact centre.
    var isActive = false
    /// 0...1
    var aim = 0.0
    /// 0...1, how far sustained fire has opened the reticle.
    var spread = 0.0
    /// 0...1 towards the bonus for holding the aim.
    var steadiness: Double?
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
                .transition(.scale(scale: 1.5).combined(with: .opacity))
            }
            if sight == .reflex, aim > 0 {
                // The light dot floats in the window of the sight. It lies exactly where shots go.
                ZStack {
                    Circle().fill(color).frame(width: ui(15), height: ui(15)).blur(radius: ui(6)).opacity(0.7)
                    Circle().strokeBorder(color, lineWidth: ui(1.2)).frame(width: ui(28), height: ui(28)).opacity(0.75)
                    Circle().fill(color).frame(width: ui(4.5), height: ui(4.5))
                }
                .opacity(Ease.smooth(aim, 0.6, 0.95))
            }
            hipReticle.opacity(1 - Ease.smooth(aim, 0.15, 0.6))
            if let steadiness {
                Circle().trim(from: 0, to: steadiness).stroke(steadiness >= 1 ? Palette.amber : color.opacity(0.7), lineWidth: ui(steadiness >= 1 ? 3 : 1.5))
                    .rotationEffect(.degrees(-90)).frame(width: ui(54), height: ui(54))
            }
        }
        .foregroundStyle(target ?? color)
        .shadow(color: .black.opacity(0.8), radius: ui(1))
        // Opens at once and closes a little slower.
        .animation(isActive ? .easeOut(duration: 0.05) : .spring(duration: 0.3, bounce: 0.25), value: isActive)
        .animation(.easeOut(duration: 0.12), value: spread)
        .animation(.easeOut(duration: 0.1), value: target != nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var hipReticle: some View {
        ZStack {
            switch style {
            case .cross:
                ForEach(0..<4, id: \.self) { i in
                    Rectangle().frame(width: ui(2), height: ui(9)).offset(y: ui(-(isActive ? 13 : 10) - spread * 16)).rotationEffect(.degrees(Double(i) * 90))
                }
                Circle().frame(width: ui(2.5), height: ui(2.5))
            case .circleDot:
                Circle().stroke(lineWidth: ui(1.6)).frame(width: ui((isActive ? 30 : 26) + spread * 30), height: ui((isActive ? 30 : 26) + spread * 30))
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
    }
}

/// What happened to the most recent shot.
enum ShotFeedback: Equatable {
    case pending
    case confirmed(damage: Int)
    case weakPoint(damage: Int)
    case eliminated
    case blocked(String)
    case trackingUnavailable

    var duration: TimeInterval {
        switch self {
        case .pending: 0.6
        case .confirmed, .weakPoint: 0.35
        case .eliminated: 0.9
        case .blocked, .trackingUnavailable: 0.8
        }
    }
}

struct HitMarkerView: View {
    let feedback: ShotFeedback?
    /// Changes with every mark, so it jumps again for equal hits.
    let count: Int

    var body: some View { HitMark(feedback: feedback).id(count) }
}

private struct HitMark: View {
    let feedback: ShotFeedback?
    /// 1 when it lands, falling to 0.
    @State private var impact: CGFloat = 1
    /// 0...1, carries the number away.
    @State private var rise: CGFloat = 0
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            switch feedback {
            case .pending: cross(Palette.muted.opacity(0.7), 12, 1.5)
            case .confirmed(let damage):
                cross(Palette.warmWhite, 16, 2.5)
                Text("\(damage)").font(.numeric(17)).foregroundStyle(Palette.warmWhite).offset(x: ui(38), y: ui(-20 - 12 * rise)).scaleEffect(1 + impact * 0.25)
            case .weakPoint(let damage):
                cross(Palette.amber, 17, 3.5)
                Text("\(damage)").font(.numeric(23)).foregroundStyle(Palette.amber).offset(x: ui(42), y: ui(-22 - 16 * rise)).scaleEffect(1 + impact * 0.5)
            case .eliminated:
                cross(Palette.damage, 21, 3.5)
                Text("ELIMINATED").font(.display(20)).foregroundStyle(Palette.damage).scaleEffect(1 + impact * 0.35).offset(y: ui(52))
            case .blocked(let reason): Text(reason).font(.label(13, weight: .bold)).foregroundStyle(Palette.muted).offset(y: ui(46))
            case .trackingUnavailable: Text("NO TRACKING").font(.label(13, weight: .bold)).foregroundStyle(Palette.amber).offset(y: ui(46))
            case nil: EmptyView()
            }
        }
        .shadow(color: .black.opacity(0.7), radius: ui(2))
        .allowsHitTesting(false)
        .onAppear {
            guard !app.settings.reducedMotion else {
                impact = 0
                return
            }
            withAnimation(.snap) { impact = 0 }
            withAnimation(.easeOut(duration: 0.5)) { rise = 1 }
        }
    }

    private func cross(_ color: Color, _ radius: CGFloat, _ width: CGFloat) -> some View {
        ForEach(0..<4, id: \.self) { i in
            Capsule().fill(color).frame(width: ui(width), height: ui(9 + impact * 5)).offset(y: ui(-radius - impact * 11)).rotationEffect(.degrees(45 + Double(i) * 90))
        }
    }
}

struct HealthBar: View {
    let health: Int
    let maximum: Int
    var shield = 0

    private var fraction: Double { maximum > 0 ? min(1, max(0, Double(health) / Double(maximum))) : 0 }
    private var isLow: Bool { fraction <= 0.3 }

    var body: some View {
        HStack(spacing: ui(10)) {
            Text("\(health)").font(.numeric(26)).contentTransition(.numericText()).pops(health).foregroundStyle(isLow ? Palette.damage : Palette.warmWhite).frame(width: ui(46), alignment: .trailing)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    TrailBar(fraction: fraction, tint: isLow ? Palette.damage : Palette.warmWhite)
                    HStack(spacing: 0) {
                        ForEach(1..<4, id: \.self) { _ in
                            Spacer()
                            Rectangle().fill(Palette.obsidian.opacity(0.7)).frame(width: ui(2))
                        }
                        Spacer()
                    }
                    if shield > 0 {
                        Rectangle().fill(Palette.friendly).frame(width: proxy.size.width * min(1, Double(shield) / Double(SkillID.shieldStrength)), height: ui(4))
                            .frame(maxHeight: .infinity, alignment: .top).offset(y: ui(-5))
                    }
                }
            }
            .frame(width: ui(170), height: ui(9))
            .animation(.easeOut(duration: 0.2), value: health)
            .animation(.snap, value: shield)
            if shield > 0 { Text("+\(shield)").font(.numeric(17)).foregroundStyle(Palette.friendly) }
        }
        .accessibilityElement()
        .accessibilityLabel("Health")
        .accessibilityValue("\(health) of \(maximum)\(shield > 0 ? ", shield \(shield)" : "")")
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
                if display.isOverheated { Text("OVERHEATED").font(.label(12, weight: .bold)).foregroundStyle(Palette.damage) }
                else if display.isOvercharged { Text("OVERCHARGED").font(.label(12, weight: .bold)).foregroundStyle(Palette.friendly) }
                else if display.isReloading { Text("RELOADING").font(.label(12, weight: .bold)).foregroundStyle(Palette.amber) }
                else if display.isLow { Text("LOW").font(.label(12, weight: .bold)).foregroundStyle(Palette.amber) }
            }
            HStack(alignment: .firstTextBaseline, spacing: ui(5)) {
                Text("\(display.ammo.magazine)").font(.numeric(38)).foregroundStyle(tint).contentTransition(.numericText(countsDown: true))
                    .animation(.easeOut(duration: 0.1), value: display.ammo.magazine).accessibilityIdentifier("AMMO")
                Text(display.isOvercharged ? "FREE" : "/ \(display.weapon.infiniteReserve ? "∞" : String(display.ammo.reserve))").font(.numeric(18)).foregroundStyle(Palette.muted)
            }
            if let heat = display.heat {
                HStack(spacing: ui(6)) {
                    Text("HEAT").font(.label(10, weight: .bold)).foregroundStyle(Palette.muted)
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Palette.obsidian.opacity(0.6))
                        Rectangle().fill(heat > 0.75 ? Palette.damage : Palette.amber).frame(width: ui(96 * heat)).animation(.linear(duration: 0.08), value: heat)
                    }
                    .frame(width: ui(96), height: ui(5))
                }
                .accessibilityElement().accessibilityLabel("Heat").accessibilityValue("\(Int(heat * 100)) percent")
            }
        }
        .shadow(color: .black.opacity(0.7), radius: ui(2))
        .accessibilityElement(children: .contain)
    }
}

/// Fires the moment it is touched and keeps reporting until the finger lifts.
struct TriggerButton: View {
    let onPress: () -> Void
    let onRelease: () -> Void
    @State private var isPressed = false

    var body: some View {
        ZStack {
            Circle().fill(Palette.damage.opacity(isPressed ? 0.75 : 0.42))
            Circle().strokeBorder(Palette.warmWhite.opacity(0.85), lineWidth: ui(2))
            GameIconView(icon: .fire).padding(ui(20)).scaleEffect(isPressed ? 0.86 : 1)
        }
        .frame(width: ui(84), height: ui(84))
        .scaleEffect(isPressed ? 0.92 : 1)
        // Down at once, back with a little spring.
        .animation(isPressed ? .easeOut(duration: 0.04) : .snap, value: isPressed)
        // Larger than the button, so a thumb that slips a little still fires.
        .overlay {
            PressArea(label: "Fire") {
                onPress()
                isPressed = true
            } onRelease: {
                onRelease()
                isPressed = false
            }
            .padding(ui(-16))
        }
    }
}

private struct RoundButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(configuration.isPressed ? .easeOut(duration: 0.04) : .snap, value: configuration.isPressed)
    }
}

struct HUDButton: View {
    let icon: GameIcon
    let label: String
    var isActive = false
    /// 0...1 ring around the button.
    var progress: Double?
    /// Part of the ring that stands out.
    var highlight: ClosedRange<Double>?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(isActive ? Palette.amber.opacity(0.85) : Palette.gunmetal.opacity(0.6))
                Circle().strokeBorder(Palette.warmWhite.opacity(0.6), lineWidth: ui(1.5))
                if let highlight {
                    Circle().trim(from: highlight.lowerBound, to: highlight.upperBound).stroke(Palette.success, lineWidth: ui(8)).rotationEffect(.degrees(-90)).padding(ui(4))
                }
                if let progress {
                    Circle().trim(from: 0, to: progress).stroke(Palette.amber, lineWidth: ui(4)).rotationEffect(.degrees(-90)).padding(ui(2))
                        .animation(.linear(duration: 0.06), value: progress)
                }
                GameIconView(icon: icon).padding(ui(15)).foregroundStyle(isActive ? Palette.obsidian : Palette.warmWhite)
            }
            .frame(width: ui(58), height: ui(58))
            .contentShape(Circle())
            .animation(.easeOut(duration: 0.12), value: isActive)
        }
        .buttonStyle(RoundButtonStyle())
        .accessibilityLabel(label)
        .accessibilityIdentifier(label.uppercased())
    }
}

/// Charges up, then waits to be used.
struct SkillButton: View {
    let skill: SkillID
    /// 0...1
    let charge: Double
    /// Share of the running time that is left, while in use.
    let active: Double?
    let action: () -> Void

    private var isReady: Bool { charge >= 1 && active == nil }

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(isReady ? Palette.friendly.opacity(0.85) : Palette.gunmetal.opacity(0.6))
                Circle().strokeBorder(Palette.warmWhite.opacity(isReady ? 0.9 : 0.35), lineWidth: ui(1.5))
                Circle().trim(from: 0, to: active ?? charge).stroke(active == nil ? Palette.friendly : Palette.amber, lineWidth: ui(4))
                    .rotationEffect(.degrees(-90)).padding(ui(2))
                GameIconView(icon: skill.icon).padding(ui(18)).foregroundStyle(isReady ? Palette.obsidian : Palette.warmWhite.opacity(active == nil ? 0.55 : 1))
            }
            .frame(width: ui(66), height: ui(66)).contentShape(Circle())
            .background { ReadyPulse(trigger: isReady, color: Palette.friendly) }
            .pops(isReady)
            .animation(.easeOut(duration: 0.15), value: isReady)
        }
        .buttonStyle(RoundButtonStyle())
        .accessibilityLabel(skill.name)
        .accessibilityValue(isReady ? "Ready" : active == nil ? "\(Int(charge * 100)) percent" : "In use")
        .accessibilityIdentifier("SKILL")
    }
}

/// The combat controls, placed by the player's layout.
struct CombatControls<Skill: View>: View {
    let weapon: WeaponController
    let settings: GameSettings
    @ViewBuilder var skill: Skill

    var body: some View {
        GeometryReader { proxy in
            place(.fire, in: proxy.size) { TriggerButton(onPress: weapon.pressTrigger, onRelease: weapon.releaseTrigger) }
            place(.aim, in: proxy.size) {
                HUDButton(icon: .aim, label: "Aim", isActive: weapon.isAiming) { weapon.isAiming.toggle() }
            }
            place(.reload, in: proxy.size) {
                HUDButton(icon: .reload, label: "Reload", progress: weapon.display.reloadProgress, highlight: weapon.display.quickRange, action: weapon.reload)
            }
            place(.skill, in: proxy.size) { skill }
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

/// Hold to see where it lands, let go to throw.
struct GadgetControl: View {
    let gadget: GadgetID
    let count: Int
    let settings: GameSettings
    let onPress: () -> Void
    let onRelease: () -> Void
    @State private var isPressed = false

    var body: some View {
        GeometryReader { proxy in
            let p = settings.hud.placement(for: .gadget, leftHanded: settings.leftHanded)
            button.scaleEffect(p.scale).position(x: proxy.size.width * p.x, y: proxy.size.height * p.y)
        }
        .opacity(settings.hud.opacity)
    }

    private var button: some View {
        ZStack {
            Circle().fill(isPressed ? Palette.amber.opacity(0.85) : Palette.gunmetal.opacity(0.6))
            Circle().strokeBorder(Palette.warmWhite.opacity(count > 0 ? 0.6 : 0.25), lineWidth: ui(1.5))
            GameIconView(icon: gadget.icon).padding(ui(15)).foregroundStyle(isPressed ? Palette.obsidian : Palette.warmWhite.opacity(count > 0 ? 1 : 0.35))
            Text("\(count)").font(.numeric(13)).foregroundStyle(Palette.obsidian).frame(width: ui(19), height: ui(19))
                .background(Circle().fill(count > 0 ? Palette.amber : Palette.muted)).pops(count).offset(x: ui(21), y: ui(-21))
        }
        .frame(width: ui(58), height: ui(58)).scaleEffect(isPressed ? 0.9 : 1)
        .animation(isPressed ? .easeOut(duration: 0.04) : .snap, value: isPressed)
        .overlay {
            PressArea(label: "Throw") {
                isPressed = true
                onPress()
            } onRelease: {
                isPressed = false
                onRelease()
            }
            .padding(ui(-8))
        }
    }
}

/// Under the reticle, because that is where the eyes are: press reload again inside the bright part.
struct ReloadMeter: View {
    let display: WeaponDisplay
    let result: Bool?

    var body: some View {
        ZStack {
            if let result {
                Text(result ? "PERFECT" : "JAMMED").font(.display(17, weight: .black)).foregroundStyle(result ? Palette.success : Palette.damage)
                    .transition(.asymmetric(insertion: .scale(scale: 1.5).combined(with: .opacity), removal: .opacity))
            } else if let progress = display.reloadProgress {
                let width = ui(120)
                ZStack(alignment: .leading) {
                    Rectangle().fill(Palette.obsidian.opacity(0.65))
                    if let range = display.quickRange {
                        Rectangle().fill(Palette.success.opacity(range.contains(progress) ? 1 : 0.6))
                            .frame(width: width * (range.upperBound - range.lowerBound)).offset(x: width * range.lowerBound)
                    }
                    Rectangle().fill(Palette.warmWhite).frame(width: ui(3), height: ui(13)).offset(x: width * progress - ui(1.5))
                }
                .frame(width: width, height: ui(7))
            }
        }
        .animation(.snap, value: result)
        .shadow(color: .black.opacity(0.7), radius: ui(2)).offset(y: ui(74))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Points at a frag that is too close.
struct FragWarning: View {
    let bearing: Bearing

    private var angle: Double { bearing.screenAngle }

    var body: some View {
        VStack(spacing: ui(2)) {
            GameIconView(icon: .frag).frame(width: ui(24), height: ui(24))
            Text(bearing.level == .below ? "FRAG BELOW" : "FRAG").font(.label(11, weight: .heavy))
        }
        .foregroundStyle(Palette.amber).shadow(color: .black, radius: ui(2))
        .rotationEffect(.radians(-angle)).offset(y: ui(-112)).rotationEffect(.radians(angle))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Camera picture plus sight. The picture is never enlarged as a whole: the weapon comes up to the eye, and a
/// scope magnifies inside its lens only.
struct SightView<Overlay: View>: View {
    let scene: GameScene
    let weapon: WeaponController
    let settings: GameSettings
    var isActive = false
    var target: Color?
    @ViewBuilder var overlay: Overlay

    var body: some View {
        let sight = weapon.display.weapon.sight
        ZStack {
            SceneView(scene: scene)
            // Drawn for the plain picture, so it does not fit inside a lens.
            overlay.allowsHitTesting(false).opacity(sight == .scope ? 1 - weapon.aim : 1)
            ReticleView(style: settings.reticleStyle ?? weapon.display.weapon.reticle, color: settings.reticleColor.color, sight: sight,
                        isActive: isActive, aim: weapon.aim, spread: weapon.spread, steadiness: weapon.steadiness, target: target)
            ReloadMeter(display: weapon.display, result: weapon.quickResult)
        }
        .ignoresSafeArea()
    }
}

/// Points at an enemy that is out of view; red while it is about to attack.
struct ThreatView: View {
    let bearing: Bearing
    var isWindingUp = false
    var tint = Palette.warmWhite

    var body: some View {
        let angle = bearing.screenAngle
        ZStack {
            Path { p in
                p.move(to: CGPoint(x: ui(9), y: 0))
                p.addLine(to: CGPoint(x: ui(18), y: ui(13)))
                p.addLine(to: CGPoint(x: ui(9), y: ui(9)))
                p.addLine(to: CGPoint(x: 0, y: ui(13)))
                p.closeSubpath()
            }
            .fill(isWindingUp ? Palette.damage : tint.opacity(0.75))
            .frame(width: ui(18), height: ui(13)).scaleEffect(isWindingUp ? 1.5 : 1).animation(.snap, value: isWindingUp)
            LevelMark(bearing: bearing, tint: isWindingUp ? Palette.damage : tint).rotationEffect(.radians(-angle)).offset(y: ui(20))
        }
        .offset(y: ui(-128)).rotationEffect(.radians(angle))
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Distance, and whether to look up or down.
private struct LevelMark: View {
    let bearing: Bearing
    let tint: Color

    var body: some View {
        HStack(spacing: ui(2)) {
            switch bearing.level {
            case .above: Image(systemName: "chevron.up.2").font(.system(size: ui(9), weight: .black))
            case .below: Image(systemName: "chevron.down.2").font(.system(size: ui(9), weight: .black))
            case .level: EmptyView()
            }
            Text("\(bearing.distance.formatted(.number.precision(.fractionLength(0))))M").font(.numeric(11))
        }
        .fixedSize().foregroundStyle(tint.opacity(0.85)).shadow(color: .black, radius: ui(2))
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

/// Points at an attacker around the reticle: follow it with the phone, sideways, up or down.
struct DamageDirectionView: View {
    let bearing: Bearing
    let strength: Double

    var body: some View {
        if bearing.isInView {
            // The attacker can be seen, so an arrow would point at nothing.
            Circle().stroke(Palette.damage.opacity(0.8), style: StrokeStyle(lineWidth: ui(4), dash: [ui(26), ui(20)])).frame(width: ui(150), height: ui(150))
                .opacity(min(1, strength * 2)).allowsHitTesting(false).accessibilityHidden(true)
        } else {
            arrow
        }
    }

    private var arrow: some View {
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
        .frame(width: ui(190), height: ui(190)).rotationEffect(.radians(bearing.screenAngle))
        .shadow(color: .black.opacity(0.6), radius: ui(2))
        .opacity(min(1, strength * 2))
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
