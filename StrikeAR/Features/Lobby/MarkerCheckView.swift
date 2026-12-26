import StrikeCore
import SwiftUI

/// Point the camera at a card to see whether it reads, and from how far.
struct MarkerCheckView: View {
    @Environment(AppModel.self) private var app
    @State private var scene: GameScene?
    @State private var markers: [MarkerObservation] = []
    @State private var lastSeen: TimeInterval = 0

    var body: some View {
        ZStack {
            if let scene {
                SceneView(scene: scene).ignoresSafeArea()
                Canvas { context, _ in
                    let mapper = scene.mapper
                    for marker in markers {
                        context.stroke(Path(mapper.screen(fromTracking: marker.bounds)), with: .color(Palette.success), lineWidth: 3)
                    }
                }
                .ignoresSafeArea().allowsHitTesting(false)
            }
            VStack {
                HStack {
                    TacticalButton("BACK", icon: .back, role: .quiet) { app.route = .settings }.frame(width: 120)
                    Spacer()
                    if scene?.isSimulatedWorld == true { SimulationBadge() }
                }
                if let warning = scene?.status.warning { WarningBanner(message: warning.message, showsSettings: warning == .permissionDenied) }
                Spacer()
                VStack(spacing: 4) {
                    if markers.isEmpty {
                        Text("POINT AT A PLAYER CARD").font(.display(22))
                        Text("Step back until it stops reading. That is your reliable range in this light.").font(.label(14)).foregroundStyle(Palette.muted)
                    }
                    ForEach(markers.indices, id: \.self) { i in
                        let marker = markers[i]
                        Text("PLAYER \(marker.payload.player.rawValue) \(marker.payload.side.displayName)  SET \(marker.payload.set.rawValue)")
                            .font(.display(22)).foregroundStyle(Palette.success)
                        Text("\(Int(marker.bounds.height * (scene?.mapper.imageSize.height ?? 0))) camera pixels tall").font(.label(14)).foregroundStyle(Palette.muted)
                    }
                }
                .padding(14).panel()
            }
            .padding(20)
        }
        .onAppear {
            let new = GameScene(simulatedPlayers: false)
            new.setDetectsPeople(false)
            new.apply(app.performance.profile(for: app.settings.quality), reducedFlash: true)
            new.onFrame = { [weak new] frame in
                guard let new else { return }
                let snapshot = new.tracking.snapshot
                if !snapshot.markers.isEmpty {
                    lastSeen = frame.now
                    if markers != snapshot.markers { markers = snapshot.markers }
                } else if !markers.isEmpty, frame.now - lastSeen > 0.5 {
                    markers = []
                }
            }
            new.start()
            scene = new
        }
        .onDisappear { scene?.stop() }
    }
}
