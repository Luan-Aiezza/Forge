// Copyright © 2026 Luan Aiezza.
// swiftlint:disable file_length

import Foundation
import ForgeCore
import ForgeMath
import ForgeScene
import Metal

/// RGBA8 pixels with straight alpha.
public struct TextureData: Sendable {
    public var width: Int, height: Int, rgba: [UInt8]
    public init(width: Int, height: Int, rgba: [UInt8]) { self.width = width; self.height = height; self.rgba = rgba }
    /// Solid color (useful in tests and as a fallback texture).
    public static func solid(_ c: SIMD4<UInt8>, width: Int = 1, height: Int = 1) -> TextureData {
        TextureData(width: width, height: height, rgba: (0..<width * height).flatMap { _ in [c.x, c.y, c.z, c.w] })
    }
}

/// Renders a `World`: `Sprite` + `GlobalTransform` to 128-byte instances sorted by
/// (layer, z, tree order), then batches, then Metal. The camera comes from the `Camera` component marked `current`.
public final class SceneRenderer { // swiftlint:disable:this type_body_length
    public struct Stats: Sendable, Equatable {
        public var sprites = 0, drawCalls = 0, culled = 0, missingTextures = 0
    }

    public let sprites: SpriteRenderer
    /// Loads the asset when it has not been registered yet (file, catalog...). `nil` = missing.
    public var loader: ((AssetRef) -> TextureData?)?
    /// MSL text of a shader asset; `nil` = missing.
    public var shaderLoader: ((AssetRef) -> String?)?
    /// Compile/load errors per shader path (the sprite uses the default shader meanwhile).
    public private(set) var shaderErrors: [String: String] = [:]
    private var materialIDs: [String: Int] = [:]
    private var textureIDs: [String: Int] = [:]
    private var fallback: Int?
    private var sorter = SpriteSorter()
    lazy var text = TextPainter(device: sprites.device)
    public let particles = ParticleSystem()
    /// Per-frame debug drawing (clear it with `debug.clear()` when you want; drawn on top of everything).
    public let debug = DebugDraw()
    let shapeBuilder = ShapeBuilder()
    var white: Int?
    private var grids: [Entity: (data: String, grid: TilemapGrid?)] = [:]
    var groupTextures: [Entity: MTLTexture] = [:]
    var groupTextureIDs: [Entity: Int] = [:]
    var groupCommandQueue: MTLCommandQueue?
    var meshCache: [String: [[MeshData.Vertex]]?] = [:]
    /// Plays `videoPlayer` entities; set `video.resolver` to point at the folder that holds the video files.
    public lazy var video = VideoSystem(sprites: sprites)
    private var backBuffer: MTLTexture?
    private var backBufferID: Int?
    /// True while an enabled `backBufferCopy` exists: the host should call `captureBackBuffer` after each frame.
    public private(set) var wantsBackBuffer = false

    public init(device: MTLDevice) throws { sprites = try SpriteRenderer(device: device) }

    /// Registers the texture for an asset path (overrides loading through `loader`).
    @discardableResult
    public func register(_ path: String, _ data: TextureData) -> Int {
        let id = sprites.makeTexture(width: data.width, height: data.height, rgba: data.rgba)
        textureIDs[path] = id
        return id
    }

    /// 2x2 magenta for a missing asset (like the missing-texture checker in engines).
    private func missingTexture() -> Int {
        if let f = fallback { return f }
        let m = TextureData(width: 1, height: 1, rgba: [255, 0, 255, 255])
        fallback = sprites.makeTexture(width: m.width, height: m.height, rgba: m.rgba)
        return fallback!
    }

    /// Draw layer of the lights (above the whole scene, below debug drawing).
    static let lightLayer = Int32(900_000)
    private var glow: Int?
    /// From the last frame: window (pixels) to logical canvas, and canvas to world (for the UI pointer).
    public private(set) var pointerMapping: (windowToCanvas: Transform2D, canvasToWorld: Transform2D) = (.identity, .identity)

    func textureID(_ ref: AssetRef, _ stats: inout Stats) -> Int {
        if ref.path == "builtin:backbuffer" {   // previous frame (a plain white 1x1 until the first capture)
            if let id = backBufferID { return id }
            if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
            return white!
        }
        if ref.path == "builtin:white" {   // built-in texture: 1x1 white, for color rectangles
            if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
            return white!
        }
        if let id = textureIDs[ref.path] { return id }
        if let data = loader?(ref) { return register(ref.path, data) }
        stats.missingTextures += 1
        return missingTexture()
    }

