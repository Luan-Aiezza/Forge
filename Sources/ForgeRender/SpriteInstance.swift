// Copyright © 2026 Luan Aiezza.

import Foundation

/// 128-byte sprite instance, same layout as Godot's canvas `InstanceData`
/// (`servers/rendering/renderer_rd/renderer_canvas_render_rd.h`, with `static_assert == 128`).
///
/// A sprite is one instance: the vertex shader rebuilds the 4 corners from `dstRect` and
/// `srcRect` without a vertex buffer, and the transform comes from `world` (2x3 matrix).
public struct SpriteInstance: Sendable {
    /// 2x3 item matrix: X and Y axes and origin (columns, like `model_matrix` in Godot).
    public var worldX = SIMD2<Float>(1, 0)
    public var worldY = SIMD2<Float>(0, 1)
    public var worldOrigin = SIMD2<Float>(0, 0)
    /// Reserved for 9-slice.
    public var ninepatchPixelSize = SIMD2<Float>(0, 0)
    /// Modulation color: sRGB, straight alpha.
    public var modulation = SIMD4<Float>(1, 1, 1, 1)
    /// Reserved for 9-slice.
    public var ninepatchMargins = SIMD4<Float>(0, 0, 0, 0)
    /// Destination rect in item-local coordinates: x, y, width, height.
    public var dstRect = SIMD4<Float>(0, 0, 0, 0)
    /// Source rect in the texture in UV (0...1): u, v, width, height. Negative width or
    /// height mirrors the sprite (the geometry is flipped; the UV uses the absolute value), as in Godot.
    public var srcRect = SIMD4<Float>(0, 0, 1, 1)
    public var padding = SIMD2<Float>(0, 0)
    public var flags: UInt32 = 0
    /// Per-instance uniform offset; 0 = none.
    public var instanceUniformsOffset: UInt32 = 0
    /// Packed light indices (16 8-bit lights, as in Godot); 0 = no light.
    public var lights = SIMD4<UInt32>(0, 0, 0, 0)

    public init() {}

    public struct Flags {
    /// Swaps the UV axes (equivalent to `INSTANCE_FLAGS_TRANSPOSE_RECT`).
        public static let transposeRect: UInt32 = 1 << 5
    /// Only the `x + y <= 1` triangle of the unit quad (the item axes are two sides of the triangle).
        public static let triangle: UInt32 = 1 << 6
    /// Texture sampled by world position: `uv = (world - ninepatchPixelSize) / (2 * padding.x) + 0.5` (shadowed lights).
        public static let worldUV: UInt32 = 1 << 7
    /// Lit by `Light2D` using the state's normal map (`SpriteState.normal`).
        public static let lit: UInt32 = 1 << 8
    /// Ignores ambient light (the lights themselves and debug).
        public static let noAmbient: UInt32 = 1 << 9
        /// Triangle with its own texture coordinates (`MeshInstance2D`): see `FLAG_MESHUV` in the shader.
        public static let meshUV: UInt32 = 1 << 10
    }

    /// Plain sprite: `size` rect with its top-left corner at `position`.
    public init(position: SIMD2<Float>, size: SIMD2<Float>, src: SIMD4<Float> = SIMD4(0, 0, 1, 1),
                modulation: SIMD4<Float> = SIMD4(1, 1, 1, 1)) {
        worldOrigin = position
        dstRect = SIMD4(0, 0, size.x, size.y)
        srcRect = src
        self.modulation = modulation
    }

    /// Sets the transform from scale and rotation (radians, positive from +X to +Y).
    public mutating func setTransform(position: SIMD2<Float>, rotation: Float, scale: SIMD2<Float> = SIMD2(1, 1)) {
        let c = cos(rotation), s = sin(rotation)
        worldX = SIMD2(c * scale.x, s * scale.x)
        worldY = SIMD2(-s * scale.y, c * scale.y)
        worldOrigin = position
    }

    public static var stride: Int { MemoryLayout<SpriteInstance>.stride }
}
