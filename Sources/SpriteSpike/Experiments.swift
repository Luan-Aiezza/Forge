// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import ForgeRenderSpike
import ForgeTesting

/// Experimento isolado: instância compacta (48 bytes: origem, tamanho, UV, cor; sem matriz), com
/// textura `nearest`. Serve para separar o custo do **tamanho da instância** e das transformações
/// do custo da amostragem de textura.
enum CompactExperiment {
    private struct Instance48 {
        var origin: SIMD2<Float>
        var size: SIMD2<Float>
        var uv: SIMD4<Float>
        var color: SIMD4<Float>
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Instance { float2 origin; float2 size; float4 uv; float4 color; };
    struct VOut { float4 position [[position]]; float2 uv; float4 color; };
    vertex VOut vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                   constant Instance *instances [[buffer(0)]], constant float2 &viewport [[buffer(1)]]) {
        const float2 corners[4] = { float2(0, 0), float2(0, 1), float2(1, 1), float2(1, 0) };
        Instance q = instances[iid];
        float2 b = corners[vid];
        float2 v = q.origin + q.size * b;
        VOut o;
        o.position = float4(v.x / viewport.x * 2.0 - 1.0, 1.0 - v.y / viewport.y * 2.0, 0.0, 1.0);
        o.uv = q.uv.xy + q.uv.zw * b;
        o.color = q.color;
        return o;
    }
    fragment float4 fs(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]]) {
        return tex.sample(smp, in.uv) * in.color;
    }
    """

    static func gpuMilliseconds(context: OffscreenContext, count: Int, atlas: RGBAImage, width: Int, height: Int) -> Double? {
        guard let library = try? context.device.makeLibrary(source: source, options: nil) else { return nil }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "vs")
        d.fragmentFunction = library.makeFunction(name: "fs")
        let a = d.colorAttachments[0]!
        a.pixelFormat = .bgra8Unorm
        a.isBlendingEnabled = true
        a.sourceRGBBlendFactor = .sourceAlpha
        a.destinationRGBBlendFactor = .oneMinusSourceAlpha
        a.sourceAlphaBlendFactor = .one
        a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        guard let pipeline = try? context.device.makeRenderPipelineState(descriptor: d) else { return nil }

        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: atlas.width, height: atlas.height, mipmapped: false)
        td.usage = .shaderRead
        #if os(macOS)
        td.storageMode = .managed
        #else
        td.storageMode = .shared
        #endif
        let texture = context.device.makeTexture(descriptor: td)!
        atlas.pixels.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, atlas.width, atlas.height), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: atlas.width * 4)
        }
        let sd = MTLSamplerDescriptor()
        sd.minFilter = .nearest; sd.magFilter = .nearest
        let sampler = context.device.makeSamplerState(descriptor: sd)!

        var state: UInt64 = 0xC0FFEE
        func unit() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float((state >> 33) % 100_000) / 100_000
        }
        let instances = (0..<count).map { _ -> Instance48 in
            let tile = Int(unit() * 64) % 64
            return Instance48(
                origin: SIMD2(unit() * Float(width - 16), unit() * Float(height - 16)), size: SIMD2(16, 16),
                uv: SIMD4(Float(tile % 8) / 8, Float(tile / 8) / 8, 1.0 / 8, 1.0 / 8), color: SIMD4(unit(), unit(), unit(), 0.8))
        }
        let buffer = context.device.makeBuffer(bytes: instances, length: MemoryLayout<Instance48>.stride * count, options: .storageModeShared)!
        let indices: [UInt16] = [0, 1, 2, 0, 2, 3]
        let indexBuffer = context.device.makeBuffer(bytes: indices, length: 12, options: .storageModeShared)!
        var viewport = SIMD2<Float>(Float(width), Float(height))

        let result = Benchmark.measureReported("compact48", warmup: 3, iterations: 25) {
            let frame = try? context.render(width: width, height: height, readback: false) { encoder in
                encoder.setRenderPipelineState(pipeline)
                encoder.setVertexBuffer(buffer, offset: 0, index: 0)
                encoder.setVertexBytes(&viewport, length: 8, index: 1)
                encoder.setFragmentTexture(texture, index: 0)
                encoder.setFragmentSamplerState(sampler, index: 0)
                encoder.drawIndexedPrimitives(type: .triangle, indexCount: 6, indexType: .uint16, indexBuffer: indexBuffer,
                                              indexBufferOffset: 0, instanceCount: count)
            }
            return frame?.gpuMilliseconds ?? 0
        }
        return result.stats.median
    }
}
