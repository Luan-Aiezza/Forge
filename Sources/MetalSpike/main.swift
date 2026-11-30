// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import simd

// Spike da Fase 0: N sprites com 1 draw call (instancing), render offscreen, tempo medido pela GPU.
// Uso: MetalSpike [quantidade=10000] [quadros=300]

let count = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 10_000 : 10_000
let frames = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) ?? 300 : 300
let width = 1920, height = 1080

let source = """
#include <metal_stdlib>
using namespace metal;
struct Sprite { float2 position; float2 size; float4 color; };
struct VOut { float4 position [[position]]; float4 color; };
vertex VOut vs(uint vid [[vertex_id]], uint iid [[instance_id]],
               constant Sprite *sprites [[buffer(0)]], constant float2 &viewport [[buffer(1)]]) {
    float2 corners[6] = { {0,0},{1,0},{0,1},{1,0},{1,1},{0,1} };
    Sprite s = sprites[iid];
    float2 p = s.position + corners[vid] * s.size;
    VOut o;
    o.position = float4(p / viewport * 2.0 - 1.0, 0, 1);
    o.color = s.color;
    return o;
}
fragment float4 fs(VOut in [[stage_in]]) { return in.color; }
"""

struct Sprite { var position: SIMD2<Float>; var size: SIMD2<Float>; var color: SIMD4<Float> }

guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
    print("sem dispositivo Metal"); exit(1)
}
let library = try device.makeLibrary(source: source, options: nil)
let desc = MTLRenderPipelineDescriptor()
desc.vertexFunction = library.makeFunction(name: "vs")
desc.fragmentFunction = library.makeFunction(name: "fs")
desc.colorAttachments[0].pixelFormat = .bgra8Unorm
desc.colorAttachments[0].isBlendingEnabled = true
desc.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
desc.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
let pipeline = try device.makeRenderPipelineState(descriptor: desc)

var sprites = (0..<count).map { _ in
    Sprite(position: .init(Float.random(in: 0..<1900), Float.random(in: 0..<1060)),
           size: .init(repeating: 16),
           color: .init(Float.random(in: 0...1), Float.random(in: 0...1), Float.random(in: 0...1), 0.8))
}
let buffer = device.makeBuffer(length: MemoryLayout<Sprite>.stride * count, options: .storageModeShared)!
var viewport = SIMD2<Float>(Float(width), Float(height))

let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
td.usage = .renderTarget
td.storageMode = .private
let target = device.makeTexture(descriptor: td)!

var gpuTimes: [Double] = [], cpuTimes: [Double] = []
for _ in 0..<frames {
    let t0 = DispatchTime.now().uptimeNanoseconds
    // Atualiza posições a cada quadro (simula o jogo mexendo nos sprites).
    sprites.withUnsafeMutableBufferPointer { p in
        for i in 0..<p.count { p[i].position.x += 0.5; if p[i].position.x > 1900 { p[i].position.x = 0 } }
        memcpy(buffer.contents(), p.baseAddress!, MemoryLayout<Sprite>.stride * count)
    }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = target
    pass.colorAttachments[0].loadAction = .clear
    pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1)
    pass.colorAttachments[0].storeAction = .store
    let cb = queue.makeCommandBuffer()!
    let enc = cb.makeRenderCommandEncoder(descriptor: pass)!
    enc.setRenderPipelineState(pipeline)
    enc.setVertexBuffer(buffer, offset: 0, index: 0)
    enc.setVertexBytes(&viewport, length: MemoryLayout<SIMD2<Float>>.size, index: 1)
    enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count)
    enc.endEncoding()
    cb.commit()
    cb.waitUntilCompleted()
    cpuTimes.append(Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6)
    gpuTimes.append((cb.gpuEndTime - cb.gpuStartTime) * 1000)
}

func stats(_ a: [Double]) -> String {
    let s = a.dropFirst(10).sorted()  // descarta aquecimento
    return String(format: "média %.3f ms | p50 %.3f | p99 %.3f | máx %.3f",
                  s.reduce(0, +) / Double(s.count), s[s.count / 2], s[Int(Double(s.count) * 0.99)], s.last!)
}
print("GPU: \(device.name) | \(count) sprites, 1 draw call, \(width)x\(height), \(frames) quadros")
print("tempo de GPU  \(stats(gpuTimes))")
print("quadro total  \(stats(cpuTimes))  (CPU: atualiza + codifica + espera a GPU)")
