// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal

/// Solid-color rectangle in pixel coordinates (origin top-left, Y down).
public struct Quad: Equatable, Sendable {
    public var x: Float, y: Float, width: Float, height: Float
    /// sRGB, **straight** (non-premultiplied) alpha, each component in 0...1.
    public var color: SIMD4<Float>

    public init(x: Float, y: Float, width: Float, height: Float, color: SIMD4<Float>) {
        self.x = x; self.y = y; self.width = width; self.height = height; self.color = color
    }
}

/// Draws solid-color quads with a single instanced draw call. The minimal scene that validates the
/// render infrastructure: pixel to NDC conversion (with Y flip), blending and readback.
///
/// Blending matches Godot's `BLEND_MODE_MIX` (`material_storage.cpp`): color `srcAlpha` /
/// `oneMinusSrcAlpha`, alpha `one` / `oneMinusSrcAlpha`, in sRGB.
public final class QuadRenderer {
    private struct Instance {
        var origin: SIMD2<Float>
        var size: SIMD2<Float>
        var color: SIMD4<Float>
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Instance { float2 origin; float2 size; float4 color; };
    struct VOut { float4 position [[position]]; float4 color; };
    vertex VOut quad_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                        constant Instance *instances [[buffer(0)]], constant float2 &viewport [[buffer(1)]]) {
        float2 corners[6] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 0), float2(1, 1), float2(0, 1) };
        Instance q = instances[iid];
        float2 p = q.origin + corners[vid] * q.size;            // pixels, origin at top, Y down
        VOut out;
        out.position = float4(p.x / viewport.x * 2.0 - 1.0, 1.0 - p.y / viewport.y * 2.0, 0.0, 1.0);
        out.color = q.color;
        return out;
    }
    fragment float4 quad_fs(VOut in [[stage_in]]) { return in.color; }
    """

    private let context: OffscreenContext
    private let pipeline: MTLRenderPipelineState

    public init(context: OffscreenContext) throws {
        self.context = context
        let library: MTLLibrary
        do {
            library = try context.device.makeLibrary(source: Self.source, options: nil)
        } catch {
            throw OffscreenError.shaderFailed("\(error)")
        }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "quad_vs")
        descriptor.fragmentFunction = library.makeFunction(name: "quad_fs")
        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        attachment.rgbBlendOperation = .add
        attachment.alphaBlendOperation = .add
        attachment.sourceRGBBlendFactor = .sourceAlpha
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        do {
            pipeline = try context.device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw OffscreenError.shaderFailed("\(error)")
        }
    }

    /// Encodes the quads **in array order** (the last one ends up on top).
    public func encode(_ quads: [Quad], viewport: (width: Int, height: Int), into encoder: MTLRenderCommandEncoder) {
        guard !quads.isEmpty else { return }
        let instances = quads.map {
            Instance(origin: SIMD2($0.x, $0.y), size: SIMD2($0.width, $0.height), color: $0.color)
        }
        var size = SIMD2<Float>(Float(viewport.width), Float(viewport.height))
        guard let buffer = context.device.makeBuffer(
            bytes: instances, length: MemoryLayout<Instance>.stride * instances.count, options: .storageModeShared)
        else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setVertexBuffer(buffer, offset: 0, index: 0)
        encoder.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: instances.count)
    }

    public func render(
        _ quads: [Quad], width: Int, height: Int,
        background: MTLClearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    ) throws -> RGBAImage {
        let frame = try context.render(width: width, height: height, clear: background) { encoder in
            self.encode(quads, viewport: (width, height), into: encoder)
        }
        return frame.image!
    }
}

/// Fixed scenes used by the golden image tests.
public enum QuadScenes {
    /// 4x4 grid of opaque colors, no overlap.
    public static func opaqueGrid(cell: Float = 16) -> [Quad] {
        var quads: [Quad] = []
        for row in 0..<4 {
            for col in 0..<4 {
                let r = Float(col) / 3, g = Float(row) / 3, b = 1 - Float(col + row) / 6
                quads.append(Quad(x: Float(col) * cell, y: Float(row) * cell, width: cell, height: cell, color: SIMD4(r, g, b, 1)))
            }
        }
        return quads
    }

    /// Three overlapping translucent rectangles: exercises blending and draw order.
    public static func overlappingTranslucent() -> [Quad] {
        [
            Quad(x: 8, y: 8, width: 64, height: 48, color: SIMD4(1, 0, 0, 0.5)),
            Quad(x: 40, y: 24, width: 64, height: 48, color: SIMD4(0, 1, 0, 0.5)),
            Quad(x: 24, y: 40, width: 64, height: 48, color: SIMD4(0, 0, 1, 0.5)),
        ]
    }

    /// `count` small quads scattered deterministically, for the GPU benchmark.
    public static func scatter(count: Int, width: Int, height: Int, size: Float = 16) -> [Quad] {
        var state: UInt64 = 0x1234_5678_9ABC_DEF0
        func next() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 24)
        }
        return (0..<count).map { _ in
            Quad(x: next() * Float(width - Int(size)), y: next() * Float(height - Int(size)), width: size, height: size,
                 color: SIMD4(next(), next(), next(), 0.8))
        }
    }
}
