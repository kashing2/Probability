import StrikeCore
import SwiftUI

struct OnboardingView: View {
    private enum Step: Int, CaseIterable { case identity, permissions, rules, practice }

    @Environment(AppModel.self) private var app
    @State private var step = Step.identity
    @State private var nickname = ""
    @State private var accent = AccentColor.amber
    @State private var completed: Set<PracticeAction> = []

    private enum PracticeAction: String, CaseIterable {
        case fire = "FIRE", reload = "RELOAD", aim = "AIM"
        var icon: GameIcon { switch self { case .fire: .fire; case .reload: .reload; case .aim: .aim } }
        var hint: String {
            switch self {
            case .fire: "Hold for automatic weapons. The reticle is always the centre of the screen."
            case .reload: "Tap any time. Firing cancels a reload if rounds are left."
            case .aim: "Tap to raise the sight, tap again to lower it."
            }
        }
    }

    var body: some View {
        ScreenScaffold(title: title, onBack: step == .identity ? nil : { step = Step(rawValue: step.rawValue - 1) ?? .identity }) {
            HStack(spacing: ui(5)) {
                ForEach(Step.allCases, id: \.self) { s in
                    Rectangle().fill(s.rawValue <= step.rawValue ? Palette.amber : Palette.graphite).frame(width: ui(26), height: ui(4))
                }
            }
            .accessibilityLabel("Step \(step.rawValue + 1) of \(Step.allCases.count)")
        } content: {
            VStack(spacing: ui(14)) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(ui(18)).panel()
                TacticalButton(step == .practice ? "ENTER STRIKE AR" : "CONTINUE", role: .primary, action: advance)
                    .disabled(!canContinue)
            }
        }
        .onAppear {
            accent = app.profile.accent
            nickname = app.profile.nickname == "PLAYER" ? "" : app.profile.nickname
        }
    }

    private var title: String {
        switch step {
        case .identity: "WHO ARE YOU?"
        case .permissions: "TWO PERMISSIONS"
        case .rules: "HOUSE RULES"
        case .practice: "THREE CONTROLS"
        }
    }

    private var canContinue: Bool {
        switch step {
        case .identity: !nickname.trimmingCharacters(in: .whitespaces).isEmpty
        case .practice: completed.count == PracticeAction.allCases.count
        default: true
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .identity: ProfileEditor(nickname: $nickname, accent: $accent)
        case .permissions:
            VStack(alignment: .leading, spacing: ui(16)) {
                explanation("CAMERA", "Shows the room behind the game and finds the players. Pictures are analysed on this device, never saved and never sent.")
                explanation("LOCAL NETWORK", "Connects directly to friends on the same Wi-Fi. While a room is open, phones share their position and a map of the room's visual features, encrypted. No internet, account or server is involved.")
                Text("iOS will ask for each one the first time it is needed.").font(.label(14)).foregroundStyle(Palette.muted)
            }
        case .rules:
            VStack(alignment: .leading, spacing: ui(16)) {
                explanation("PRIVATE SPACE ONLY", "Play somewhere enclosed, well lit and free of hazards, with everyone's consent.")
                explanation("LINK UP FIRST", "Before the first match, everyone points their phone at the same spot, so each one knows where the others are. People without a linked phone can never be hit.")
                explanation("NO HEADSHOTS", "Heads and faces are excluded from scoring and never analysed.")
            }
        case .practice:
            VStack(spacing: ui(14)) {
                practiceButtons
                comfortSettings
            }
        }
    }

    private var practiceButtons: some View {
        HStack(alignment: .top, spacing: ui(14)) {
            ForEach(PracticeAction.allCases, id: \.self) { action in
                let isDone = completed.contains(action)
                Button { practice(action) } label: {
                    VStack(spacing: ui(12)) {
                        GameIconView(icon: isDone ? .check : action.icon).frame(width: ui(34), height: ui(34))
                            .foregroundStyle(isDone ? Palette.success : Palette.amber)
                        Text(action.rawValue).font(.display(20))
                        Text(action.hint).font(.label(13, weight: .medium)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
                    }
                    .padding(ui(12)).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(TacticalButtonStyle(role: .quiet))
            }
        }
    }

    private var comfortSettings: some View {
        @Bindable var app = app
        return HStack(spacing: ui(22)) {
            Text("Weapon sway")
            Slider(value: $app.settings.swaySensitivity, in: 0...2).accessibilityLabel("Weapon sway")
            Toggle("Left-handed", isOn: $app.settings.leftHanded).frame(width: ui(190))
        }
        .font(.label(15, weight: .medium)).tint(Palette.amber)
    }

    private func explanation(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: ui(3)) {
            Text(title).font(.display(17)).foregroundStyle(Palette.amber)
            Text(text).font(.label(15, weight: .medium)).foregroundStyle(Palette.warmWhite).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func practice(_ action: PracticeAction) {
        completed.insert(action)
        switch action {
        case .fire:
            app.audio.play(.shot(.vx4))
            app.haptics.play(.fire(heavy: false))
        case .reload:
            app.audio.play(.reloadComplete)
            app.haptics.play(.reloadComplete)
        case .aim: app.audio.play(.weaponSwitch)
        }
    }

    private func advance() {
        if step == .identity {
            app.profile.nickname = Nickname.sanitize(nickname)
            app.profile.accent = accent
        }
        if let next = Step(rawValue: step.rawValue + 1) {
            step = next
        } else {
            app.profile.hasCompletedOnboarding = true
            app.store.save()
            app.route = .menu
        }
    }
}

struct ProfileEditor: View {
    @Binding var nickname: String
    @Binding var accent: AccentColor

    var body: some View {
        VStack(alignment: .leading, spacing: ui(14)) {
            Text("NICKNAME").font(.label()).foregroundStyle(Palette.muted)
            TextField("", text: $nickname, prompt: Text("Shown to your friends").foregroundStyle(Palette.muted))
                .font(.display(24)).textInputAutocapitalization(.characters).autocorrectionDisabled().submitLabel(.done)
                .padding(.horizontal, ui(14)).frame(height: ui(50))
                .background(ChamferedRectangle(cut: ui(9)).fill(Palette.obsidian))
                .overlay(ChamferedRectangle(cut: ui(9)).strokeBorder(Palette.line))
                .accessibilityIdentifier("NICKNAME")
                .onChange(of: nickname) { _, new in
                    if new.count > Nickname.maxLength { nickname = String(new.prefix(Nickname.maxLength)) }
                }
            Text("ACCENT").font(.label()).foregroundStyle(Palette.muted)
            HStack(spacing: ui(10)) {
                ForEach(AccentColor.allCases, id: \.self) { option in
                    Button { accent = option } label: {
                        ChamferedRectangle(cut: ui(8)).fill(option.color).frame(width: ui(46), height: ui(40))
                            .overlay(ChamferedRectangle(cut: ui(8)).strokeBorder(Palette.warmWhite, lineWidth: option == accent ? 3 : 0))
                    }
                    .accessibilityLabel(option.rawValue)
                    .accessibilityAddTraits(option == accent ? .isSelected : [])
                }
            }
        }
    }
}
