import StrikeCore
import SwiftUI

/// Original line icons on a 24-unit grid.
enum GameIcon {
    case play, join, target, loadout, settings, back, reload, swap, aim, fire, pause, host, card, check, close, star, skeleton
    case raid, coin, lock, shield, heal, overcharge, radar, jammer, cloak
    case frag, smoke, flash, armor
}

struct GameIconView: View {
    let icon: GameIcon
    var lineWidth: CGFloat = 2

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width, proxy.size.height) / 24
            icon.path.applying(CGAffineTransform(scaleX: scale, y: scale))
                .stroke(style: StrokeStyle(lineWidth: lineWidth * max(0.7, scale), lineCap: .square, lineJoin: .miter))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

private extension GameIcon {
    var path: Path {
        var p = Path()
        func line(_ points: [(CGFloat, CGFloat)], close: Bool = false) {
            guard let first = points.first else { return }
            p.move(to: CGPoint(x: first.0, y: first.1))
            for q in points.dropFirst() { p.addLine(to: CGPoint(x: q.0, y: q.1)) }
            if close { p.closeSubpath() }
        }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
            p.addEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        switch self {
        case .play: line([(7, 4), (19, 12), (7, 20)], close: true)
        case .join:
            line([(11, 4), (20, 4), (20, 20), (11, 20)])
            line([(3, 12), (14, 12)]); line([(10, 8), (14, 12), (10, 16)])
        case .target:
            circle(12, 12, 8); circle(12, 12, 2.5)
            line([(12, 1.5), (12, 5)]); line([(12, 19), (12, 22.5)]); line([(1.5, 12), (5, 12)]); line([(19, 12), (22.5, 12)])
        case .loadout:
            line([(2, 8), (19, 8), (22, 10), (22, 12), (14, 12), (12, 15), (8, 15), (6, 20), (2, 20), (4, 12), (2, 12)], close: true)
        case .settings:
            for (y, x) in [(6, 15), (12, 8), (18, 17)] as [(CGFloat, CGFloat)] {
                line([(3, y), (x - 2.5, y)]); circle(x, y, 2.5); line([(x + 2.5, y), (21, y)])
            }
        case .back: line([(14, 4), (6, 12), (14, 20)])
        case .reload:
            p.addArc(center: CGPoint(x: 12, y: 12), radius: 8, startAngle: .degrees(-40), endAngle: .degrees(250), clockwise: false)
            line([(18.5, 2), (18.5, 7), (13.5, 7)])
        case .swap:
            line([(4, 8), (20, 8)]); line([(16, 4), (20, 8), (16, 12)])
            line([(20, 16), (4, 16)]); line([(8, 12), (4, 16), (8, 20)])
        case .aim:
            line([(3, 8), (3, 3), (8, 3)]); line([(16, 3), (21, 3), (21, 8)])
            line([(21, 16), (21, 21), (16, 21)]); line([(8, 21), (3, 21), (3, 16)]); circle(12, 12, 2)
        case .fire:
            circle(12, 12, 9); circle(12, 12, 4)
        case .pause: line([(8, 5), (8, 19)]); line([(16, 5), (16, 19)])
        case .host:
            circle(12, 17, 1.5)
            p.move(to: CGPoint(x: 7, y: 12.5)); p.addQuadCurve(to: CGPoint(x: 17, y: 12.5), control: CGPoint(x: 12, y: 8))
            p.move(to: CGPoint(x: 3, y: 8.5)); p.addQuadCurve(to: CGPoint(x: 21, y: 8.5), control: CGPoint(x: 12, y: 1))
        case .card:
            line([(5, 3), (19, 3), (19, 21), (5, 21)], close: true)
            line([(8, 6), (12, 6), (12, 10), (8, 10)], close: true); line([(8, 14), (16, 14)]); line([(8, 17), (13, 17)])
        case .skeleton:
            circle(12, 4.5, 2.2)
            line([(5, 13), (7, 9), (17, 9), (19, 13)]); line([(12, 9), (12, 14)])
            line([(8, 21.5), (9.5, 14), (14.5, 14), (16, 21.5)])
        case .raid:
            line([(12, 2), (20, 7), (20, 17), (12, 22), (4, 17), (4, 7)], close: true)
            line([(8, 10), (10.5, 12.5)]); line([(16, 10), (13.5, 12.5)]); line([(9, 16.5), (12, 15), (15, 16.5)])
        case .coin:
            circle(12, 12, 9); line([(12, 6.5), (16, 12), (12, 17.5), (8, 12)], close: true)
        case .lock:
            line([(5, 11), (19, 11), (19, 21), (5, 21)], close: true); line([(8, 11), (8, 6), (10, 3.5), (14, 3.5), (16, 6), (16, 11)])
        case .shield: line([(12, 2.5), (20, 5.5), (19, 14), (12, 21.5), (5, 14), (4, 5.5)], close: true)
        case .heal: line([(9, 3), (15, 3), (15, 9), (21, 9), (21, 15), (15, 15), (15, 21), (9, 21), (9, 15), (3, 15), (3, 9), (9, 9)], close: true)
        case .overcharge: line([(14, 2), (5, 13.5), (11, 13.5), (9.5, 22), (19, 9.5), (13, 9.5)], close: true)
        case .radar:
            circle(12, 12, 9.5); circle(12, 12, 4.5); line([(12, 12), (18.7, 5.3)])
        case .jammer: line([(2, 12), (5, 12), (7, 5), (10, 19), (13, 3), (16, 21), (18, 12), (22, 12)])
        case .cloak:
            p.move(to: CGPoint(x: 2, y: 12)); p.addQuadCurve(to: CGPoint(x: 22, y: 12), control: CGPoint(x: 12, y: 2))
            p.addQuadCurve(to: CGPoint(x: 2, y: 12), control: CGPoint(x: 12, y: 22)); circle(12, 12, 3); line([(4, 20), (20, 4)])
        case .frag:
            circle(12, 14.5, 7); line([(9.5, 7.5), (9.5, 4), (14.5, 4), (14.5, 7.5)]); line([(14.5, 4.5), (19, 6), (19, 10)])
        case .smoke:
            circle(8, 14, 4.5); circle(15.5, 15, 5); circle(12, 8.5, 4.5)
        case .flash:
            circle(12, 12, 3.5)
            for i in 0..<8 {
                let a = CGFloat(i) * .pi / 4
                line([(12 + cos(a) * 6.5, 12 + sin(a) * 6.5), (12 + cos(a) * 10, 12 + sin(a) * 10)])
            }
        case .armor: line([(8, 3), (9.5, 6), (14.5, 6), (16, 3), (20, 5), (19, 11), (20, 21), (4, 21), (5, 11), (4, 5)], close: true)
        case .check: line([(4, 12), (10, 18), (20, 6)])
        case .close: line([(5, 5), (19, 19)]); line([(19, 5), (5, 19)])
        case .star: line([(12, 3), (14.6, 9), (21, 9.6), (16, 13.8), (17.6, 20.4), (12, 16.8), (6.4, 20.4), (8, 13.8), (3, 9.6), (9.4, 9)], close: true)
        }
        return p
    }
}