    /// User material for the path; 0 (default) if empty, missing or failed (recorded in `shaderErrors`).
    private func materialID(_ ref: AssetRef) -> Int {
        guard !ref.isNone else { return 0 }
        if let id = materialIDs[ref.path] { return id }
        guard shaderErrors[ref.path] == nil else { return 0 }
        guard let source = shaderLoader?(ref) else { shaderErrors[ref.path] = "shader not found"; return 0 }
        switch sprites.makeMaterial(source: source) {
        case .success(let id): materialIDs[ref.path] = id; return id
        case .failure(let e): shaderErrors[ref.path] = e.description; return 0
        }
    }

    /// Current camera of the world (or `nil`): center, zoom and rotation.
    public static func currentCamera(in world: World, viewport: SIMD2<Float>, allowed: Set<Entity>? = nil) -> Camera2DView? {
        var found: Camera2DView?
        // a camera without `Transform` sits at the world origin
        world.forEach(Camera.self) { e, cam in
            guard found == nil, cam.current, allowed?.contains(e) ?? true else { return }
            let m = world.get(GlobalTransform.self, for: e)?.matrix ?? .identity
            found = Camera2DView(center: CameraSystem.center(of: cam, position: m.origin, viewport: viewport), zoom: SIMD2(cam.zoom, cam.zoom), rotation: m.rotation, viewportSize: viewport)
        }
        return found
    }

