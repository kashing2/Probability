import SwiftUI

extension Animation {
    /// For things that answer a touch or a hit.
    static let snap = Animation.spring(duration: 0.24, bounce: 0.32)
    /// For panels and rows that come in.
    static let settle = Animation.spring(duration: 0.42, bounce: 0.16)
}

/// Slides in once when it first appears. Rows with a higher `index` follow later.
private struct Entrance: ViewModifier {
    let index: Int
    let offset: CGSize
    @State private var isIn = false
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .opacity(isIn ? 1 : 0)
            .offset(isIn || app.settings.reducedMotion ? .zero : offset)
            .onAppear {
                withAnimation(app.settings.reducedMotion ? .easeOut(duration: 0.2) : .settle.delay(Double(index) * 0.045)) { isIn = true }
            }
    }
}

extension View {
    func entrance(_ index: Int = 0, x: CGFloat = 0, y: CGFloat = 0) -> some View {
        modifier(Entrance(index: index, offset: CGSize(width: ui(x), height: ui(y))))
    }

    /// Swells for a moment whenever `trigger` changes.
    func pops(_ trigger: some Equatable, by amount: CGFloat = 0.18) -> some View { modifier(Pop(trigger: trigger, amount: amount)) }
}

private struct Pop<Trigger: Equatable>: ViewModifier {
    let trigger: Trigger
    let amount: CGFloat
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        let peak = app.settings.reducedMotion ? 0 : amount
        content.phaseAnimator([false, true], trigger: trigger) { view, isUp in
            view.scaleEffect(isUp ? 1 + peak : 1)
        } animation: { isUp in isUp ? .easeOut(duration: 0.04) : .snap }
    }
}

/// Number that counts up from zero when it appears.
struct CountingText: View {
    let value: Int
    var prefix = ""
    var suffix = ""
    @State private var shown = 0.0
    @Environment(AppModel.self) private var app

    var body: some View {
        // The full number holds the place and is what accessibility reads.
        Text("\(prefix)\(value)\(suffix)").hidden()
            .overlay { Color.clear.modifier(Counter(value: shown, prefix: prefix, suffix: suffix)) }
            .accessibilityElement(children: .ignore).accessibilityLabel("\(prefix)\(value)\(suffix)")
            .onAppear {
                if app.settings.reducedMotion { shown = Double(value) } else { withAnimation(.easeOut(duration: 0.9).delay(0.2)) { shown = Double(value) } }
            }
    }

    private struct Counter: ViewModifier, Animatable {
        var value: Double
        let prefix: String
        let suffix: String
        var animatableData: Double {
            get { value }
            set { value = newValue }
        }

        func body(content: Content) -> some View { content.overlay { Text("\(prefix)\(Int(value.rounded()))\(suffix)").fixedSize() } }
    }
}

/// Bar whose losses stay visible for a moment.
struct TrailBar: View {
    /// 0...1
    let fraction: Double
    let tint: Color
    @State private var trail: Double?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Palette.obsidian.opacity(0.65))
                Rectangle().fill(Palette.damage.opacity(0.75)).frame(width: proxy.size.width * max(fraction, trail ?? fraction))
                Rectangle().fill(tint).frame(width: proxy.size.width * fraction).animation(.easeOut(duration: 0.12), value: fraction)
            }
        }
        .onAppear { trail = fraction }
        .onChange(of: fraction) { _, new in
            // Healing needs no trail.
            if new > (trail ?? 0) { trail = new } else { withAnimation(.easeIn(duration: 0.35).delay(0.3)) { trail = new } }
        }
    }
}

/// Ring that runs outwards once whenever `trigger` turns true.
struct ReadyPulse: View {
    private enum Step: CaseIterable { case hidden, start, end }

    let trigger: Bool
    let color: Color
    @State private var count = 0
    @Environment(AppModel.self) private var app

    var body: some View {
        Circle().stroke(color, lineWidth: ui(4))
            .phaseAnimator(Step.allCases, trigger: count) { ring, step in
                ring.scaleEffect(step == .end ? 1.7 : 1).opacity(step == .start ? 1 : 0)
            } animation: { step in step == .end ? .easeOut(duration: 0.7) : .linear(duration: 0.02) }
            .allowsHitTesting(false).accessibilityHidden(true)
            .onChange(of: trigger) { _, isOn in if isOn, !app.settings.reducedMotion { count += 1 } }
    }
}
