// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import ForgeTesting

public enum SpriteBlend: UInt8, Sendable { case mix, premultiplied }
public enum SpriteFilter: UInt8, Sendable { case nearest, linear }

/// State that breaks a batch. Consecutive items with the same state become **one** draw call.
public struct SpriteState: Hashable, Sendable {
    public var texture: Int
    public var blend: SpriteBlend
    public var filter: SpriteFilter

    public init(texture: Int, blend: SpriteBlend = .mix, filter: SpriteFilter = .nearest) {
        self.texture = texture; self.blend = blend; self.filter = filter
    }
}

public struct SpriteBatch: Equatable, Sendable {
    public var state: SpriteState
    /// Positions in draw order (not original indices).
    public var range: Range<Int>
}

public enum SpriteBatcher {
    /// **Runs of consecutive items with the same state**, in draw order. Never reorders:
    /// like Godot, a batch only merges items that are already adjacent, because blend order is part of the result.
    public static func batches(order: [Int32], states: [SpriteState]) -> [SpriteBatch] {
        var result: [SpriteBatch] = []
        var start = 0
        for i in 1...max(order.count, 1) {
            guard !order.isEmpty else { break }
            if i == order.count || states[Int(order[i])] != states[Int(order[start])] {
                result.append(SpriteBatch(state: states[Int(order[start])], range: start..<i))
                start = i
            }
        }
        return result
    }
}

/// Simplified camera/viewport: the canvas 2×3 matrix, like Godot's `canvas_transform`.
public struct CanvasTransform: Sendable {
    public var x = SIMD2<Float>(1, 0)
    public var y = SIMD2<Float>(0, 1)
    public var origin = SIMD2<Float>(0, 0)
    public init() {}
    public init(translation: SIMD2<Float>, scale: Float = 1) {
        x = SIMD2(scale, 0); y = SIMD2(0, scale); origin = translation
    }
}

public struct SpriteFrameStats: Sendable {
    public var drawCalls = 0
    public var instances = 0
    public var instanceBytes: Int { instances * SpriteInstance.stride }
}

public enum QuadTopology: Sendable {
    /// 4 vertices with an index buffer `0,1,2, 0,2,3`.
    case indexed
    /// 6 vertices, no indices.
    case sixVertices
}

public struct SpriteRendererOptions: Sendable {
    public var topology: QuadTopology = .indexed
    /// Untextured fragment: isolates the sampling cost.
    public var solidFragment = false
    /// Textures in a per-instance indexed table: switching textures does **not** break the batch.
    public var textureTable = false
    public init(topology: QuadTopology = .indexed, solidFragment: Bool = false, textureTable: Bool = false) {
        self.topology = topology; self.solidFragment = solidFragment; self.textureTable = textureTable
    }
}

public final class SpriteRenderer {
    private struct Frame {
        var viewport: SIMD2<Float>
        var pixelSnap: UInt32
        var pad: UInt32 = 0
        var canvasX: SIMD2<Float>
        var canvasY: SIMD2<Float>
        var canvasOrigin: SIMD2<Float>
        var pad2 = SIMD2<Float>(0, 0)
    }

