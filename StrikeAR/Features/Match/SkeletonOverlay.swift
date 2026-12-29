import StrikeCore
import SwiftUI

/// Bones of everyone in view, drawn live over the camera picture. Players are green, others white.
struct SkeletonOverlay: View {
    @MainActor
    private final class Motion {
        var smoother = SkeletonSmoother()
    }

    let scene: GameScene
    @State private var motion = Motion()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60)) { _ in
            // Read outside the canvas: SwiftUI may skip a canvas whose captured values have not changed.
            let figures = motion.smoother.update(scene.tracking.snapshot, now: GameClock.now)
            let hidden = scene.hiddenPlayers
            Canvas { context, _ in
                let mapper = scene.mapper
                for figure in figures where !figure.identity.isAmong(hidden) { draw(figure, mapper, &context) }
            }
        }
        .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }

    private func draw(_ figure: SkeletonSmoother.Figure, _ mapper: CoordinateMapper, _ context: inout GraphicsContext) {
        let color = if case .identified = figure.identity { Palette.success } else { Palette.warmWhite.opacity(0.75) }
        let joints = figure.joints.mapValues(mapper.screen(fromTracking:))
        var bones = Path()
        for (from, to) in Skeleton.bones {
            guard let a = joints[from], let b = joints[to] else { continue }
            bones.move(to: a)
            bones.addLine(to: b)
        }
        context.stroke(bones, with: .color(.black.opacity(0.45)), style: StrokeStyle(lineWidth: ui(6), lineCap: .round))
        context.stroke(bones, with: .color(color), style: StrokeStyle(lineWidth: ui(3), lineCap: .round))
        let r = ui(4)
        for p in joints.values {
            context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(color))
        }
    }
}

/// Turns the skeletons on and off while playing.
struct SkeletonButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        HUDButton(icon: .skeleton, label: "Skeleton", isActive: app.settings.showsSkeleton) { app.settings.showsSkeleton.toggle() }
            .accessibilityAddTraits(app.settings.showsSkeleton ? .isSelected : [])
    }
}

extension TrackIdentity {
    func isAmong(_ players: Set<PlayerID>) -> Bool { playerID.map(players.contains) ?? false }
}
