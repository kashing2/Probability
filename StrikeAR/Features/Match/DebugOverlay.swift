import StrikeCore
import SwiftUI

/// Skeletons, hit regions, phone positions and performance numbers. Off by default.
struct TrackingOverlay: View {
    let scene: GameScene
    let names: [PlayerID: String]
    let showsDebug: Bool

    var body: some View {
        // Snapshots are not observable at 60 Hz on purpose; the overlay polls them.
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !showsDebug && !scene.tracking.isSimulated)) { _ in
            // Read outside the canvas: SwiftUI may skip a canvas whose captured values have not changed.
            let snapshot = scene.tracking.snapshot, hidden = scene.hiddenPlayers
            Canvas { context, _ in
                guard showsDebug || scene.tracking.isSimulated else { return }
                draw(snapshot, hidden: hidden, in: &context)
            }
        }
        .ignoresSafeArea()
    }

    private func draw(_ snapshot: TrackingSnapshot, hidden: Set<PlayerID>, in context: inout GraphicsContext) {
        let mapper = scene.mapper
        for person in snapshot.people {
            // In a simulation this figure is the only visible trace of the player.
            if scene.tracking.isSimulated, !person.identity.isAmong(hidden) { drawFigure(person, mapper, &context) }
            guard showsDebug else { continue }
            let color = Self.color(person.identity)
            for region in HitRegionBuilder.regions(for: person.pose) {
                switch region.shape {
                case .polygon(let points):
                    var path = Path()
                    path.addLines(points.map(mapper.screen(fromTracking:)))
                    path.closeSubpath()
                    context.fill(path, with: .color(color.opacity(0.25)))
                    context.stroke(path, with: .color(color), lineWidth: 1.5)
                case .capsule(let a, let b, let radius):
                    var path = Path()
                    path.addLines([mapper.screen(fromTracking: a), mapper.screen(fromTracking: b)])
                    context.stroke(path, with: .color(color.opacity(0.25)),
                                   style: StrokeStyle(lineWidth: radius * 2 * mapper.screenScale, lineCap: .round))
                }
            }
            for joint in person.pose.joints.values {
                let p = mapper.screen(fromTracking: joint.position)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(Palette.warmWhite.opacity(joint.confidence)))
            }
            if let center = person.pose.torsoCenter {
                let distance = person.distance.map { String(format: " %.1fm", $0) } ?? ""
                context.draw(Text("#\(person.id) \(Self.label(person.identity, names)) \(Int(person.confidence * 100))%\(distance)")
                    .font(.label(12, weight: .bold)).foregroundStyle(color), at: mapper.screen(fromTracking: center))
            }
        }
        guard showsDebug else { return }
        for phone in snapshot.phones {
            guard let point = phone.point else { continue }
            let p = mapper.screen(fromTracking: point)
            context.stroke(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(Palette.success), lineWidth: 2)
            context.draw(Text("\(names[phone.player] ?? phone.player.description) \(String(format: "%.1fm", phone.distance))")
                .font(.label(12, weight: .bold)).foregroundStyle(Palette.success), at: CGPoint(x: p.x, y: p.y - 18))
        }
    }

    private func drawFigure(_ person: TrackedPerson, _ mapper: CoordinateMapper, _ context: inout GraphicsContext) {
        let fill = GraphicsContext.Shading.color(person.identity.playerID == nil ? Palette.line : Palette.muted)
        for region in HitRegionBuilder.regions(for: person.pose) {
            var path = Path()
            switch region.shape {
            case .polygon(let points):
                path.addLines(points.map(mapper.screen(fromTracking:)))
                path.closeSubpath()
                context.fill(path, with: fill)
            case .capsule(let a, let b, let radius):
                path.addLines([mapper.screen(fromTracking: a), mapper.screen(fromTracking: b)])
                context.stroke(path, with: fill, style: StrokeStyle(lineWidth: radius * 2 * mapper.screenScale, lineCap: .round))
            }
        }
        guard let center = person.pose.torsoCenter else { return }
        let name = person.identity.playerID.flatMap { names[$0] } ?? "BYSTANDER"
        context.draw(Text(name).font(.label(12, weight: .bold)).foregroundStyle(Palette.obsidian), at: mapper.screen(fromTracking: center))
    }

    private static func color(_ identity: TrackIdentity) -> Color {
        switch identity {
        case .identified: Palette.success
        case .tentative: Palette.amber
        case .ambiguous: Palette.damage
        case .unknown: Palette.muted
        }
    }

    private static func label(_ identity: TrackIdentity, _ names: [PlayerID: String]) -> String {
        switch identity {
        case .identified(let id, let c): "\(names[id] ?? id.description) \(Int(c * 100))%"
        case .tentative(let id, let c): "\(id)? \(Int(c * 100))%"
        case .ambiguous: "AMBIGUOUS"
        case .unknown: "UNKNOWN"
        }
    }
}

struct DiagnosticsPanel: View {
    let status: CameraStatus
    let thermal: ThermalLevel
    var room: RoomSession?

    var body: some View {
        let d = status.diagnostics
        VStack(alignment: .leading, spacing: ui(2)) {
            line("FPS", String(format: "%.0f", d.framesPerSecond))
            line("VISION", String(format: "%.0f ms @ %.1f Hz, %d skipped", d.visionMilliseconds, d.visionRate, d.skippedFrames))
            line("CAMERA", "\(Int(d.cameraResolution.width))×\(Int(d.cameraResolution.height))\(d.hasDepth ? " + DEPTH" : "")")
            line("THERMAL", "\(thermal)".uppercased())
            line("MEMORY", String(format: "%.0f MB", PerformanceMonitor.memoryUsage))
            if let room {
                line("PING", room.roundTrip.map { String(format: "%.0f ms", $0 * 1000) } ?? "–")
                let traffic = room.traffic
                line("SENT", "\(traffic.messagesSent) messages, \(traffic.bytesSent / 1024) KB")
                line("RECEIVED", "\(traffic.messagesReceived) messages, \(traffic.bytesReceived / 1024) KB")
                ForEach(room.log.entries) { entry in line(String(format: "%.1f", entry.time.truncatingRemainder(dividingBy: 1000)), entry.text) }
            }
        }
        .padding(ui(8)).background(Palette.obsidian.opacity(0.7)).allowsHitTesting(false)
    }

    private func line(_ label: String, _ value: String) -> some View {
        Text("\(label) \(value)").font(.system(size: 10, weight: .medium, design: .monospaced)).foregroundStyle(Palette.success)
    }
}
