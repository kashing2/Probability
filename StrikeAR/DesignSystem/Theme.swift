import SwiftUI
import StrikeCore

enum Palette {
    static let obsidian = Color(hex: 0x090B0E)
    static let gunmetal = Color(hex: 0x171B21)
    static let graphite = Color(hex: 0x272D34)
    static let amber = Color(hex: 0xFFB547)
    static let warmWhite = Color(hex: 0xF2F3F5)
    static let damage = Color(hex: 0xE84B45)
    static let friendly = Color(hex: 0x56ACFF)
    static let success = Color(hex: 0x6DDB96)
    static let muted = Color(hex: 0x9AA3AE)
    static let line = Color(hex: 0x4A525C)
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: 1)
    }
}

extension AccentColor {
    var color: Color {
        switch self {
        case .amber: Palette.amber
        case .blue: Palette.friendly
        case .green: Palette.success
        case .violet: Color(hex: 0xA98BFF)
        case .cyan: Color(hex: 0x5FE0E6)
        case .coral: Color(hex: 0xFF8A6B)
        }
    }
}

extension Team {
    var color: Color { self == .alpha ? Palette.friendly : Palette.amber }
}

extension ReticleColor {
    var color: Color {
        switch self {
        case .white: Palette.warmWhite
        case .amber: Palette.amber
        case .green: Palette.success
        case .cyan: Color(hex: 0x5FE0E6)
        case .red: Palette.damage
        }
    }
}

extension Font {
    /// Condensed heavy system face for titles and numbers.
    static func display(_ size: CGFloat, weight: Font.Weight = .heavy) -> Font {
        .system(size: ui(size), weight: weight).width(.condensed)
    }

    static func label(_ size: CGFloat = 12, weight: Font.Weight = .semibold) -> Font {
        .system(size: ui(size), weight: weight).width(.condensed)
    }

    static func numeric(_ size: CGFloat) -> Font {
        .system(size: ui(size), weight: .bold).width(.condensed).monospacedDigit()
    }
}

/// Rectangle with two opposite corners cut off: the shared shape of the interface.
struct ChamferedRectangle: InsettableShape {
    var cut: CGFloat = 10
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        let c = min(cut, min(r.width, r.height) / 2)
        var path = Path()
        path.move(to: CGPoint(x: r.minX + c, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        path.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
        path.addLine(to: CGPoint(x: r.maxX - c, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        path.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
        path.closeSubpath()
        return path
    }

    func inset(by amount: CGFloat) -> ChamferedRectangle {
        var copy = self
        copy.inset += amount
        return copy
    }
}

struct Panel: ViewModifier {
    var tint: Color = Palette.gunmetal
    var opacity: Double = 0.82
    var cut: CGFloat = 12

    func body(content: Content) -> some View {
        content
            .background(ChamferedRectangle(cut: ui(cut)).fill(tint.opacity(opacity)))
            .overlay(ChamferedRectangle(cut: ui(cut)).strokeBorder(Palette.line.opacity(0.7), lineWidth: 1))
    }
}

extension View {
    func panel(tint: Color = Palette.gunmetal, opacity: Double = 0.82, cut: CGFloat = 12) -> some View {
        modifier(Panel(tint: tint, opacity: opacity, cut: cut))
    }
}
