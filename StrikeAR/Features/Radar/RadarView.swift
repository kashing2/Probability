import StrikeCore
import SwiftUI

extension RadarBlip.Kind {
    var color: Color {
        switch self {
        case .teammate: Palette.friendly
        case .foe, .opponent, .danger: Palette.damage
        case .special: Color(hex: 0xFF8A3C)
        case .boss: Color(hex: 0xFF3B7A)
        case .supply, .target, .objective: Palette.amber
        case .medical, .extraction: Palette.success
        case .mark: Color(hex: 0x5FE0E6)
        case .entry: Palette.muted
        case .hostage: Palette.warmWhite
        }
    }

    var title: String {
        switch self {
        case .teammate: "TEAMMATE"
        case .foe: "HOSTILE"
        case .special: "SPECIAL"
        case .boss: "BOSS"
        case .opponent: "OPPONENT"
        case .supply: "SUPPLIES"
        case .medical: "MEDICAL"
        case .objective: "OBJECTIVE"
        case .extraction: "EXTRACTION"
        case .mark: "MARK"
        case .danger: "DANGER"
        case .entry: "WAY IN"
        case .hostage: "HOSTAGE"
        case .target: "TARGET"
        }
    }
}

/// Draws the plan and everything on it. The small dial turns with the player; the large map stays still.
private struct RadarCanvas: View {
    let picture: RadarUnit.Picture
    let plan: RadarUnit.Plan?
    let style: RadarStyle
    var isLarge = false

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, size in
            let middle = CGPoint(x: size.width / 2, y: size.height / 2), radius = min(size.width, size.height) / 2
            drawPlan(context, middle, radius)
            drawDevice(context, middle, radius, size)
            // Important ones on top.
            for blip in picture.blips.sorted(by: { Self.order($0.kind) < Self.order($1.kind) }) { draw(blip, context, middle, radius) }
            if isLarge { drawNames(context, middle, radius) }
            drawPlayer(context, middle)
        }
        .accessibilityHidden(true)
    }

    private static func order(_ kind: RadarBlip.Kind) -> Int {
        switch kind {
        case .entry: 0
        case .supply, .medical: 1
        case .mark, .target: 2
        case .foe, .special, .opponent: 3
        default: 4
        }
    }

    private func drawPlan(_ base: GraphicsContext, _ middle: CGPoint, _ radius: CGFloat) {
        guard let plan else { return }
        var context = base
        let scale = radius / picture.range
        context.translateBy(x: middle.x, y: middle.y)
        if !isLarge { context.rotate(by: .radians(picture.view.yaw)) }
        context.scaleBy(x: scale, y: scale)
        let frame = CGRect(x: plan.x - picture.view.position.x, y: plan.z - picture.view.position.z, width: plan.width, height: plan.depth)
        context.draw(Image(decorative: plan.image, scale: 1).interpolation(.none), in: frame)
    }

    /// Rings, and what moves over them: every mode has its own instrument.
    private func drawDevice(_ context: GraphicsContext, _ middle: CGPoint, _ radius: CGFloat, _ size: CGSize) {
        let line = GraphicsContext.Shading.color(Palette.warmWhite.opacity(0.16))
        func circle(_ share: CGFloat) -> Path { Path(ellipseIn: CGRect(x: middle.x - radius * share, y: middle.y - radius * share, width: radius * share * 2, height: radius * share * 2)) }
        switch style {
        case .tactical:
            // Squares of one metre, fixed to the room.
            let step = radius / picture.range, turn = isLarge ? 0 : picture.view.yaw
            var grid = Path()
            let count = Int(max(size.width, size.height) / step / 1.4) + 1
            let x0 = picture.view.position.x.truncatingRemainder(dividingBy: 1), z0 = picture.view.position.z.truncatingRemainder(dividingBy: 1)
            for i in -count...count {
                let far = CGFloat(count) * step
                grid.move(to: CGPoint(x: (CGFloat(i) - x0) * step, y: -far))
                grid.addLine(to: CGPoint(x: (CGFloat(i) - x0) * step, y: far))
                grid.move(to: CGPoint(x: -far, y: (CGFloat(i) - z0) * step))
                grid.addLine(to: CGPoint(x: far, y: (CGFloat(i) - z0) * step))
            }
            context.stroke(grid.applying(CGAffineTransform(translationX: middle.x, y: middle.y).rotated(by: turn)), with: .color(Palette.warmWhite.opacity(0.09)), lineWidth: 0.7)
        case .motion:
            for share in [0.33, 0.66, 1] as [CGFloat] { context.stroke(circle(share), with: line, lineWidth: 0.8) }
            // The pulse runs outwards.
            let phase = CGFloat(picture.phase)
            context.stroke(circle(max(0.02, phase)), with: .color(Palette.success.opacity(0.75 * (1 - phase * 0.6))), lineWidth: ui(2.5))
            context.stroke(circle(max(0.01, phase - 0.06)), with: .color(Palette.success.opacity(0.25 * (1 - phase))), lineWidth: ui(6))
        case .sweep:
            for share in [0.5, 1] as [CGFloat] { context.stroke(circle(share), with: line, lineWidth: 0.8) }
            let turn = picture.phase * 2 * .pi
            for i in 0..<10 {
                let a = turn - Double(i) * 0.075 - .pi / 2
                var wedge = Path()
                wedge.move(to: middle)
                wedge.addLine(to: CGPoint(x: middle.x + cos(a) * radius, y: middle.y + sin(a) * radius))
                wedge.addLine(to: CGPoint(x: middle.x + cos(a - 0.08) * radius, y: middle.y + sin(a - 0.08) * radius))
                wedge.closeSubpath()
                context.fill(wedge, with: .color(Palette.amber.opacity(0.32 * (1 - Double(i) / 10))))
            }
        case .versus:
            for share in [0.5, 1] as [CGFloat] { context.stroke(circle(share), with: line, lineWidth: 0.8) }
        }
    }

    private func drawPlayer(_ base: GraphicsContext, _ middle: CGPoint) {
        var context = base
        context.translateBy(x: middle.x, y: middle.y)
        if isLarge { context.rotate(by: .radians(-picture.view.yaw)) }
        let reach = ui(isLarge ? 46 : 30)
        var cone = Path()
        cone.move(to: .zero)
        cone.addLine(to: CGPoint(x: -reach * 0.5, y: -reach))
        cone.addLine(to: CGPoint(x: reach * 0.5, y: -reach))
        cone.closeSubpath()
        context.fill(cone, with: .linearGradient(Gradient(colors: [Palette.warmWhite.opacity(0.35), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: -reach)))
        context.fill(Self.arrow(ui(isLarge ? 9 : 6)), with: .color(Palette.warmWhite))
    }

    /// Points up.
    private static func arrow(_ size: CGFloat) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: -size))
        path.addLine(to: CGPoint(x: size * 0.72, y: size * 0.8))
        path.addLine(to: CGPoint(x: 0, y: size * 0.35))
        path.addLine(to: CGPoint(x: -size * 0.72, y: size * 0.8))
        path.closeSubpath()
        return path
    }

    private func draw(_ blip: RadarBlip, _ base: GraphicsContext, _ middle: CGPoint, _ radius: CGFloat) {
        let place: (offset: CGSize, isOutside: Bool)
        if isLarge {
            // Uses the corners of the screen as well.
            let scale = radius / picture.range
            place = (CGSize(width: (blip.position.x - picture.view.position.x) * scale, height: (blip.position.z - picture.view.position.z) * scale), false)
        } else {
            place = RadarUnit.point(blip.position, picture, radius: radius, turns: true)
            guard !place.isOutside || blip.staysOnRim else { return }
        }
        var context = base
        context.translateBy(x: middle.x + place.offset.width, y: middle.y + place.offset.height)
        context.opacity = blip.strength
        let color = GraphicsContext.Shading.color(blip.kind.color), s = ui(isLarge ? 7 : 4.6)
        if place.isOutside {
            // At the rim: an arrow outwards.
            context.rotate(by: .radians(atan2(place.offset.width, -place.offset.height)))
            context.translateBy(x: 0, y: s)
            return context.fill(Self.arrow(s * 0.9), with: color)
        }
        func dot(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2)) }
        func box(_ w: CGFloat, _ h: CGFloat) -> Path { Path(CGRect(x: -w / 2, y: -h / 2, width: w, height: h)) }
        switch blip.kind {
        case .foe, .opponent, .special:
            context.fill(dot(s * 1.7), with: .color(blip.kind.color.opacity(0.22)))
            context.fill(dot(blip.kind == .special ? s : s * 0.8), with: color)
        case .boss:
            context.fill(dot(s * 2.4), with: .color(blip.kind.color.opacity(0.25)))
            context.fill(box(s * 1.9, s * 1.9).applying(CGAffineTransform(rotationAngle: .pi / 4)), with: color)
        case .teammate:
            if let heading = blip.heading {
                var turned = context
                turned.rotate(by: .radians((isLarge ? 0 : picture.view.yaw) - heading))
                turned.fill(Self.arrow(s * 1.25), with: color)
            } else { context.fill(dot(s), with: color) }
        case .medical:
            context.fill(box(s * 1.9, s * 0.7), with: color)
            context.fill(box(s * 0.7, s * 1.9), with: color)
        case .supply: context.fill(box(s * 1.4, s * 1.4), with: color)
        case .objective, .target: context.stroke(box(s * 1.7, s * 1.7).applying(CGAffineTransform(rotationAngle: .pi / 4)), with: color, lineWidth: ui(1.8))
        case .extraction:
            context.stroke(dot(s * 1.5), with: color, lineWidth: ui(1.8))
            context.fill(dot(s * 0.6), with: color)
        case .mark:
            context.stroke(dot(s * 1.2), with: color, lineWidth: ui(1.6))
            context.fill(box(ui(1.6), s * 1.2), with: color)
        case .danger:
            context.stroke(box(s * 1.6, s * 1.6), with: color, lineWidth: ui(1.8))
            context.fill(box(s * 0.7, s * 0.7), with: color)
        case .entry: context.stroke(box(s * 1.7, s * 1.1), with: color, lineWidth: ui(1.3))
        case .hostage: context.fill(dot(s * 0.9), with: color)
        }
    }

    /// Important and near ones first; a name that would cover another one is left out.
    private func drawNames(_ context: GraphicsContext, _ middle: CGPoint, _ radius: CGFloat) {
        let scale = radius / picture.range, me = picture.view.position
        var taken: [CGRect] = []
        let blips = picture.blips.filter { $0.kind != .entry }
            .map { (blip: $0, distance: ($0.position - me).flat.length) }
            .sorted { (-Self.order($0.blip.kind), $0.distance) < (-Self.order($1.blip.kind), $1.distance) }
        for (blip, distance) in blips {
            let text = context.resolve(Text("\(blip.name ?? blip.kind.title) \(distance.formatted(.number.precision(.fractionLength(1)))) M")
                .font(.label(11, weight: .bold)).foregroundStyle(blip.kind.color))
            let size = text.measure(in: CGSize(width: 400, height: 60))
            let at = CGPoint(x: middle.x + (blip.position.x - me.x) * scale, y: middle.y + (blip.position.z - me.z) * scale + ui(16))
            let frame = CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height)
            guard !taken.contains(where: { $0.intersects(frame) }) else { continue }
            taken.append(frame)
            var faded = context
            faded.opacity = blip.strength
            faded.draw(text, at: at)
        }
    }
}

