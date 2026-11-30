// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal

public enum SpriteBlend: UInt8, Sendable, CaseIterable { case mix, premultiplied, add, multiply }
public enum SpriteFilter: UInt8, Sendable { case nearest, linear }

/// State that breaks a batch. Consecutive items with the same state become one draw call.
public struct SpriteState: Hashable, Sendable {
    public var texture: Int
    public var blend: SpriteBlend
    public var filter: SpriteFilter
    /// 0 = default shader; otherwise the id returned by `SpriteRenderer.makeMaterial`.
    public var material: Int
    /// Window clip rect in pixels (x, y, width, height), or `nil` for the whole screen.
    public var clip: SIMD4<Int32>?
    /// Normal map texture for sprites lit by `Light2D`; `nil` = no map.
    public var normal: Int?

    public init(texture: Int, blend: SpriteBlend = .mix, filter: SpriteFilter = .nearest, material: Int = 0, clip: SIMD4<Int32>? = nil, normal: Int? = nil) {
        self.texture = texture; self.blend = blend; self.filter = filter; self.material = material; self.clip = clip; self.normal = normal
    }
}

public struct SpriteBatch: Equatable, Sendable {
    public var state: SpriteState
    /// Positions in draw order (not original indices).
    public var range: Range<Int>
}

public enum SpriteBatcher {
    /// Runs of consecutive items with the same state, in draw order. Never reorders:
    /// Godot only merges items that are already adjacent (`_render_batch_items` in
    /// `renderer_canvas_render_rd.cpp`), because blend order is part of the result.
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

/// Camera/viewport: the canvas 2x3 matrix, like Godot's `canvas_transform`.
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

public final class SpriteRenderer { // swiftlint:disable:this type_body_length
    /// Ambient light (`canvasModulate`): multiplies everything drawn except items with `Flags.noAmbient`.
    public var ambient = SIMD3<Float>(1, 1, 1)
    /// Lights for sprites with normal maps; per light two `float4`: (x, y, radius, height) and (color * energy, 0). At most 8.
    public var lightData: [SIMD4<Float>] = []
    public static let maxLights = 8
    /// Occluder segments (x1, y1, x2, y2, world space) that shadow lit sprites (up to `maxSegments`).
    public var occluderSegments: [SIMD4<Float>] = []
    public static let maxSegments = 128
    private lazy var flatNormal: Int = makeTexture(width: 1, height: 1, rgba: [128, 128, 255, 255])
    private struct Frame {
        var viewport: SIMD2<Float>
        var pixelSnap: UInt32
        var pad: UInt32 = 0
        var canvasX: SIMD2<Float>
        var canvasY: SIMD2<Float>
        var canvasOrigin: SIMD2<Float>
        var time: Float = 0
        var pad3: Float = 0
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
        float2 canvasX; float2 canvasY; float2 canvasOrigin; float time; float pad3;
    };
    struct VOut {
        float4 position [[position]]; float2 uv; float4 color; float2 local; uint flags [[flat]];
        float3 lightInfo [[flat]]; float shin [[flat]]; float4 aux [[flat]]; float2 wpos; float4 axes [[flat]];
    };
    constant uint FLAG_TRANSPOSE = 1u << 5;
    constant uint FLAG_MESHUV = 1u << 10;    // triangle with its own UVs: uv = aux.xy + local.x * aux.zw + local.y * lightInfo.xy
    constant uint FLAG_LIT = 1u << 8;        // lit by lights using the normal map (texture 1)
    constant uint FLAG_NOAMBIENT = 1u << 9;  // ignores ambient light (lights, debug)
    constant uint FLAG_WORLDUV = 1u << 7;    // uv from world position (shadowed light): center in ninepatchPixelSize, radius in pad.x
    constant uint FLAG_TRIANGLE = 1u << 6;   // only the x + y <= 1 half of the quad (triangulated polygons)

    #ifdef FORGE_HAS_VERTEX
    float2 forge_vertex(float2 position, float2 uv, float time);   // defined by the user snippet
    #endif

