import StrikeCore
import SwiftUI

struct SettingsView: View {
    private enum Tab: String, CaseIterable { case controls = "CONTROLS", display = "DISPLAY", audio = "AUDIO", profile = "PROFILE" }

    let onClose: () -> Void
    @Environment(AppModel.self) private var app
    @State private var tab = Tab.controls
    @State private var nickname = ""
    @State private var accent = AccentColor.amber
    @State private var isEditingHUD = false

    var body: some View {
        @Bindable var app = app
        ScreenScaffold(title: "SETTINGS", onBack: close) {
            SegmentPicker(options: Tab.allCases.map { ($0, $0.rawValue) }, selection: $tab).frame(width: ui(440))
        } content: {
            ScrollView {
                VStack(alignment: .leading, spacing: ui(16)) {
                    switch tab {
                    case .controls:
                        Toggle("Left-handed layout", isOn: $app.settings.leftHanded)
                        slider("Weapon sway", $app.settings.swaySensitivity, 0...2)
                        slider("Button opacity", $app.settings.hud.opacity, 0.3...1)
                        TacticalButton("EDIT BUTTON LAYOUT", icon: .settings) { isEditingHUD = true }
                        // Needs the camera, which a running match already uses.
                    case .display:
                        caption("GRAPHICS QUALITY")
                        SegmentPicker(options: QualityPreset.allCases.map { ($0, $0.rawValue.uppercased()) }, selection: $app.settings.quality)
                        Text("AUTO lowers quality as the device warms up.").font(.label(13, weight: .medium)).foregroundStyle(Palette.muted)
                        caption("RETICLE")
                        SegmentPicker(options: reticleOptions, selection: $app.settings.reticleStyle)
                        SegmentPicker(options: ReticleColor.allCases.map { ($0, $0.rawValue.uppercased()) }, selection: $app.settings.reticleColor)
                        Toggle("Show body skeletons", isOn: $app.settings.showsSkeleton)
                        Toggle("Reduced motion", isOn: $app.settings.reducedMotion)
                        Toggle("Reduced flashes", isOn: $app.settings.reducedFlash)
                    case .audio:
                        slider("Master volume", $app.settings.masterVolume, 0...1)
                        slider("Weapons and hits", $app.settings.weaponVolume, 0...1)
                        slider("Interface", $app.settings.interfaceVolume, 0...1)
                        Toggle("Haptics", isOn: $app.settings.hapticsEnabled)
                        TacticalButton("TEST SOUND", icon: .play) {
                            app.audio.play(.shot(.vx4))
                            app.haptics.play(.fire(.vx4))
                        }
                    case .profile:
                        ProfileEditor(nickname: $nickname, accent: $accent)
                    }
                }
                .font(.label(16, weight: .medium)).tint(Palette.amber).padding(ui(18))
            }
            .panel()
        }
        .overlay { if isEditingHUD { HUDEditorView(onDone: { isEditingHUD = false }) } }
        .onAppear {
            nickname = app.profile.nickname
            accent = app.profile.accent
        }
    }

    private var reticleOptions: [(value: ReticleStyle?, title: String)] {
        [(nil, "PER WEAPON")] + ReticleStyle.allCases.map { ($0, Self.title($0)) }
    }

    private static func title(_ style: ReticleStyle) -> String {
        switch style {
        case .cross: "CROSS"
        case .circleDot: "CIRCLE"
        case .chevron: "CHEVRON"
        case .dot: "DOT"
        }
    }

    private func caption(_ text: String) -> some View { Text(text).font(.label(12)).foregroundStyle(Palette.muted) }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack(spacing: ui(16)) {
            Text(title).frame(width: ui(160), alignment: .leading)
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }

    private func close() {
        app.profile.nickname = Nickname.sanitize(nickname)
        app.profile.accent = accent
        app.store.save()
        onClose()
    }
}

/// Drag buttons to move them; the slider resizes the selected one.
struct HUDEditorView: View {
    let onDone: () -> Void
    @Environment(AppModel.self) private var app
    @State private var selected = HUDElement.fire

    var body: some View {
        ZStack {
            BackdropView().ignoresSafeArea()
            ReticleView(style: app.settings.reticleStyle ?? .cross, color: app.settings.reticleColor.color)
            GeometryReader { proxy in
                ForEach(HUDElement.allCases, id: \.self) { element in
                    let p = app.settings.hud.placement(for: element, leftHanded: app.settings.leftHanded)
                    let base: CGFloat = ui(element == .fire ? 84 : 58)
                    ZStack {
                        Circle().fill(element == .fire ? Palette.damage.opacity(0.5) : Palette.gunmetal.opacity(0.8))
                        Circle().strokeBorder(element == selected ? Palette.amber : Palette.warmWhite.opacity(0.6), lineWidth: element == selected ? 3 : 1.5)
                        GameIconView(icon: icon(element)).padding(base * 0.26)
                    }
                    .frame(width: base, height: base).scaleEffect(p.scale).opacity(app.settings.hud.opacity)
                    .position(x: proxy.size.width * p.x, y: proxy.size.height * p.y)
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("hud")).onChanged { drag in
                        selected = element
                        app.settings.hud.move(element, toX: drag.location.x / proxy.size.width, y: drag.location.y / proxy.size.height,
                                              leftHanded: app.settings.leftHanded)
                    })
                    .accessibilityLabel(element.rawValue)
                }
            }
            .coordinateSpace(.named("hud"))
            VStack(spacing: ui(10)) {
                HStack(spacing: ui(12)) {
                    TacticalButton("RESET", role: .quiet) { app.settings.hud = .standard(isTall: ScreenMetrics.shared.layout.isTall) }.frame(width: ui(120))
                    Slider(value: Binding(get: { app.settings.hud.placement(for: selected, leftHanded: false).scale },
                                          set: { app.settings.hud.resize(selected, scale: $0) }), in: 0.7...1.5)
                        .tint(Palette.amber).frame(width: ui(200)).accessibilityLabel("Button size")
                    TacticalButton("DONE", icon: .check, role: .primary) { onDone() }.frame(width: ui(130))
                }
                Text("Drag to move. The centre stays clear for aiming.").font(.label(13)).foregroundStyle(Palette.muted)
                Spacer()
            }
            .padding(ui(16))
        }
        .foregroundStyle(Palette.warmWhite)
    }

    private func icon(_ element: HUDElement) -> GameIcon {
        switch element {
        case .fire: .fire
        case .aim: .aim
        case .reload: .reload
        case .switchWeapon: .swap
        case .skill: .shield
        case .gadget: .frag
        }
    }
}
