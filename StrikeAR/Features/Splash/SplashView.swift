import StrikeCore
import SwiftUI

struct SplashView: View {
    @Environment(AppModel.self) private var app
    @State private var progress: CGFloat = 0
    @State private var showsTitle = false
    @State private var sweep: CGFloat = -1

    var body: some View {
        ZStack {
            BackdropView().ignoresSafeArea()
            VStack(spacing: ui(18)) {
                LogoMark(progress: progress)
                    .fill(LinearGradient(colors: [Palette.warmWhite, Palette.muted, Palette.warmWhite], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay {
                        LogoMark(progress: progress).fill(Palette.amber)
                            .mask(Rectangle().frame(width: ui(46)).rotationEffect(.degrees(24)).offset(x: ui(sweep * 130)))
                    }
                    .frame(width: ui(128), height: ui(128))
                HStack(spacing: ui(10)) {
                    Text("STRIKE").foregroundStyle(Palette.warmWhite)
                    Text("AR").foregroundStyle(Palette.amber)
                }
                .font(.display(46, weight: .black)).tracking(ui(6))
                .opacity(showsTitle ? 1 : 0)
                .offset(y: showsTitle ? 0 : ui(10))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { app.finishSplash() }
        .accessibilityElement()
        .accessibilityLabel("STRIKE AR. Tap to skip.")
        .task { await play() }
    }

    private func play() async {
        guard !app.settings.reducedMotion else {
            progress = 1
            showsTitle = true
            try? await Task.sleep(for: .seconds(0.8))
            return app.finishSplash()
        }
        // Sound effects are synthesized at launch; give them a moment.
        try? await Task.sleep(for: .seconds(0.35))
        app.audio.play(.logoReveal)
        withAnimation(.spring(duration: 0.55, bounce: 0.18)) { progress = 1 }
        try? await Task.sleep(for: .seconds(0.45))
        withAnimation(.easeOut(duration: 0.35)) { showsTitle = true }
        withAnimation(.easeInOut(duration: 0.8)) { sweep = 1 }
        try? await Task.sleep(for: .seconds(1.2))
        app.finishSplash()
    }
}