    VOut sprite_vertex(uint corner, Instance q, constant Frame &frame) {
        // Same corner generation as Godot's canvas (renderer_rd/shaders/canvas.glsl).
        const float2 corners[4] = { float2(0, 0), float2(0, 1), float2(1, 1), float2(1, 0) };
        float2 b = corners[corner];
        float2 uv = q.srcRect.xy + abs(q.srcRect.zw) * ((q.flags & FLAG_TRANSPOSE) != 0 ? b.yx : b.xy);
        float2 flip = float2(q.srcRect.z < 0 ? 1.0 : 0.0, q.srcRect.w < 0 ? 1.0 : 0.0);
        float2 v = q.dstRect.xy + abs(q.dstRect.zw) * mix(b, float2(1.0) - b, flip);
        #ifdef FORGE_HAS_VERTEX
        v = forge_vertex(v, uv, frame.time);                                // hook: item local space, in pixels
        #endif
        v = q.worldX * v.x + q.worldY * v.y + q.worldOrigin;               // item matrix
        float2 worldPos = v;
        v = frame.canvasX * v.x + frame.canvasY * v.y + frame.canvasOrigin; // camera
        if (frame.pixelSnap != 0) { v = floor(v + 0.5); uv += 1e-5; }       // same as Godot
        VOut o;
        o.position = float4(v.x / frame.viewport.x * 2.0 - 1.0, 1.0 - v.y / frame.viewport.y * 2.0, 0.0, 1.0);
        o.uv = uv;
        o.color = q.modulation;
        o.local = b;
        o.flags = q.flags;
        o.lightInfo = float3(q.ninepatchPixelSize, q.pad.x);
        o.shin = q.pad.y;
        o.aux = float4(q.srcRect.xy, q.ninepatchMargins.xy);
        o.wpos = worldPos;
        o.axes = float4(q.worldX, q.worldY);
        return o;
    }