extension SkillID {
    var icon: GameIcon {
        switch self {
        case .shield: .shield
        case .heal: .heal
        case .overcharge: .overcharge
        case .radar: .radar
        case .jammer: .jammer
        case .cloak: .cloak
        }
    }
}

extension GadgetID {
    var icon: GameIcon {
        switch self {
        case .frag: .frag
        case .smoke: .smoke
        case .flash: .flash
        }
    }
}

/// STRIKE AR mark: a split hexagonal aperture around a striking bar.
struct LogoMark: Shape {
    /// 0 closed, 1 fully drawn.
    var progress: CGFloat = 1
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let outer = min(rect.width, rect.height) / 2, inner = outer * 0.74
        func point(_ i: Int, _ r: CGFloat, _ shift: CGFloat) -> CGPoint {
            let a = CGFloat(i) * .pi / 3 - .pi / 2
            return CGPoint(x: center.x + cos(a) * r + shift, y: center.y + sin(a) * r)
        }
        let gap = outer * 0.10 + outer * 0.5 * (1 - progress)
        var path = Path()
        for (indices, shift) in [([0, 1, 2, 3], gap), ([3, 4, 5, 6], -gap)] {
            path.move(to: point(indices[0], outer, shift))
            for i in indices.dropFirst() { path.addLine(to: point(i, outer, shift)) }
            for i in indices.reversed() { path.addLine(to: point(i, inner, shift)) }
            path.closeSubpath()
        }
        // Striking bar.
        let half = outer * 0.52 * progress, w = outer * 0.13
        path.move(to: CGPoint(x: center.x + half * 0.55 - w, y: center.y - half))
        path.addLine(to: CGPoint(x: center.x + half * 0.55 + w, y: center.y - half))
        path.addLine(to: CGPoint(x: center.x - half * 0.55 + w, y: center.y + half))
        path.addLine(to: CGPoint(x: center.x - half * 0.55 - w, y: center.y + half))
        path.closeSubpath()
        return path
    }
}
