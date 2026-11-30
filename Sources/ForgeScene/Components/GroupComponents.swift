// Copyright © 2026 Luan Aiezza.

import ForgeCore

/// A sub-scene drawn on its own (`SubViewport` + `SubViewportContainer`): the entity's descendants are rendered into an offscreen texture of
/// `size` pixels and that texture is drawn as a quad centered on the entity. Descendant coordinates are relative to the entity (0, 0 is the
/// center of the texture). A descendant `camera` (current) moves and zooms the view inside the texture. Descendants are not drawn in the main
/// scene.
@Component("subViewport")
public struct SubViewport: Equatable {
    @Prop(min: 1, max: 4096) public var size: SIMD2<Float> = SIMD2(256, 256)
    public var clearColor: SIMD4<Float> = SIMD4(0, 0, 0, 0)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Draws the descendants together and composites the result with `opacity` (`CanvasGroup`): overlapping children fade as one image instead
/// of showing through each other. Same offscreen mechanism and coordinates as `subViewport`, with a transparent background.
@Component("canvasGroup")
public struct CanvasGroup: Equatable {
    @Prop(min: 1, max: 4096) public var size: SIMD2<Float> = SIMD2(256, 256)
    @Prop(min: 0, max: 1, step: 0.01, animatable: true) public var opacity: Float = 1
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Shows the **previous frame** of the screen region behind it (`BackBufferCopy`) in a texture other entities can use as `builtin:backbuffer`:
/// `sprite.texture` set to that path draws the copy (for example a heat-haze or blur layer on top of the scene).
@Component("backBufferCopy")
public struct BackBufferCopy: Equatable {
    public var enabled = true
    public init() {}
}