    // Per-pixel lighting for sprites with normal maps. `ld`: 3 float4 per light: (x, y, radius, height), (color * energy, shadow 0/1), (specular, 0, 0, 0).
    // `seg`: [0].x = segment count; then (x1, y1, x2, y2) of the occluders (shadows of lit sprites).
    bool blocked(float2 a, float2 b, constant float4 *seg) {
        int n = int(seg[0].x);
        float2 d = b - a;
        for (int i = 1; i <= n; i++) {
            float2 c = seg[i].xy, e = seg[i].zw - seg[i].xy;
            float den = d.x * e.y - d.y * e.x;
            if (abs(den) < 1e-6) continue;
            float2 ac = c - a;
            float t = (ac.x * e.y - ac.y * e.x) / den;
            float u = (ac.x * d.y - ac.y * d.x) / den;
            if (t > 0.001 && t < 0.999 && u >= 0.0 && u <= 1.0) return true;
        }
        return false;
    }
    float2 pick_uv(VOut in) {
        if ((in.flags & FLAG_MESHUV) != 0) return in.aux.xy + in.local.x * in.aux.zw + in.local.y * in.lightInfo.xy;
        if ((in.flags & FLAG_WORLDUV) != 0) return (in.wpos - in.lightInfo.xy) / (2.0 * in.lightInfo.z) + 0.5;
        return in.uv;
    }
    float4 apply_lighting(float4 c, VOut in, texture2d<float> ntex, sampler smp, constant float4 *ld, constant float4 &amb, constant float4 *seg) {
        if ((in.flags & FLAG_NOAMBIENT) != 0) return c;
        float3 light = amb.xyz;
        float3 spec = float3(0.0);
        if ((in.flags & FLAG_LIT) != 0) {
            float3 n = ntex.sample(smp, in.uv).xyz * 2.0 - 1.0;
            n.y = -n.y;                                   // green up in the image -> screen Y down
            float2 ax = normalize(in.axes.xy), ay = normalize(in.axes.zw);
            n = normalize(float3(ax * n.x + ay * n.y, n.z));   // the normal rotates with the sprite
            int count = int(amb.w);
            for (int i = 0; i < count; i++) {
                float4 p = ld[i * 3], col = ld[i * 3 + 1], sp = ld[i * 3 + 2];
                float3 d = float3(p.xy - in.wpos, p.w);
                float dist = length(d.xy);
                if (dist >= p.z) continue;
                if (col.w > 0.5 && blocked(in.wpos, p.xy, seg)) continue;
                float f = 1.0 - dist / p.z;
                f *= f;
                float3 l = normalize(d);
                light += col.rgb * f * max(dot(n, l), 0.0);
                if (in.shin > 0.0 && sp.x > 0.0) {   // Blinn-Phong, viewing the screen head-on
                    float3 h = normalize(l + float3(0.0, 0.0, 1.0));
                    spec += col.rgb * sp.x * f * pow(max(dot(n, h), 0.0), in.shin);
                }
            }
        }
        return float4(c.rgb * light + spec * c.a, c.a);
    }
    // 4 vertices + indices (0,1,2, 0,2,3), as Godot does (quad_index_buffer).
    vertex VOut sprite_vs(uint vid [[vertex_id]], uint iid [[instance_id]],
                          constant Instance *instances [[buffer(0)]], constant Frame &frame [[buffer(1)]]) {
        return sprite_vertex(vid, instances[iid], frame);
    }
    fragment float4 sprite_fs(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], texture2d<float> ntex [[texture(1)]], sampler smp [[sampler(0)]],
                              constant float4 *ld [[buffer(2)]], constant float4 &amb [[buffer(3)]], constant float4 *seg [[buffer(4)]]) {
        if ((in.flags & FLAG_TRIANGLE) != 0 && in.local.x + in.local.y > 1.0) discard_fragment();
        float2 uv = pick_uv(in);
        return apply_lighting(tex.sample(smp, uv) * in.color, in, ntex, smp, ld, amb, seg);
    }
    """

    /// User hooks: `float2 forge_vertex(float2 position, float2 uv, float time)` moves each corner (item local space, px);
    /// `float4 forge_fragment(float4 color, float2 uv, float2 pixel, float time)` returns the final color;
    /// `color` is already texture * modulation (straight alpha). `VOut` and `Frame` from the prelude are visible.
    private static let userFragment = """
    fragment float4 sprite_fs_user(VOut in [[stage_in]], texture2d<float> tex [[texture(0)]], texture2d<float> ntex [[texture(1)]], sampler smp [[sampler(0)]],
                                   constant Frame &frame [[buffer(1)]], constant float4 *ld [[buffer(2)]], constant float4 &amb [[buffer(3)]], constant float4 *seg [[buffer(4)]]) {
        if ((in.flags & FLAG_TRIANGLE) != 0 && in.local.x + in.local.y > 1.0) discard_fragment();
        float2 uv = pick_uv(in);
        float4 c = tex.sample(smp, uv) * in.color;
        #ifdef FORGE_HAS_FRAGMENT
        return apply_lighting(forge_fragment(c, in.uv, in.position.xy, frame.time), in, ntex, smp, ld, amb, seg);
        #else
        return apply_lighting(c, in, ntex, smp, ld, amb, seg);
        #endif
    }
    """

    public static let maxShaderSource = 64 * 1024
    public enum MaterialError: Error, CustomStringConvertible {
        case tooLarge(Int), compile(String)
        public var description: String {
            switch self { case .tooLarge(let n): "shader source of \(n) bytes exceeds \(SpriteRenderer.maxShaderSource)"; case .compile(let m): m }
        }
    }

    /// Game time in seconds, visible to the user shader as `time`.
    public var time: Float = 0

    public let device: MTLDevice
    private let indexBuffer: MTLBuffer
    private var pipelines: [Int: [SpriteBlend: MTLRenderPipelineState]] = [:]   // 0 = default; others = user materials
    private var samplers: [SpriteFilter: MTLSamplerState] = [:]
    private var textures: [MTLTexture] = []
    private var instanceBuffer: MTLBuffer?

    public enum RenderError: Error { case shaderFailed(String), noBuffer }

    public init(device: MTLDevice) throws {
        self.device = device
        let indices: [UInt16] = [0, 1, 2, 0, 2, 3]
        indexBuffer = device.makeBuffer(bytes: indices, length: indices.count * 2, options: .storageModeShared)!
        let library: MTLLibrary
        do { library = try device.makeLibrary(source: Self.source, options: nil) } catch {
            throw RenderError.shaderFailed("\(error)")
        }
        pipelines[0] = try Self.makePipelines(device: device, library: library, fragment: "sprite_fs")
        for filter in [SpriteFilter.nearest, .linear] {
            let s = MTLSamplerDescriptor()
            s.minFilter = filter == .nearest ? .nearest : .linear
            s.magFilter = s.minFilter
            s.sAddressMode = .clampToEdge
            s.tAddressMode = .clampToEdge
            samplers[filter] = device.makeSamplerState(descriptor: s)
        }
    }

    private static func makePipelines(device: MTLDevice, library: MTLLibrary, fragment: String) throws -> [SpriteBlend: MTLRenderPipelineState] {
        var result: [SpriteBlend: MTLRenderPipelineState] = [:]
        for blend in SpriteBlend.allCases {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "sprite_vs")
            d.fragmentFunction = library.makeFunction(name: fragment)
            let a = d.colorAttachments[0]!
            a.pixelFormat = .bgra8Unorm
            a.isBlendingEnabled = true
            a.rgbBlendOperation = .add
            a.alphaBlendOperation = .add
            // Godot (material_storage.cpp): MIX = src_alpha; PREMULTIPLIED = one; ADD = src_alpha, one; MUL = dst_color.
            switch blend {
            case .mix, .premultiplied:
                a.sourceRGBBlendFactor = blend == .mix ? .sourceAlpha : .one
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .one
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            case .add:
                a.sourceRGBBlendFactor = .sourceAlpha
                a.destinationRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .sourceAlpha
                a.destinationAlphaBlendFactor = .one
            case .multiply:
                a.sourceRGBBlendFactor = .destinationColor
                a.destinationRGBBlendFactor = .oneMinusSourceAlpha
                a.sourceAlphaBlendFactor = .destinationAlpha
                a.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            do { result[blend] = try device.makeRenderPipelineState(descriptor: d) } catch { throw RenderError.shaderFailed("\(error)") }
        }
        return result
    }

    /// Compiles a user shader. On error returns the compiler message and nothing breaks: the caller
    /// falls back to the default shader (material 0) and shows the error.
    public func makeMaterial(source: String) -> Result<Int, MaterialError> {
        guard source.utf8.count <= Self.maxShaderSource else { return .failure(.tooLarge(source.utf8.count)) }
        let full = Self.source + "\n" + source + "\n" + Self.userFragment
        // optional hooks, detected from what the snippet defines
        let hasVertex = source.contains("forge_vertex("), hasFragment = source.contains("forge_fragment(")
        guard hasVertex || hasFragment else { return .failure(.compile("the shader must define forge_fragment(...) and/or forge_vertex(...)")) }
        let options = MTLCompileOptions()
        var macros: [String: NSObject] = [:]
        if hasVertex { macros["FORGE_HAS_VERTEX"] = 1 as NSNumber }
        if hasFragment { macros["FORGE_HAS_FRAGMENT"] = 1 as NSNumber }
        options.preprocessorMacros = macros
        do {
            let library = try device.makeLibrary(source: full, options: options)
            let id = pipelines.keys.max()! + 1
            pipelines[id] = try Self.makePipelines(device: device, library: library, fragment: "sprite_fs_user")
            return .success(id)
        } catch {
            return .failure(.compile("\(error)"))
        }
    }

    /// Uploads straight-alpha sRGB RGBA pixels to the GPU (`rgba8Unorm`, no gamma conversion). Returns the texture id.
    public func makeTexture(width: Int, height: Int, rgba: [UInt8]) -> Int {
        precondition(rgba.count == width * height * 4, "expected RGBA8 pixels")
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false)
        d.usage = .shaderRead
        #if os(macOS)
        d.storageMode = .managed
        #else
        d.storageMode = .shared
        #endif
        let texture = device.makeTexture(descriptor: d)!
        rgba.withUnsafeBytes {
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: width * 4)
        }
        textures.append(texture)
        return textures.count - 1
    }

    /// Registers an already created texture (glyph atlas pages, render targets...). The caller keeps it up to date.
    public func addTexture(_ texture: MTLTexture) -> Int { textures.append(texture); return textures.count - 1 }
    public func replaceTexture(_ id: Int, with texture: MTLTexture) { textures[id] = texture }
    func texture(_ id: Int) -> MTLTexture { textures[id] }

    public func textureSize(_ id: Int) -> SIMD2<Float> { SIMD2(Float(textures[id].width), Float(textures[id].height)) }

    /// Writes the instances in draw order and emits one draw per batch.
    @discardableResult
    public func encode(
        instances: [SpriteInstance], states: [SpriteState], order: [Int32], viewport: (width: Int, height: Int),
        canvas: CanvasTransform = CanvasTransform(), pixelSnap: Bool = false, into encoder: MTLRenderCommandEncoder
    ) -> SpriteFrameStats {
        var stats = SpriteFrameStats()
        guard !order.isEmpty else { return stats }
        let needed = order.count * SpriteInstance.stride
        if instanceBuffer == nil || instanceBuffer!.length < needed {
            instanceBuffer = device.makeBuffer(length: needed, options: .storageModeShared)
        }
        let buffer = instanceBuffer!
        let base = buffer.contents().bindMemory(to: SpriteInstance.self, capacity: order.count)
        instances.withUnsafeBufferPointer { source in
            for (i, original) in order.enumerated() {
                base[i] = source[Int(original)]
            }
        }
        var frame = Frame(
            viewport: SIMD2(Float(viewport.width), Float(viewport.height)), pixelSnap: pixelSnap ? 1 : 0,
            canvasX: canvas.x, canvasY: canvas.y, canvasOrigin: canvas.origin, time: time)
        encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 1)
        var lights = Array(lightData.prefix(Self.maxLights * 3))
        let lightCount = lights.count / 3
        lights += [SIMD4<Float>](repeating: .zero, count: Self.maxLights * 3 - lights.count)
        var segments = [SIMD4<Float>(Float(min(occluderSegments.count, Self.maxSegments)), 0, 0, 0)] + occluderSegments.prefix(Self.maxSegments)
        encoder.setFragmentBytes(&segments, length: segments.count * MemoryLayout<SIMD4<Float>>.stride, index: 4)
        encoder.setFragmentBytes(&lights, length: lights.count * MemoryLayout<SIMD4<Float>>.stride, index: 2)
        var amb = SIMD4<Float>(ambient.x, ambient.y, ambient.z, Float(lightCount))
        encoder.setFragmentBytes(&amb, length: MemoryLayout<SIMD4<Float>>.stride, index: 3)

        for batch in SpriteBatcher.batches(order: order, states: states) {
            encoder.setRenderPipelineState((pipelines[batch.state.material] ?? pipelines[0]!)[batch.state.blend]!)
            encoder.setFragmentTexture(textures[batch.state.texture], index: 0)
            encoder.setFragmentTexture(textures[batch.state.normal ?? flatNormal], index: 1)
            encoder.setFragmentSamplerState(samplers[batch.state.filter], index: 0)
            let c = batch.state.clip ?? SIMD4(0, 0, Int32(viewport.width), Int32(viewport.height))
            let x = max(0, min(Int(c.x), viewport.width)), y = max(0, min(Int(c.y), viewport.height))
            encoder.setScissorRect(MTLScissorRect(x: x, y: y, width: max(0, min(Int(c.z), viewport.width - x)), height: max(0, min(Int(c.w), viewport.height - y))))
            // Each batch reads instances from its own offset; `instance_id` restarts at 0.
            encoder.setVertexBuffer(buffer, offset: batch.range.lowerBound * SpriteInstance.stride, index: 0)
            encoder.drawIndexedPrimitives(
                type: .triangle, indexCount: 6, indexType: .uint16, indexBuffer: indexBuffer,
                indexBufferOffset: 0, instanceCount: batch.range.count)
            stats.drawCalls += 1
        }
        stats.instances = order.count
        return stats
    }
}