/// Small dial in the corner. Tap to open the map.
struct RadarDial: View {
    let unit: RadarUnit
    var size: CGFloat = 116
    @Environment(AppModel.self) private var app

    var body: some View {
        let picture = unit.picture, isClose = unit.style == .motion && (picture.nearest ?? 9) < 2.2
        VStack(spacing: ui(3)) {
            Button {
                app.audio.play(.menuTap)
                unit.isExpanded = true
            } label: {
                RadarCanvas(picture: picture, plan: unit.plan, style: unit.style)
                    .frame(width: ui(size), height: ui(size)).background(Palette.obsidian.opacity(0.62)).clipShape(Circle())
                    .overlay(Circle().strokeBorder(isClose ? Palette.damage : Palette.warmWhite.opacity(0.45), lineWidth: ui(isClose ? 3 : 1.5)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Radar").accessibilityHint("Opens the map").accessibilityIdentifier("RADAR")
            caption(picture)
        }
    }

    private func caption(_ picture: RadarUnit.Picture) -> some View {
        Group {
            if unit.style == .motion {
                Text(picture.nearest.map { "\($0.formatted(.number.precision(.fractionLength(1)))) M" } ?? "NO MOVEMENT")
                    .foregroundStyle((picture.nearest ?? 9) < 2.2 ? Palette.damage : picture.nearest == nil ? Palette.muted : Palette.success)
            } else if let goal = Self.goal(picture) {
                HStack(spacing: ui(3)) {
                    Image(systemName: "location.north.fill").font(.system(size: ui(9), weight: .bold)).rotationEffect(.radians(goal.turn))
                    Text("\(goal.distance.formatted(.number.precision(.fractionLength(1)))) M")
                }
                .foregroundStyle(goal.color)
            } else {
                Text("\(Int(picture.range)) M").foregroundStyle(Palette.muted)
            }
        }
        .font(.numeric(13)).shadow(color: .black, radius: ui(2)).lineLimit(1)
    }

    /// Nearest thing to go to.
    private static func goal(_ picture: RadarUnit.Picture) -> (distance: Double, turn: Double, color: Color)? {
        let goals = picture.blips.filter { [.objective, .extraction, .mark].contains($0.kind) }
        guard let nearest = goals.min(by: { ($0.position - picture.view.position).flat.length < ($1.position - picture.view.position).flat.length }) else { return nil }
        return ((nearest.position - picture.view.position).flat.length, picture.view.bearing(to: nearest.position).turn, nearest.kind.color)
    }
}

extension View {
    /// The large map takes the place of the display: two sets of numbers on top of each other cannot be read.
    func hidden(behind map: RadarUnit) -> some View { opacity(map.isExpanded ? 0 : 1) }
}

/// The same plan over the whole screen. The game goes on behind it.
struct RadarMapView: View {
    let unit: RadarUnit
    let status: CameraStatus
    var canMark = false
    @Environment(AppModel.self) private var app

    var body: some View {
        let picture = unit.picture
        ZStack {
            Palette.obsidian.opacity(0.78).ignoresSafeArea()
            GeometryReader { proxy in
                RadarCanvas(picture: picture, plan: unit.plan, style: unit.style, isLarge: true)
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard canMark else { return }
                        let scale = min(proxy.size.width, proxy.size.height) / 2 / picture.range
                        let x = (location.x - proxy.size.width / 2) / scale, z = (location.y - proxy.size.height / 2) / scale
                        app.audio.play(.menuConfirm)
                        unit.mark(at: Vec3(picture.view.position.x + x, 0, picture.view.position.z + z))
                    }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(Self.description(picture)).accessibilityIdentifier("MAP")
            VStack {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: ui(1)) {
                        Text(unit.style.name).font(.display(22))
                        Text(canMark ? "TAP THE MAP TO MARK A PLACE FOR THE TEAM" : "ONE SQUARE METRE IS ONE SQUARE METRE OF YOUR ROOM").font(.label(12, weight: .bold)).foregroundStyle(Palette.muted)
                    }
                    Spacer()
                    HStack(spacing: ui(10)) {
                        TacticalButton("ZOOM \(Int(picture.range)) M", role: .quiet, height: 42) { unit.zoom() }.frame(width: ui(120))
                        TacticalButton("CLOSE MAP", icon: .close, role: .primary, height: 42) { unit.isExpanded = false }.frame(width: ui(150))
                    }
                }
                Spacer()
                HStack {
                    legend
                    Spacer()
                }
            }
            .padding(.horizontal, ui(20)).padding(.vertical, ui(12))
        }
        .transition(.opacity)
        // Without its place the map is wrong, and the player has to see the warning.
        .onChange(of: status.warning?.isLost == true, initial: true) { _, isLost in if isLost { unit.isExpanded = false } }
    }

    private var legend: some View {
        HStack(spacing: ui(12)) {
            ForEach([("WALL", Palette.warmWhite), ("COVER", Color(hex: 0xBE7832)), ("DOOR", Palette.success), ("WINDOW", Palette.friendly)], id: \.0) { name, color in
                HStack(spacing: ui(4)) {
                    Rectangle().fill(color).frame(width: ui(9), height: ui(9))
                    Text(name).font(.label(11, weight: .bold)).foregroundStyle(Palette.muted)
                }
            }
        }
    }

    private static func description(_ picture: RadarUnit.Picture) -> String {
        let foes = picture.blips.filter { [.foe, .special, .boss, .opponent].contains($0.kind) }.count
        return "Map, \(foes) hostile, \(picture.blips.filter { $0.kind == .teammate }.count) teammates"
    }
}

/// Real walls and hasty steps matter more than anything virtual.
struct SafetyBanner: View {
    let status: CameraStatus
    @Environment(AppModel.self) private var app

    var body: some View {
        ZStack {
            if let hazard = status.hazard {
                HStack(spacing: ui(10)) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: ui(22), weight: .black))
                    Text(hazard.message).font(.display(20, weight: .black))
                }
                .foregroundStyle(Palette.obsidian).padding(.horizontal, ui(18)).padding(.vertical, ui(10)).background(Palette.amber)
                .transition(.scale(scale: 1.15).combined(with: .opacity)).accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(.easeOut(duration: 0.12), value: status.hazard)
        .offset(y: ui(-70)).allowsHitTesting(false)
        .onChange(of: status.hazard) { _, new in
            guard new != nil else { return }
            app.haptics.play(.lowHealth)
            app.audio.play(.lowHealth)
        }
    }
}