    private static let source = """
    #include <metal_stdlib>
    using namespace metal;
    struct Instance {
        float2 worldX; float2 worldY; float2 worldOrigin; float2 ninepatchPixelSize;
        float4 modulation; float4 ninepatchMargins; float4 dstRect; float4 srcRect;
        float2 pad; uint flags; uint instanceUniformsOffset; uint4 lights;
    };
    struct Frame {
        float2 viewport; uint pixelSnap; uint pad;
        float2 canvasX; float2 canvasY; float2 canvasOrigin; float2 pad2;
    };
    struct VOut { float4 position [[position]]; float2 uv; float4 color; };
    constant uint FLAG_TRANSPOSE = 1u << 5;

    VOut sprite_vertex(uint corner, Instance q, constant Frame &frame) {
        // Same corner generation as Godot's canvas shader.
        const float2 corners[4] = { float2(0, 0), float2(0, 1), float2(1, 1), float2(1, 0) };
        float2 b = corners[corner];
        float2 uv = q.srcRect.xy + abs(q.srcRect.zw) * ((q.flags & FLAG_TRANSPOSE) != 0 ? b.yx : b.xy);
        float2 flip = float2(q.srcRect.z < 0 ? 1.0 : 0.0, q.srcRect.w < 0 ? 1.0 : 0.0);
        float2 v = q.dstRect.xy + abs(q.dstRect.zw) * mix(b, float2(1.0) - b, flip);
        v = q.worldX * v.x + q.worldY * v.y + q.worldOrigin;               // item matrix
        v = frame.canvasX * v.x + frame.canvasY * v.y + frame.canvasOrigin; // camera
        if (frame.pixelSnap != 0) { v = floor(v + 0.5); uv += 1e-5; }       // pixel snapping
        VOut o;
        o.position = float4(v.x / frame.viewport.x * 2.0 - 1.0, 1.0 - v.y / frame.viewport.y * 2.0, 0.0, 1.0);
        o.uv = uv;
        o.color = q.modulation;
        return o;
    }
    // 4 vertices + indices (0,1,2, 0,2,3).
    vertex VOut sprite_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                          constant Instance *instances [[buffer(0)]], constant Frame &frame [[buffer(1)]]) {
        return sprite_vertex(vid, instances[iid], frame);
    }
    // 6 vertices, no indices.
    vertex VOut sprite_vs6(uint vid [[vertex_id]], uint iid [[instance_id]],
                           constant Instance *instances [[buffer(0)]], constant Frame &frame [[buffer(1)]]) {
        const uint corner[6] = { 0, 1, 2, 0, 2, 3 };
        return sprite_vertex(corner[vid], instances[iid], frame);
    }
    fragment float4 sprite_fs(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], sampler smp [[sampler(0)]]) {
        return tex.sample(smp, in.uv) * in.color;
    }
    // Without texture sampling, to isolate the cost of `sample`.
    fragment float4 sprite_fs_solid(VOut in [[stage_in]]) { return in.color; }
    // Texture table: the texture index comes from the instance (flags >> 16), so switching
    // textures does not break the batch. Up to 16 textures bound at once.
    struct VOutT { float4 position [[position]]; float2 uv; float4 color; uint texture [[flat]]; };
    vertex VOutT sprite_vst(uint vid [[vertex_id]], uint iid [[instance_id]],
                            constant Instance *instances [[buffer(0)]], constant Frame &frame [[buffer(1)]]) {
        VOut base = sprite_vertex(vid, instances[iid], frame);
        VOutT o; o.position = base.position; o.uv = base.uv; o.color = base.color; o.texture = instances[iid].flags >> 16;
        return o;
    }
    fragment float4 sprite_fst(VOutT in [[stage_in]], array<texture2d<float>, 16> textures [[texture(0)]],
                               sampler smp [[sampler(0)]]) {
        return textures[in.texture].sample(smp, in.uv) * in.color;
    }
    """

    private let context: OffscreenContext
    private let topology: QuadTopology
    private let options: SpriteRendererOptions
    private let indexBuffer: MTLBuffer
    private var pipelines: [SpriteBlend: MTLRenderPipelineState] = [:]
    private var samplers: [SpriteFilter: MTLSamplerState] = [:]
    private var textures: [MTLTexture] = []
    private var instanceBuffer: MTLBuffer?

    public convenience init(context: OffscreenContext, topology: QuadTopology) throws {
        try self.init(context: context, options: SpriteRendererOptions(topology: topology))
    }

    public init(context: OffscreenContext, options: SpriteRendererOptions = SpriteRendererOptions()) throws {
        self.context = context
        self.options = options
        self.topology = options.topology
        let indices: [UInt16] = [0, 1, 2, 0, 2, 3]
        indexBuffer = context.device.makeBuffer(bytes: indices, length: indices.count * 2, options: .storageModeShared)!
        let library: MTLLibrary
        do { library = try context.device.makeLibrary(source: Self.source, options: nil) } catch {
            throw OffscreenError.shaderFailed("\(error)")
        }
        for blend in [SpriteBlend.mix, .premultiplied] {
            let d = MTLRenderPipelineDescriptor()
            if options.textureTable {
                d.vertexFunction = library.makeFunction(name: "sprite_vst")
                d.fragmentFunction = library.makeFunction(name: "sprite_fst")
            } else {
                d.vertexFunction = library.makeFunction(name: topology == .indexed ? "sprite_vs" : "sprite_vs6")
                d.fragmentFunction = library.makeFunction(name: options.solidFragment ? "sprite_fs_solid" : "sprite_fs")
            }
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.rgbBlendOperation = .add
            a.alphaBlendOperation = .add
            // Blend modes: mix (src_alpha) and premultiplied alpha (one).
            a.sourceRGBBlendFactor = blend == .mix ? .sourceAlpha : .one
            a.destinationRGBBlendFactor = .oneMinusSourceAlpha
            a.sourceAlphaBlendFactor = .one
            a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            do { pipelines[blend] = try context.device.makeRenderPipelineState(descriptor: d) } catch {
                throw OffscreenError.shaderFailed("\(error)")
            }
        }
        for filter in [SpriteFilter.nearest, .linear] {
            let s = MTLSamplerDescriptor()
            s.minFilter = filter == .nearest ? .nearest : .linear
            s.magFilter = s.minFilter
            s.sAddressMode = .clampToEdge
            s.tAddressMode = .clampToEdge
            samplers[filter] = context.device.makeSamplerState(descriptor: s)
        }
    }