    /// Encodes the frame. Without a `current` camera, the world appears with its origin at the top-left corner.
    @discardableResult
    public func encode(
        world: inout World, viewport: (width: Int, height: Int), stretch: StretchPolicy? = nil, into encoder: MTLRenderCommandEncoder
    ) -> Stats {
        encode(world: &world, viewport: viewport, stretch: stretch, into: encoder, scope: nil, scopeRoot: nil)
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length function_parameter_count
    func encode(
        world: inout World, viewport: (width: Int, height: Int), stretch: StretchPolicy?, into encoder: MTLRenderCommandEncoder,
        scope: Set<Entity>?, scopeRoot: Entity?
    ) -> Stats {
        var stats = Stats()
        if scopeRoot == nil { TransformSystem.propagate(&world); video.update(&world) }   // offscreen passes get already-relative transforms
        // insertion order = tree pre-order, then loose entities
        var entities = world.treeOrder()
        let listed = Set(entities)
        world.forEachEntity { if !listed.contains($0) { entities.append($0) } }
        if let scope { entities = entities.filter { scope.contains($0) } }
        prepareGroups(&world, entities: &entities, scopeRoot: scopeRoot, stats: &stats)

        var instances: [SpriteInstance] = []
        var states: [SpriteState] = []
        var layers: [Int32] = []
        var zs: [Int16] = []
        let window = SIMD2(Float(viewport.width), Float(viewport.height))
        // stretch policy: the game sees `logical` (e.g. 320x180) and is drawn into the window's `screenRect`
        var fit = Transform2D.identity
        var vp = window
        if let stretch {
            let r = stretch.compute(windowSize: window)
            vp = r.logicalSize
            fit = Transform2D().translated(r.screenRect.position) * Transform2D().scaled(r.screenRect.size / r.logicalSize)
        }
        let visible = Rect2(position: .zero, size: window)   // culling in window pixels (after fitting)
        let camera = Self.currentCamera(in: world, viewport: vp, allowed: Set(entities))   // cameras inside a group only move that group
        let toScreen = fit * (camera?.worldToScreen ?? .identity)
        /// Draw matrix: with `parallax`, the origin follows the camera by `(1 - factor)`.
        func drawMatrix(_ e: Entity, _ g: GlobalTransform) -> Transform2D {
            guard let p = world.get(Parallax.self, for: e), let c = camera else { return g.matrix }
            var m = g.matrix
            m.origin += c.center * (SIMD2<Float>(1, 1) - p.factor)
            return m
        }

        /// `CanvasLayer` of the node itself or an ancestor: the node is placed in screen pixels, without the camera.
        func canvasLayer(of e: Entity) -> Int? {
            var cur: Entity? = e
            var guardCount = 0
            while let c = cur, guardCount < 256 {
                if let l = world.get(CanvasLayer.self, for: c) { return l.layer }
                cur = world.parent(of: c); guardCount += 1
            }
            return nil
        }
        let screenToWorld = camera?.screenToWorld ?? .identity
        if scopeRoot == nil { var any = false; world.forEach(BackBufferCopy.self) { _, b in if b.enabled { any = true } }; wantsBackBuffer = any }
        /// Product of the `canvasItem.modulate` of the entity and its ancestors.
        func modulateOf(_ e: Entity) -> SIMD4<Float> {
            var m = SIMD4<Float>.one
            var cur: Entity? = e, n = 0
            while let c = cur, n < 256 { if let ci = world.get(CanvasItem.self, for: c) { m *= ci.modulate }; cur = world.parent(of: c); n += 1 }
            return m
        }
        /// Intersection (in window pixels) of the boxes of the ancestor `scrollContainer`s of `e`.
        func scrollClip(of e: Entity, cull: Transform2D) -> SIMD4<Int32>? {
            var rect: Rect2?
            var cur = world.parent(of: e), n = 0
            while let c = cur, n < 256 {
                if let s = world.get(ScrollContainer.self, for: c), let g = world.get(GlobalTransform.self, for: c) {
                    let box = (cull * g.matrix).xform(Rect2(position: -s.size / 2, size: s.size))
                    rect = rect.map { $0.intersection(box) } ?? box
                }
                cur = world.parent(of: c); n += 1
            }
            guard let r = rect else { return nil }
            let x0 = Int32(clamping: Int(r.position.x.rounded(.down))), y0 = Int32(clamping: Int(r.position.y.rounded(.down)))
            return SIMD4(x0, y0, Int32(clamping: Int((r.position.x + r.size.x).rounded(.up))) - x0, Int32(clamping: Int((r.position.y + r.size.y).rounded(.up))) - y0)
        }
        pointerMapping = (fit.affineInverse, screenToWorld)
        var notifiers: [(Entity, VisibilityNotifier, Transform2D)] = []
        // ambient light (`canvasModulate`) and point lights that light sprites with `normalMap` (the shader sums them, up to 8)
        sprites.ambient = SIMD3(1, 1, 1)
        sprites.lightData = []
        sprites.occluderSegments = []
        world.forEach(LightOccluder.self) { oe, occ in
            guard let og = world.get(GlobalTransform.self, for: oe), let pts = shapeBuilder.list(occ.points)?.points, pts.count >= 2 else { return }
            for i in 0..<(occ.closed ? pts.count : pts.count - 1) where sprites.occluderSegments.count < SpriteRenderer.maxSegments {
                let a = og.matrix.xform(pts[i]), b = og.matrix.xform(pts[(i + 1) % pts.count])
                sprites.occluderSegments.append(SIMD4(a.x, a.y, b.x, b.y))
            }
        }
        world.forEach(CanvasModulate.self) { _, cm in if cm.enabled { sprites.ambient = SIMD3(cm.color.x, cm.color.y, cm.color.z) } }
        world.forEach(Light2D.self) { le, l in
            guard l.kind == .point, l.enabled, l.radius > 0, l.energy > 0, sprites.lightData.count < SpriteRenderer.maxLights * 3,
                  let g = world.get(GlobalTransform.self, for: le) else { return }
            sprites.lightData.append(SIMD4(g.matrix.origin.x, g.matrix.origin.y, l.radius, l.height))
            sprites.lightData.append(SIMD4(l.color.x * l.energy, l.color.y * l.energy, l.color.z * l.energy, l.shadows ? 1 : 0))
            sprites.lightData.append(SIMD4(l.specular, 0, 0, 0))
        }

        let hidden = UISystem.hiddenSet(world)
        for e in entities {
            if hidden.contains(e) { continue }
            let canvasValue = canvasLayer(of: e)
            let cull = canvasValue != nil ? fit : toScreen
            let start = instances.count
            let modulate = modulateOf(e)
            defer {
                if modulate != .one { for i in start..<instances.count { instances[i].modulation *= modulate } }
                if let clip = scrollClip(of: e, cull: cull) {   // inside a `scrollContainer`: clip to its box
                    for i in start..<instances.count { states[i].clip = clip }
                }
                if let c = canvasValue {
                    // `camera^-1 * M` sends the item through the camera and out at its screen place (`fit * M`); higher layers go on top
                    for i in start..<instances.count {
                        var inst = instances[i]
                        let m = screenToWorld * Transform2D(x: inst.worldX, y: inst.worldY, origin: inst.worldOrigin)
                        inst.worldX = m.x; inst.worldY = m.y; inst.worldOrigin = m.origin
                        instances[i] = inst
                        layers[i] = Int32(clamping: Int(layers[i]) + c * 1000)
                    }
                }
            }
            if let vn = world.get(VisibilityNotifier.self, for: e), let g = world.get(GlobalTransform.self, for: e) { notifiers.append((e, vn, cull * drawMatrix(e, g))) }
            if let l = world.get(Line2D.self, for: e), let g = world.get(GlobalTransform.self, for: e) {
                if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
                for inst in shapeBuilder.line(l, matrix: drawMatrix(e, g)) where l.color.w >= 0.007 {
                    instances.append(inst); states.append(SpriteState(texture: white!)); layers.append(Int32(clamping: l.layer)); zs.append(Int16(clamping: l.z))
                }
                continue
            }
            if let p = world.get(Polygon2D.self, for: e), let g = world.get(GlobalTransform.self, for: e) {
                if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
                for inst in shapeBuilder.polygon(p, matrix: drawMatrix(e, g)) where p.color.w >= 0.007 {
                    instances.append(inst); states.append(SpriteState(texture: white!)); layers.append(Int32(clamping: p.layer)); zs.append(Int16(clamping: p.z))
                }
                continue
            }
            if world.get(CanvasModulate.self, for: e) != nil { continue }   // becomes `sprites.ambient` (the shader multiplies)
            if let l = world.get(Light2D.self, for: e), l.kind == .directional {
                if l.enabled, l.energy > 0 {   // adds the color over the whole screen (like `CanvasModulate`, but additive)
                    if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
                    var inst = SpriteInstance()
                    inst.dstRect = SIMD4(-1e7, -1e7, 2e7, 2e7); inst.srcRect = SIMD4(0, 0, 1, 1)
                    inst.modulation = SIMD4(l.color.x * l.energy, l.color.y * l.energy, l.color.z * l.energy, l.color.w)
                    instances.append(inst); states.append(SpriteState(texture: white!, blend: .add, filter: .nearest))
                    layers.append(Self.lightLayer); zs.append(0)
                }
                continue
            }
            if let l = world.get(Light2D.self, for: e), let g = world.get(GlobalTransform.self, for: e) {
                if l.enabled, l.radius > 0, l.energy > 0 {
                    if glow == nil { glow = sprites.makeTexture(width: LightShape.size, height: LightShape.size, rgba: LightShape.glowPixels()) }
                    let gm = drawMatrix(e, g)
                    if l.shadows, canvasValue == nil {   // with shadows: triangles of the visibility polygon, textured by world position
                        var segments: [LightShadows.Segment] = []
                        world.forEach(LightOccluder.self) { oe, occ in
                            guard let og = world.get(GlobalTransform.self, for: oe), let pts = shapeBuilder.list(occ.points)?.points, pts.count >= 2 else { return }
                            let n = occ.closed ? pts.count : pts.count - 1
                            for i in 0..<n { segments.append(.init(a: og.matrix.xform(pts[i]), b: og.matrix.xform(pts[(i + 1) % pts.count]))) }
                        }
                        let center = gm.origin
                        let ring = LightShadows.visibility(center: center, radius: l.radius, segments: segments)
                        if glow == nil { glow = sprites.makeTexture(width: LightShape.size, height: LightShape.size, rgba: LightShape.glowPixels()) }
                        let tint = SIMD4(l.color.x * l.energy, l.color.y * l.energy, l.color.z * l.energy, l.color.w)
                        for i in 0..<ring.count {
                            var inst = SpriteInstance()
                            inst.worldX = ring[i] - center; inst.worldY = ring[(i + 1) % ring.count] - center; inst.worldOrigin = center
                            inst.dstRect = SIMD4(0, 0, 1, 1); inst.srcRect = SIMD4(0, 0, 1, 1); inst.modulation = tint
                            inst.ninepatchPixelSize = center; inst.padding = SIMD2(l.radius, 0)
                            inst.flags |= SpriteInstance.Flags.triangle | SpriteInstance.Flags.worldUV
                            instances.append(inst); states.append(SpriteState(texture: glow!, blend: .add, filter: .linear))
                            layers.append(Self.lightLayer); zs.append(0)
                        }
                        continue
                    }
                    var inst = SpriteInstance()
                    inst.worldX = gm.x; inst.worldY = gm.y; inst.worldOrigin = gm.origin
                    inst.dstRect = SIMD4(-l.radius, -l.radius, l.radius * 2, l.radius * 2); inst.srcRect = SIMD4(0, 0, 1, 1)
                    inst.modulation = SIMD4(l.color.x * l.energy, l.color.y * l.energy, l.color.z * l.energy, l.color.w)
                    if (cull * gm).xform(Rect2(position: SIMD2(-l.radius, -l.radius), size: SIMD2(l.radius * 2, l.radius * 2))).intersects(visible, includeBorders: true) {
                        instances.append(inst); states.append(SpriteState(texture: glow!, blend: .add, filter: .linear))
                        layers.append(Self.lightLayer); zs.append(0)
                    } else { stats.culled += 1 }
                }
                continue
            }
            if let v = world.get(VideoPlayer.self, for: e), let g = world.get(GlobalTransform.self, for: e) {
                if let frame = video.frame(of: e) {
                    let gm = drawMatrix(e, g), size = v.size == .zero ? frame.size : v.size
                    var inst = SpriteInstance()
                    inst.worldX = gm.x; inst.worldY = gm.y; inst.worldOrigin = gm.origin
                    inst.dstRect = SIMD4(-size.x / 2, -size.y / 2, size.x, size.y); inst.srcRect = SIMD4(0, 0, 1, 1)
                    instances.append(inst); states.append(SpriteState(texture: frame.id, blend: .mix, filter: .linear))
                    layers.append(Int32(clamping: v.layer)); zs.append(Int16(clamping: v.z))
                }
                continue
            }
            if let g = world.get(GlobalTransform.self, for: e), let items = emitMesh(world, e, drawMatrix(e, g), stats: &stats) {
                for item in items { instances.append(item.0); states.append(item.1); layers.append(item.2); zs.append(item.3) }
                continue
            }
            if let g = world.get(GlobalTransform.self, for: e), let items = emitGroup(world, e, drawMatrix(e, g)) {
                for item in items { instances.append(item.0); states.append(item.1); layers.append(item.2); zs.append(item.3) }
                continue
            }
            if let g = world.get(GlobalTransform.self, for: e), let items = emitUI(world, e, drawMatrix(e, g), white: &white, stats: &stats) {
                for item in items { instances.append(item.0); states.append(item.1); layers.append(item.2); zs.append(item.3) }
                continue
            }
            if let map = world.get(Tilemap.self, for: e), let g = world.get(GlobalTransform.self, for: e) {
                emitTilemap(map, drawMatrix(e, g), entity: e, toScreen: cull, visible: visible, stats: &stats,
                            instances: &instances, states: &states, layers: &layers, zs: &zs)
                continue
            }
            if let em = world.get(ParticleEmitter.self, for: e) {
                let tex = em.texture.isNone ? nil : textureID(em.texture, &stats)
                if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
                let id = tex ?? white!
                let blend: SpriteBlend = switch em.blend { case .alpha: .mix; case .premultiplied: .premultiplied; case .add: .add; case .multiply: .multiply }
                for inst in particles.instances(for: e, emitter: em, textureSize: tex.map { sprites.textureSize($0) }) {
                    instances.append(inst); states.append(SpriteState(texture: id, blend: blend, filter: .nearest))
                    layers.append(Int32(clamping: em.layer)); zs.append(Int16(clamping: em.z))
                }
                continue
            }
            if let t = world.get(Text.self, for: e), let g = world.get(GlobalTransform.self, for: e) {
                text.emit(t, drawMatrix(e, g), sprites: sprites) { inst, state in
                    instances.append(inst); states.append(state)
                    layers.append(Int32(clamping: t.layer)); zs.append(Int16(clamping: t.z))
                }
                continue
            }
            guard let sprite = world.get(Sprite.self, for: e), let g = world.get(GlobalTransform.self, for: e) else { continue }
            let tex = sprite.texture.isNone ? missingTexture() : textureID(sprite.texture, &stats)
            let texSize = sprites.textureSize(tex)
            let hasRegion = sprite.region.z > 0 && sprite.region.w > 0
            let size = sprite.size != .zero ? sprite.size : (hasRegion ? SIMD2(sprite.region.z, sprite.region.w) : texSize)
            let gm = drawMatrix(e, g)
            var inst = SpriteInstance()
            inst.worldX = gm.x; inst.worldY = gm.y; inst.worldOrigin = gm.origin
            inst.dstRect = SIMD4(-size.x / 2 + sprite.offset.x, -size.y / 2 + sprite.offset.y, size.x, size.y)
            if hasRegion {
                let r = sprite.region
                inst.srcRect = SIMD4(r.x / texSize.x, r.y / texSize.y, (r.z / texSize.x) * (sprite.flipX ? -1 : 1), (r.w / texSize.y) * (sprite.flipY ? -1 : 1))
            } else {
                inst.srcRect = SIMD4(0, 0, sprite.flipX ? -1 : 1, sprite.flipY ? -1 : 1)
            }
            // straight alpha and sRGB; the blend's "premultiplied" applies to the image, not to the tint
            inst.modulation = sprite.tint
            // culling by bounding rect (screen space)
            let local = Rect2(position: SIMD2(inst.dstRect.x, inst.dstRect.y), size: size)
            let bounds = (cull * gm).xform(local)
            if !bounds.intersects(visible, includeBorders: true) { stats.culled += 1; continue }
            if sprite.tint.w < 0.007 { stats.culled += 1; continue }   // alpha cutoff as in Godot
            let blend: SpriteBlend = switch sprite.blend {
            case .alpha: .mix
            case .premultiplied: .premultiplied
            case .add: .add
            case .multiply: .multiply
            }
            var normal: Int?
            if !sprite.normalMap.isNone, !sprites.lightData.isEmpty {
                normal = textureID(sprite.normalMap, &stats)
                inst.flags |= SpriteInstance.Flags.lit
                inst.padding.y = sprite.shininess
            }
            instances.append(inst)
            states.append(SpriteState(texture: tex, blend: blend, filter: .nearest, material: materialID(sprite.shader), normal: normal))
            layers.append(Int32(clamping: sprite.layer))
            zs.append(Int16(clamping: sprite.z))
        }
        // `visibilityNotifier`: on screen if the box (in window pixels) touches the window
        for (e, vn, m) in notifiers {
            let box = m.xform(Rect2(position: -vn.rect / 2, size: vn.rect))
            let on = box.intersects(visible, includeBorders: true)
            if on != vn.onScreen { var updated = vn; updated.onScreen = on; world.insert(updated, to: e) }
            if let target = vn.enableTarget, world.isAlive(target) {   // `VisibleOnScreenEnabler2D`: the target is shown only while this box is on screen
                var item = world.get(CanvasItem.self, for: target) ?? CanvasItem()
                if item.visible != on { item.visible = on; world.insert(item, to: target) }
            }
        }
        // debug: on top of everything (max layer and z); in screen space it ignores the camera
        if !debug.items.isEmpty, white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
        for item in debug.items where !item.screenSpace {
            instances.append(item.instance); states.append(SpriteState(texture: white!, blend: .mix, filter: .nearest))
            layers.append(Int32.max); zs.append(Int16.max)
        }
        for i in instances.indices where layers[i] == Self.lightLayer || layers[i] == Int32.max {
            instances[i].flags |= SpriteInstance.Flags.noAmbient
        }
        let order = sorter.sortedOrder(layers: layers, z: zs)
        var canvas = CanvasTransform()
        canvas.x = toScreen.x; canvas.y = toScreen.y; canvas.origin = toScreen.origin
        let frame = sprites.encode(instances: instances, states: states, order: order, viewport: viewport, canvas: canvas, into: encoder)
        stats.sprites = frame.instances
        stats.drawCalls = frame.drawCalls
        // screen-space lines: a second pass with an identity camera
        let screenItems = debug.items.filter(\.screenSpace)
        if !screenItems.isEmpty {
            let n = screenItems.count
            let screenInstances = screenItems.map { item -> SpriteInstance in
                var i = item.instance
                i.flags |= SpriteInstance.Flags.noAmbient
                return i
            }
            let extra = sprites.encode(instances: screenInstances, states: Array(repeating: SpriteState(texture: white!, blend: .mix, filter: .nearest), count: n),
                                       order: (0..<Int32(n)).map { $0 }, viewport: viewport, canvas: CanvasTransform(), into: encoder)
            stats.sprites += extra.instances; stats.drawCalls += extra.drawCalls
        }
        return stats
    }

    /// One instance per visible cell (the cell range comes from the screen rect in map space).
    private func emitTilemap(_ map: Tilemap, _ m: Transform2D, entity: Entity, toScreen: Transform2D, visible: Rect2, stats: inout Stats, // swiftlint:disable:this function_parameter_count
                             instances: inout [SpriteInstance], states: inout [SpriteState], layers: inout [Int32], zs: inout [Int16]) {
        if grids[entity]?.data != map.data { grids[entity] = (map.data, TilemapGrid(csv: map.data)) }
        guard let grid = grids[entity]?.grid, grid.width > 0, grid.height > 0, map.tileSize.x > 0, map.tileSize.y > 0 else { return }
        let tex = map.tileset.isNone ? missingTexture() : textureID(map.tileset, &stats)
        let atlas = sprites.textureSize(tex)
        let columns = max(1, map.columns)
        let ts = map.tileSize
        let inv = (toScreen * m).affineInverse
        let local = inv.xform(visible)
        // visible range depending on the tile shape (the function already widens the range for non-square shapes)
        guard let range = TilemapGeometry.visibleRange(in: local,
                                                       columns: grid.width, rows: grid.height, shape: map.shape, tileSize: ts) else { stats.culled += 1; return }
        let (x0, x1, y0, y1) = (range.x0, range.x1, range.y0, range.y1)
        for y in y0...y1 {
            for x in x0...x1 {
                let cell = grid[x, y]
                guard !cell.isEmpty else { continue }
                let col = cell.tile % columns, row = cell.tile / columns
                let px = Float(map.margin + col * (Int(ts.x) + map.spacing)), py = Float(map.margin + row * (Int(ts.y) + map.spacing))
                var inst = SpriteInstance()
                inst.worldX = m.x; inst.worldY = m.y; inst.worldOrigin = m.origin
                let o = TilemapGeometry.origin(x: x, y: y, shape: map.shape, tileSize: ts)
                inst.dstRect = SIMD4(o.x, o.y, ts.x, ts.y)
                let sw = ts.x / atlas.x, sh = ts.y / atlas.y
                inst.srcRect = SIMD4(px / atlas.x, py / atlas.y, cell.flipH ? -sw : sw, cell.flipV ? -sh : sh)
                if cell.transpose { inst.flags |= SpriteInstance.Flags.transposeRect }
                instances.append(inst)
                states.append(SpriteState(texture: tex, blend: .mix, filter: .nearest))
                layers.append(Int32(clamping: map.layer))
                zs.append(Int16(clamping: map.z))
            }
        }
    }
}

extension SceneRenderer {
    /// Copies the finished frame into the texture behind `builtin:backbuffer` (what `backBufferCopy` exposes next frame). `source` must not
    /// be framebuffer-only. Encodes a blit on `commandBuffer` after the render pass.
    public func captureBackBuffer(from source: MTLTexture, commandBuffer: MTLCommandBuffer) {
        guard wantsBackBuffer, !source.isFramebufferOnly, source.pixelFormat == .bgra8Unorm else { return }
        func current() -> MTLTexture? { backBuffer.flatMap { $0.width == source.width && $0.height == source.height ? $0 : nil } }
        let target: MTLTexture
        if let t = current() { target = t } else {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: source.width, height: source.height, mipmapped: false)
            d.usage = .shaderRead
            d.storageMode = .private
            guard let t = sprites.device.makeTexture(descriptor: d) else { return }
            backBuffer = t
            if let id = backBufferID { sprites.replaceTexture(id, with: t) } else { backBufferID = sprites.addTexture(t) }
            target = t
        }
        guard let blit = commandBuffer.makeBlitCommandEncoder() else { return }
        blit.copy(from: source, to: target)
        blit.endEncoding()
    }
}
