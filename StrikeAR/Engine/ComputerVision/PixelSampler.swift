import CoreGraphics
import CoreVideo
import StrikeCore

/// Reads a few torso pixels from the camera and depth buffers. Nothing is copied or kept
/// apart from a 16-bin colour histogram and one distance.
struct PixelSampler {
    let image: CVPixelBuffer
    let depth: CVPixelBuffer?
    let mapper: CoordinateMapper

    func torsoColor(_ pose: BodyPose) -> ColorSignature? {
        guard CVPixelBufferGetPlaneCount(image) == 2, let points = torsoGrid(pose, columns: 8, rows: 10) else { return nil }
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        guard let lumaBase = CVPixelBufferGetBaseAddressOfPlane(image, 0),
              let chromaBase = CVPixelBufferGetBaseAddressOfPlane(image, 1) else { return nil }
        let width = CVPixelBufferGetWidth(image), height = CVPixelBufferGetHeight(image)
        let lumaStride = CVPixelBufferGetBytesPerRowOfPlane(image, 0)
        let chromaStride = CVPixelBufferGetBytesPerRowOfPlane(image, 1)
        let luma = lumaBase.assumingMemoryBound(to: UInt8.self)
        let chroma = chromaBase.assumingMemoryBound(to: UInt8.self)

        var samples: [(r: Double, g: Double, b: Double)] = []
        for point in points {
            let s = mapper.sensor(fromTracking: point)
            let x = Int(Double(s.x) * Double(width)), y = Int(Double(s.y) * Double(height))
            guard (0..<width).contains(x), (0..<height).contains(y) else { continue }
            let c = (y / 2) * chromaStride + (x / 2) * 2
            samples.append(Self.rgb(y: Double(luma[y * lumaStride + x]), cb: Double(chroma[c]), cr: Double(chroma[c + 1])))
        }
        return ColorSignature(samples: samples)
    }

    /// Median depth over the torso, ignoring invalid readings.
    func torsoDepth(_ pose: BodyPose) -> Double? {
        guard let depth, let points = torsoGrid(pose, columns: 4, rows: 5) else { return nil }
        let values = points.compactMap { Self.depth(in: depth, at: mapper.sensor(fromTracking: $0)) }.sorted()
        return values.count >= 5 ? values[values.count / 2] : nil
    }

    /// `point` is normalized sensor space.
    static func depth(in buffer: CVPixelBuffer, at point: CGPoint) -> Double? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_DepthFloat32 else { return nil }
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let x = Int(Double(point.x) * Double(width)), y = Int(Double(point.y) * Double(height))
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        let row = base.advanced(by: y * CVPixelBufferGetBytesPerRow(buffer)).assumingMemoryBound(to: Float32.self)
        let value = Double(row[x])
        return value.isFinite && value > 0.1 ? value : nil
    }

    /// Points across the inner 70% of the torso, away from the background at its edges.
    private func torsoGrid(_ pose: BodyPose, columns: Int, rows: Int) -> [CGPoint]? {
        guard let p = pose.torsoPolygon, p.count == 4 else { return nil }
        func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
            CGPoint(x: Double(a.x) + (Double(b.x) - Double(a.x)) * t, y: Double(a.y) + (Double(b.y) - Double(a.y)) * t)
        }
        var points: [CGPoint] = []
        for row in 0..<rows {
            let v = 0.15 + 0.7 * Double(row) / Double(rows - 1)
            let left = mix(p[0], p[3], v), right = mix(p[1], p[2], v)
            for column in 0..<columns { points.append(mix(left, right, 0.15 + 0.7 * Double(column) / Double(columns - 1))) }
        }
        return points
    }

    /// ITU-R BT.601 full range, the ARKit camera format.
    private static func rgb(y: Double, cb: Double, cr: Double) -> (r: Double, g: Double, b: Double) {
        func unit(_ v: Double) -> Double { min(1, max(0, v / 255)) }
        return (unit(y + 1.402 * (cr - 128)), unit(y - 0.344 * (cb - 128) - 0.714 * (cr - 128)), unit(y + 1.772 * (cb - 128)))
    }
}