    /// Uploads the image to the GPU (`rgba8Unorm`, no gamma conversion). Returns the texture id.
    public func makeTexture(_ image: RGBAImage) -> Int {
        let d = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: image.width, height: image.height, mipmapped: false)
        d.usage = .shaderRead
        #if os(macOS)
        d.storageMode = .managed
        #else
        d.storageMode = .shared
        #endif
        let texture = context.device.makeTexture(descriptor: d)!
        image.pixels.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0,
                            withBytes: $0.baseAddress!, bytesPerRow: image.width * 4)
        }
        textures.append(texture)
        return textures.count - 1
    }

    /// Writes the instances **in draw order** and emits one draw per batch.
    @discardableResult
    public func encode(
        instances: [SpriteInstance], states: [SpriteState], order: [Int32], viewport: (width: Int, height: Int),
        canvas: CanvasTransform = CanvasTransform(), pixelSnap: Bool = false, into encoder: MTLRenderCommandEncoder
    ) -> SpriteFrameStats {
        var stats = SpriteFrameStats()
        guard !order.isEmpty else { return stats }
        let needed = order.count * SpriteInstance.stride
        if instanceBuffer == nil || instanceBuffer!.length < needed {
            instanceBuffer = context.device.makeBuffer(length: needed, options: .storageModeShared)
        }
        let buffer = instanceBuffer!
        let base = buffer.contents().bindMemory(to: SpriteInstance.self, capacity: order.count)
        instances.withUnsafeBufferPointer { source in
            for (i, original) in order.enumerated() {
                base[i] = source[Int(original)]
                if options.textureTable { base[i].flags |= UInt32(states[Int(original)].texture) << 16 }
            }
        }
        // With a texture table, the texture is not part of the batch key.
        let keyStates = options.textureTable
            ? states.map { SpriteState(texture: 0, blend: $0.blend, filter: $0.filter) } : states
        if options.textureTable {
            var table = textures
            while table.count < 16 { table.append(textures[0]) }
            encoder.setFragmentTextures(Array(table.prefix(16)), range: 0..<16)
        }

        var frame = Frame(
            viewport: SIMD2(Float(viewport.width), Float(viewport.height)), pixelSnap: pixelSnap ? 1 : 0,
            canvasX: canvas.x, canvasY: canvas.y, canvasOrigin: canvas.origin)
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)

        for batch in SpriteBatcher.batches(order: order, states: keyStates) {
            encoder.setRenderPipelineState(pipelines[batch.state.blend]!)
            if !options.textureTable { encoder.setFragmentTexture(textures[batch.state.texture], index: 0) }
            encoder.setFragmentSamplerState(samplers[batch.state.filter], index: 0)
            // Each batch reads instances from its own offset; `instance_id` restarts at 0.
            encoder.setVertexBuffer(buffer, offset: batch.range.lowerBound * SpriteInstance.stride, index: 0)
            switch topology {
            case .indexed:
                encoder.drawIndexedPrimitives(
                    type: .triangle, indexCount: 6, indexType: .uint16, indexBuffer: indexBuffer,
                    indexBufferOffset: 0, instanceCount: batch.range.count)
            case .sixVertices:
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: batch.range.count)
            }
            stats.drawCalls += 1
        }
        stats.instances = order.count
        return stats
    }
}
