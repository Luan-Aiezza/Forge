// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import Testing

/// Verifica no GPU que uma página `r8Unorm` do atlas, vista com swizzle `(1, 1, 1, r)`, se comporta como o
/// atlas RGBA "branco com alfa" do Godot, usando o mesmo shader de sprite (sem variante de máscara).
@Suite struct AlphaMaskSwizzleTests {
    private let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct VOut { float4 position [[position]]; float2 uv; };
    vertex VOut vs(uint vid [[vertex_id]]) {
        float2 p = float2((vid << 1) & 2, vid & 2);
        VOut o; o.position = float4(p * 2 - 1, 0, 1); o.uv = float2(p.x, 1 - p.y); return o;
    }
    fragment float4 fs(VOut in [[stage_in]], texture2d<float> t [[texture(0)]]) {
        constexpr sampler s(filter::nearest, address::clamp_to_edge);
        return t.sample(s, in.uv);
    }
    """

    @Test(.enabled(if: MTLCreateSystemDefaultDevice() != nil))
    func r8WithOneOneOneRedSwizzleSamplesAsWhiteWithCoverageAlpha() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let queue = try #require(device.makeCommandQueue())
        let library = try device.makeLibrary(source: source, options: nil)
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "vs")
        desc.fragmentFunction = library.makeFunction(name: "fs")
        desc.colorAttachments[0].pixelFormat = .rgba8Unorm
        let pipeline = try device.makeRenderPipelineState(descriptor: desc)

        let coverage: [UInt8] = [0, 64, 128, 255]
        let r8 = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 4, height: 1, mipmapped: false)
        let page = try #require(device.makeTexture(descriptor: r8))
        page.replace(region: MTLRegionMake2D(0, 0, 4, 1), mipmapLevel: 0, withBytes: coverage, bytesPerRow: 4)
        let view = try #require(page.makeTextureView(
            pixelFormat: .r8Unorm, textureType: .type2D, levels: 0..<1, slices: 0..<1,
            swizzle: MTLTextureSwizzleChannels(red: .one, green: .one, blue: .one, alpha: .red)))

        let target = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 4, height: 1, mipmapped: false)
        target.usage = [.renderTarget, .shaderRead]
        target.storageMode = .shared
        let out = try #require(device.makeTexture(descriptor: target))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = out
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        let cmd = try #require(queue.makeCommandBuffer())
        let enc = try #require(cmd.makeRenderCommandEncoder(descriptor: pass))
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(view, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        var pixels = [UInt8](repeating: 0, count: 16)
        out.getBytes(&pixels, bytesPerRow: 16, from: MTLRegionMake2D(0, 0, 4, 1), mipmapLevel: 0)
        for i in 0..<4 {
            #expect(Array(pixels[(i * 4)..<(i * 4 + 4)]) == [255, 255, 255, coverage[i]], "pixel \(i): \(pixels[(i * 4)..<(i * 4 + 4)])")
        }
    }
}
