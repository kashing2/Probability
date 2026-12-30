import SwiftUI
import StrikeCore

enum TacticalRole { case primary, standard, quiet, danger }

struct TacticalButtonStyle: ButtonStyle {
    var role: TacticalRole = .standard
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(foreground)
            .background(ChamferedRectangle(cut: ui(9)).fill(background.opacity(configuration.isPressed ? 0.7 : 1)))
            .overlay(ChamferedRectangle(cut: ui(9)).strokeBorder(border, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(configuration.isPressed ? .easeOut(duration: 0.05) : .snap, value: configuration.isPressed)
            .animation(.easeOut(duration: 0.14), value: role)
    }

    private var foreground: Color {
        switch role {
        case .primary: Palette.obsidian
        case .danger: Palette.damage
        default: Palette.warmWhite
        }
    }

    private var background: Color {
        switch role {
        case .primary: Palette.amber
        case .standard: Palette.graphite.opacity(0.85)
        case .quiet, .danger: Palette.gunmetal.opacity(0.6)
        }
    }

    private var border: Color {
        switch role {
        case .primary: .clear
        case .danger: Palette.damage.opacity(0.6)
        default: Palette.line
        }
    }
}

/// Text button that plays the interface sound.
struct TacticalButton: View {
    let title: String
    var icon: GameIcon?
    var role: TacticalRole = .standard
    var height: CGFloat = 44
    let action: () -> Void
    @Environment(AppModel.self) private var app

    init(_ title: String, icon: GameIcon? = nil, role: TacticalRole = .standard, height: CGFloat = 44,
         action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.role = role
        self.height = height
        self.action = action
    }

    var body: some View {
        Button {
            app.audio.play(role == .primary ? .menuConfirm : .menuTap)
            action()
        } label: {
            HStack(spacing: ui(9)) {
                if let icon { GameIconView(icon: icon).frame(width: ui(18), height: ui(18)) }
                Text(title).font(.display(17, weight: .bold)).tracking(ui(0.6)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, ui(16))
            .frame(maxWidth: .infinity, minHeight: ui(height))
            .contentShape(Rectangle())
        }
        .buttonStyle(TacticalButtonStyle(role: role))
        .accessibilityIdentifier(title)
    }
}

/// Standard screen frame: back button, title and content.
struct ScreenScaffold<Content: View, Trailing: View>: View {
    let title: String
    var onBack: (() -> Void)?
    /// False when the screen has its own background.
    var hasBackdrop = true
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: ui(14)) {
            HStack(spacing: ui(14)) {
                if let onBack {
                    Button {
                        app.audio.play(.menuBack)
                        onBack()
                    } label: {
                        GameIconView(icon: .back).frame(width: ui(18), height: ui(18)).frame(width: ui(44), height: ui(44))
                    }
                    .buttonStyle(TacticalButtonStyle(role: .quiet))
                    .accessibilityLabel("Back")
                    .accessibilityIdentifier("BACK")
                }
                Text(title).font(.display(28)).foregroundStyle(Palette.warmWhite).accessibilityAddTraits(.isHeader)
                Rectangle().fill(Palette.line.opacity(0.6)).frame(height: ui(1))
                trailing
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.vertical, ui(14))
        .padding(.horizontal, ui(20))
        .background { if hasBackdrop { BackdropView().ignoresSafeArea() } }
    }
}

extension ScreenScaffold where Trailing == EmptyView {
    init(title: String, onBack: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.init(title: title, onBack: onBack, trailing: { EmptyView() }, content: content)
    }
}

/// Dark plate with fine machined lines.
struct BackdropView: View {
    var body: some View {
        ZStack {
            Palette.obsidian
            Canvas { context, size in
                var lines = Path()
                var x: CGFloat = -size.height
                while x < size.width {
                    lines.move(to: CGPoint(x: x, y: size.height))
                    lines.addLine(to: CGPoint(x: x + size.height * 0.5, y: 0))
                    x += 46
                }
                context.stroke(lines, with: .color(Palette.graphite.opacity(0.28)), lineWidth: 1)
            }
            LinearGradient(colors: [.clear, Palette.obsidian.opacity(0.9)], startPoint: .top, endPoint: .bottom)
        }
    }
}

struct StatRow: View {
    let label: String
    let value: String
    var tint: Color = Palette.warmWhite

    var body: some View {
        HStack {
            Text(label).font(.label(13)).foregroundStyle(Palette.muted)
            Spacer(minLength: 8)
            Text(value).font(.numeric(17)).foregroundStyle(tint)
        }
        .accessibilityElement(children: .combine)
    }
}

struct MeterBar: View {
    let label: String
    /// 0...1
    let value: Double

    var body: some View {
        HStack(spacing: ui(10)) {
            Text(label).font(.label(12)).foregroundStyle(Palette.muted).frame(width: ui(86), alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Palette.graphite)
                    Rectangle().fill(Palette.amber).frame(width: proxy.size.width * min(1, max(0, value))).animation(.settle, value: value)
                }
            }
            .frame(height: ui(5))
        }
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

/// Row of mutually exclusive choices.
struct SegmentPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: ui(6)) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isSelected = option.value == selection
                Button {
                    app.audio.play(.menuTap)
                    selection = option.value
                } label: {
                    Text(option.title).font(.label(14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.horizontal, ui(10)).frame(maxWidth: .infinity, minHeight: ui(40)).contentShape(Rectangle())
                }
                .buttonStyle(TacticalButtonStyle(role: isSelected ? .primary : .quiet))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// Unmissable label for anything that is not real camera tracking.
struct SimulationBadge: View {
    var body: some View {
        let late = ModelLoader.shared.late
        Text("SIMULATION: NO REAL CAMERA TRACKING" + (late.isEmpty ? "" : " · LATE: " + late.suffix(3).joined(separator: ", ")))
            .font(.label(11, weight: .bold)).foregroundStyle(Palette.obsidian)
            .padding(.horizontal, ui(10)).padding(.vertical, ui(4))
            .background(Palette.amber)
            .accessibilityIdentifier("SIMULATION")
    }
}
