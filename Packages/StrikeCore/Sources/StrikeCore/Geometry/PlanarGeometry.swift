#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

extension CGPoint {
    func distance(to other: CGPoint) -> Double {
        let dx = Double(x - other.x)
        let dy = Double(y - other.y)
        return (dx * dx + dy * dy).squareRoot()
    }

    func midpoint(to other: CGPoint) -> CGPoint {
        CGPoint(x: (x + other.x) / 2, y: (y + other.y) / 2)
    }

    func lerp(to other: CGPoint, _ t: Double) -> CGPoint {
        CGPoint(x: Double(x) + (Double(other.x) - Double(x)) * t,
                y: Double(y) + (Double(other.y) - Double(y)) * t)
    }

    func distance(toSegmentFrom a: CGPoint, to b: CGPoint) -> Double {
        let abx = Double(b.x - a.x)
        let aby = Double(b.y - a.y)
        let lengthSquared = abx * abx + aby * aby
        guard lengthSquared > 1e-12 else { return distance(to: a) }
        let t = ((Double(x - a.x) * abx) + (Double(y - a.y) * aby)) / lengthSquared
        return distance(to: a.lerp(to: b, min(1, max(0, t))))
    }
}

extension CGRect {
    var area: Double { isNull ? 0 : Double(width) * Double(height) }
    var center: CGPoint { CGPoint(x: midX, y: midY) }

    /// Intersection over union.
    func overlap(with other: CGRect) -> Double {
        let shared = intersection(other).area
        let total = area + other.area - shared
        return total > 0 ? shared / total : 0
    }

    /// Intersection relative to the smaller rectangle. Catches a distant player
    /// passing behind a near one, which plain IoU understates.
    func containment(with other: CGRect) -> Double {
        let smaller = min(area, other.area)
        return smaller > 0 ? intersection(other).area / smaller : 0
    }

    init(enclosing points: [CGPoint]) {
        guard let first = points.first else {
            self = .null
            return
        }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        self.init(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

enum Polygon {
    /// Even-odd point containment.
    static func contains(_ point: CGPoint, in vertices: [CGPoint]) -> Bool {
        guard vertices.count >= 3 else { return false }
        var inside = false
        var j = vertices.count - 1
        for i in vertices.indices {
            let a = vertices[i], b = vertices[j]
            if (a.y > point.y) != (b.y > point.y) {
                let crossing = (b.x - a.x) * (point.y - a.y) / (b.y - a.y) + a.x
                if point.x < crossing { inside.toggle() }
            }
            j = i
        }
        return inside
    }
}
