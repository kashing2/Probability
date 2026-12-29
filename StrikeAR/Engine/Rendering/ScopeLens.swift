import Metal
import RealityKit
import StrikeCore
import UIKit

/// Magnifies the finished picture inside the lens of a scope and nowhere else, and draws the scope's reticle.
///
/// Runs after RealityKit has drawn a frame, so the camera picture and everything virtual are enlarged together.
@MainActor
final class ScopeLens {
    /// How far the weapon has to be up before the lens shows a picture.
    nonisolated static let startsAt = 0.72

    private struct Uniforms {
        /// In shares of the picture's width and height.
        var center = SIMD2<Float>.zero
        /// Share of the picture's height.
        var radius: Float = 0
        var zoom: Float = 1
        var opacity: Float = 0
        var padding: Float = 0
        var tint = SIMD4<Float>(1, 0.62, 0.18, 1)
    }

    /// Written by the main thread, read by the render thread.
    private final class Shared: @unchecked Sendable {
        private let lock = NSLock()
        private var value = Uniforms()
        var uniforms: Uniforms {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private let shared = Shared()
    private weak var view: ARView?
    private var pipeline: (any MTLComputePipelineState)?
    private var isRunning = false

    /// Nil when the shader cannot be built; the scope then shows the picture as it is.
    init?(view: ARView) {
        self.view = view
        guard let device = MTLCreateSystemDefaultDevice(), let library = try? device.makeLibrary(source: Self.source, options: nil),
              let function = library.makeFunction(name: "scope_lens"), let pipeline = try? device.makeComputePipelineState(function: function) else { return nil }
        self.pipeline = pipeline
    }

    /// Call every frame.
    /// - Parameter lens: middle and radius of the lens on the screen, nil without a scope.
    func update(lens: (center: CGPoint, radius: Double)?, zoom: Double, aim: Double, tint: UIColor) {
        guard let view, view.bounds.width > 0, view.bounds.height > 0, let lens, aim > Self.startsAt else { return stop() }
        var uniforms = Uniforms()
        uniforms.center = [Float(lens.center.x / view.bounds.width), Float(lens.center.y / view.bounds.height)]
        uniforms.radius = Float(lens.radius / view.bounds.height)
        uniforms.zoom = Float(zoom)
        uniforms.opacity = Float(Ease.smooth(aim, Self.startsAt, 0.96))
        var (r, g, b): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        tint.getRed(&r, green: &g, blue: &b, alpha: nil)
        uniforms.tint = [Float(r), Float(g), Float(b), 1]
        shared.uniforms = uniforms
        start()
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        view?.renderCallbacks.postProcess = nil
    }

    private func start() {
        guard !isRunning, let view, let pipeline else { return }
        isRunning = true
        view.renderCallbacks.postProcess = Self.pass(pipeline, shared)
    }

    /// Not on the main actor: RealityKit calls it from its render thread.
    private nonisolated static func pass(_ pipeline: any MTLComputePipelineState, _ shared: Shared) -> (ARView.PostProcessContext) -> Void {
        { context in
            guard let encoder = context.commandBuffer.makeComputeCommandEncoder() else { return }
            var uniforms = shared.uniforms
            encoder.setComputePipelineState(pipeline)
            encoder.setTexture(context.sourceColorTexture, index: 0)
            encoder.setTexture(writable(context.targetColorTexture), index: 1)
            encoder.setBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            let width = pipeline.threadExecutionWidth, height = pipeline.maxTotalThreadsPerThreadgroup / width
            let groups = MTLSize(width: (context.sourceColorTexture.width + width - 1) / width, height: (context.sourceColorTexture.height + height - 1) / height, depth: 1)
            encoder.dispatchThreadgroups(groups, threadsPerThreadgroup: MTLSize(width: width, height: height, depth: 1))
            encoder.endEncoding()
        }
    }

    /// Older GPUs cannot write to sRGB textures from a kernel.
    private nonisolated static func writable(_ texture: any MTLTexture) -> any MTLTexture {
        texture.device.supportsFamily(.apple2) ? texture : texture.makeTextureView(pixelFormat: .bgra8Unorm) ?? texture
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms { float2 center; float radius; float zoom; float opacity; float padding; float4 tint; };

    // Coverage of a line of the given half width, one pixel soft.
    static float line(float distance, float half_width) { return 1.0 - smoothstep(half_width - 0.5, half_width + 0.7, distance); }

    kernel void scope_lens(texture2d<float, access::sample> source [[texture(0)]],
                           texture2d<float, access::write> target [[texture(1)]],
                           constant Uniforms &u [[buffer(0)]],
                           uint2 id [[thread_position_in_grid]]) {
        if (id.x >= target.get_width() || id.y >= target.get_height()) { return; }
        constexpr sampler linear(filter::linear, address::clamp_to_edge);
        float2 size = float2(source.get_width(), source.get_height());
        float2 point = float2(id) + 0.5;
        float4 plain = source.sample(linear, point / size);
        float2 center = u.center * size;
        float radius = u.radius * size.y;
        float2 offset = point - center;
        float r = length(offset) / max(radius, 1.0);
        if (r >= 1.0 || u.opacity <= 0.0) { target.write(plain, id); return; }

        // Shots go to the middle of the screen, so that is what the middle of the lens shows.
        float bulge = 1.0 + 0.10 * r * r * r * r;
        float2 at = (size * 0.5 + offset * bulge / u.zoom) / size;
        float2 texel = 0.8 / size;
        float4 color = source.sample(linear, at);
        // Brings back some of the crispness that enlarging takes away.
        float4 around = (source.sample(linear, at + float2(texel.x, 0)) + source.sample(linear, at - float2(texel.x, 0))
                       + source.sample(linear, at + float2(0, texel.y)) + source.sample(linear, at - float2(0, texel.y))) * 0.25;
        color.rgb = max(color.rgb + (color.rgb - around.rgb) * 0.7, 0.0);
        color.rgb *= float3(0.97, 1.0, 0.985);
        color.rgb *= 1.0 - smoothstep(0.72, 1.0, r) * 0.92;

        // Reticle: fine cross with marks, thick arms, lit centre.
        float unit = max(1.0, size.y / 900.0);
        float2 d = abs(offset);
        float arms = max(line(d.x, 0.55 * unit) * step(radius * 0.07, d.y), line(d.y, 0.55 * unit) * step(radius * 0.07, d.x));
        arms = max(arms, max(line(d.x, 2.2 * unit) * step(radius * 0.56, d.y), line(d.y, 2.2 * unit) * step(radius * 0.56, d.x)));
        float spacing = radius * 0.105;
        float2 nearest = abs(d - round(d / spacing) * spacing);
        float2 step_index = round(d / spacing);
        float ticks = 0.0;
        if (step_index.x >= 1.0 && step_index.x <= 5.0) { ticks = max(ticks, line(nearest.x, 0.55 * unit) * step(d.y, radius * 0.022)); }
        if (step_index.y >= 1.0 && step_index.y <= 5.0) { ticks = max(ticks, line(nearest.y, 0.55 * unit) * step(d.x, radius * 0.022)); }
        color.rgb = mix(color.rgb, float3(0.02), max(arms, ticks) * 0.92);
        float distance = length(offset);
        float dot = 1.0 - smoothstep(2.4 * unit, 3.4 * unit, distance);
        float glow = exp(-distance / (5.0 * unit)) * 0.45;
        color.rgb = mix(color.rgb, u.tint.rgb, dot) + u.tint.rgb * glow * (1.0 - dot);
        target.write(float4(mix(plain.rgb, color.rgb, u.opacity), plain.a), id);
    }
    """
}
