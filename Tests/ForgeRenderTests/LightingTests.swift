// Copyright © 2026 Luan Aiezza.
// swiftlint:disable file_length

import Foundation
import Metal
import Testing
import ForgeCore
import ForgeMath
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct LightingTests {
    private func render(_ w: inout World, size: Int = 64) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: size, height: size) { _ = r.encode(world: &world, viewport: (size, size), into: $0) }.image!
        w = world
        return img
    }
    private func light(shadows: Bool, at p: SIMD2<Float> = SIMD2(32, 32), radius: Float = 30) -> (Transform, Light2D) {
        var l = Light2D(); l.radius = radius; l.shadows = shadows
        return (Transform(position: p), l)
    }

    @Test func pointLightIsBrightAtCenterAndFadesOut() throws {
        var w = World()
        let (t, l) = light(shadows: false)
        _ = w.spawn(t, l)
        let img = try render(&w)
        #expect(img[32, 32].r > 200 && img[32, 32].r > img[32, 45].r && img[32, 45].r > img[32, 58].r && img[2, 2].r == 0)
    }

    @Test func occluderCastsAShadowOnlyWhenTheLightHasShadows() throws {
        func scene(shadows: Bool) -> World {
            var w = World()
            let (t, l) = light(shadows: shadows)
            _ = w.spawn(t, l)
            var occ = LightOccluder(); occ.points = "40 0\n42 0\n42 64\n40 64"
            _ = w.spawn(Transform(), occ)
            return w
        }
        var open = scene(shadows: false), shadowed = scene(shadows: true)
        let a = try render(&open), b = try render(&shadowed)
        #expect(a[50, 32].r > 30, "without shadows, the light passes through")
        #expect(b[50, 32].r == 0, "behind the wall it is dark")
        #expect(b[36, 32].r > 60 && b[20, 32].r > 60, "before the wall it is still lit")
        #expect(abs(Int(b[36, 32].r) - Int(a[36, 32].r)) < 12, "the lit part equals the unshadowed light (same falloff curve)")
    }

    @Test func shadowsWithoutOccludersLookLikeThePlainLight() throws {
        var plain = World(), shadowed = World()
        let (t, l0) = light(shadows: false), (_, l1) = light(shadows: true)
        _ = plain.spawn(t, l0); _ = shadowed.spawn(t, l1)
        let a = try render(&plain), b = try render(&shadowed)
        for p in [(32, 32), (40, 32), (32, 50), (10, 10), (50, 50)] {
            #expect(abs(Int(a[p.0, p.1].r) - Int(b[p.0, p.1].r)) < 14, "\(p)")
        }
    }

    @Test func canvasModulateDarkensAndDirectionalLightBrightens() throws {
        var w = World()
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(64, 64)
        _ = w.spawn(Transform(position: SIMD2(32, 32)), spr)
        var cm = CanvasModulate(); cm.color = SIMD4(0.5, 0.5, 0.5, 1)
        _ = w.spawn(cm)
        let dark = try render(&w)
        #expect(abs(Int(dark[10, 10].r) - 128) < 4, "0.5 * white ~ 128 (blend in sRGB); got \(dark[10, 10].r)")
        var d = Light2D(); d.kind = .directional; d.color = SIMD4(0.2, 0, 0, 1)
        _ = w.spawn(d)
        let lit = try render(&w)
        #expect(lit[10, 10].r > dark[10, 10].r && lit[10, 10].g == dark[10, 10].g)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct ScrollClipTests {
    @Test func scrollContainerClipsItsContent() throws {
        var w = World()
        let box = w.spawn(Transform(position: SIMD2(32, 32)), { var s = ScrollContainer(); s.size = SIMD2(20, 20); return s }())
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(64, 64)
        let content = w.spawn(Transform(position: SIMD2(0, 0)), spr)
        w.setParent(content, to: box)
        TransformSystem.propagate(&w)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
        #expect(img[32, 32].r == 255 && img[24, 24].r == 255, "inside the 20x20 box")
        #expect(img[10, 10].r == 0 && img[50, 50].r == 0 && img[32, 50].r == 0, "outside the box is clipped")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct NormalMapTests {
    /// A 64x64 sprite with a constant normal map, lit by a light at `lightAt` (height 40, radius 200) over ambient `ambient`.
    private func shade(normal: SIMD4<UInt8>, lightAt: SIMD2<Float>, ambient: Float = 0.1, withNormalMap: Bool = true) throws -> RGBAImage {
        var w = World()
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(64, 64)
        if withNormalMap { spr.normalMap = AssetRef(path: "n.png") }
        _ = w.spawn(Transform(position: SIMD2(32, 32)), spr)
        var cm = CanvasModulate(); cm.color = SIMD4(ambient, ambient, ambient, 1)
        _ = w.spawn(cm)
        var l = Light2D(); l.radius = 200; l.height = 40; l.energy = 0.4; l.color = SIMD4(1, 1, 1, 1)
        // `shadows = false` still draws the additive glow; move the light off-center and look at a sprite corner the glow barely reaches
        _ = w.spawn(Transform(position: lightAt), l)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.loader = { $0.path == "n.png" ? TextureData(width: 1, height: 1, rgba: [normal.x, normal.y, normal.z, 255]) : nil }
        var world = w
        return try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
    }

    @Test func aNormalFacingTheLightIsBrighterThanOneFacingAway() throws {
        // normal pointing right (+x) -> (255, 128, 128); light on the right (x = 120) and on the left (x = -56), both 88 px from the sprite center
        let facing = try shade(normal: SIMD4(255, 128, 128, 255), lightAt: SIMD2(120, 32))
        let away = try shade(normal: SIMD4(255, 128, 128, 255), lightAt: SIMD2(-56, 32))
        #expect(facing[32, 32].r > away[32, 32].r + 15, "facing the light: \(facing[32, 32].r) vs facing away: \(away[32, 32].r)")
    }

    @Test func withoutNormalMapTheSpriteOnlyGetsTheAmbient() throws {
        let plain = try shade(normal: SIMD4(128, 128, 255, 255), lightAt: SIMD2(120, 32), withNormalMap: false)
        let lit = try shade(normal: SIMD4(128, 128, 255, 255), lightAt: SIMD2(120, 32))
        #expect(lit[10, 32].r > plain[10, 32].r, "the sprite with a normal map receives the light; the one without stays at ambient (plus the glow)")
    }

    @Test func aFlatNormalIsBrightestUnderTheLight() throws {
        let img = try shade(normal: SIMD4(128, 128, 255, 255), lightAt: SIMD2(32, 32))
        #expect(img[32, 32].r > img[8, 32].r + 5, "\(img[32, 32].r) vs \(img[8, 32].r)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct NinePatchTests {
    @Test func cornersKeepTheirSizeWhileTheCenterStretches() throws {
        // 6x6 texture: 2 px red border, green core
        var rgba: [UInt8] = []
        for y in 0..<6 { for x in 0..<6 { rgba += (x < 2 || x >= 4 || y < 2 || y >= 4) ? [255, 0, 0, 255] : [0, 255, 0, 255] } }
        var w = World()
        var n = NinePatch(); n.texture = AssetRef(path: "p.png"); n.size = SIMD2(40, 40); n.margins = SIMD4(2, 2, 2, 2)
        _ = w.spawn(Transform(position: SIMD2(32, 32)), n)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.loader = { $0.path == "p.png" ? TextureData(width: 6, height: 6, rgba: rgba) : nil }
        var world = w
        let img = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
        #expect(img[12, 12].r == 255 && img[13, 13].r == 255, "2 px corner, not stretched")
        #expect(img[14, 14].g == 255 && img[32, 32].g == 255 && img[49, 32].g == 255, "the core stretches across the whole inner area")
        #expect(img[51, 32].r == 255 && img[32, 51].r == 255, "the border on the other side is also 2 px")
        #expect(img[10, 10].r == 0 && img[10, 10].g == 0, "outside the panel")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct HiddenRenderTests {
    @Test func invisibleEntitiesAndTheirChildrenAreNotDrawn() throws {
        var w = World()
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(20, 20)
        var hide = CanvasItem(); hide.visible = false
        let parent = w.spawn(Transform(position: SIMD2(16, 16)), hide)
        let child = w.spawn(Transform(), spr)
        w.setParent(child, to: parent)
        _ = w.spawn(Transform(position: SIMD2(48, 48)), spr)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
        #expect(img[16, 16].r == 0 && img[48, 48].r == 255)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct AdvancedLitSpriteTests {
    private func render(_ w: World, normal: SIMD4<UInt8> = SIMD4(128, 128, 255, 255)) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.loader = { $0.path == "n.png" ? TextureData(width: 1, height: 1, rgba: [normal.x, normal.y, normal.z, 255]) : nil }
        var world = w
        return try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
    }
    private func base(shininess: Float = 0, specular: Float = 0, shadows: Bool = false, occluder: Bool = false, canvas: Bool = false, lightX: Float = 32) -> World {
        var w = World()
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(64, 64); spr.normalMap = AssetRef(path: "n.png"); spr.shininess = shininess
        var cm = CanvasModulate(); cm.color = SIMD4(0.1, 0.1, 0.1, 1)
        _ = w.spawn(cm)
        let sprite = w.spawn(Transform(position: SIMD2(32, 32)), spr)
        if canvas {
            let layer = w.spawn(Transform(), CanvasLayer())
            w.setParent(sprite, to: layer)
        }
        var l = Light2D(); l.radius = 120; l.height = 30; l.energy = 0.25; l.specular = specular; l.shadows = shadows
        _ = w.spawn(Transform(position: SIMD2(lightX, 32)), l)
        if occluder {
            var o = LightOccluder(); o.points = "44 0\n46 0\n46 64\n44 64"
            _ = w.spawn(Transform(), o)
        }
        return w
    }

    @Test func specularAddsAHighlightUnderTheLight() throws {
        let matte = try render(base(shininess: 0, specular: 1)), glossy = try render(base(shininess: 16, specular: 1))
        let off = try render(base(shininess: 16, specular: 0))
        #expect(Int(glossy[32, 32].r) > Int(matte[32, 32].r) + 10, "\(glossy[32, 32].r) vs \(matte[32, 32].r)")
        #expect(off[32, 32].r == matte[32, 32].r, "specular 0 = no gloss")
    }

    @Test func occludersShadowLitSprites() throws {
        let open = try render(base()), shadowed = try render(base(shadows: true, occluder: true))
        #expect(Int(open[56, 32].r) > Int(shadowed[56, 32].r) + 10, "behind the wall: \(shadowed[56, 32].r) vs open \(open[56, 32].r)")
        #expect(abs(Int(open[20, 32].r) - Int(shadowed[20, 32].r)) < 6, "nothing changes on the light's side")
    }

    @Test func canvasLayerSpritesAreLitToo() throws {
        let canvas = try render(base(canvas: true))
        #expect(Int(canvas[32, 32].r) > Int(canvas[2, 2].r) + 10, "\(canvas[32, 32].r) vs \(canvas[2, 2].r)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct TextureProgressAndRichTextTests {
    private func render(_ w: World, textures: [String: TextureData] = [:], size: Int = 64) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.loader = { textures[$0.path] }
        var world = w
        return try ctx.render(width: size, height: size) { _ = r.encode(world: &world, viewport: (size, size), into: $0) }.image!
    }

    @Test func textureProgressBarCropsTheProgressTextureByValueAndDirection() throws {
        func scene(_ mode: ProgressFill) -> World {
            var w = World()
            var p = ProgressBar(); p.size = SIMD2(40, 40); p.minValue = 0; p.maxValue = 100; p.value = 25
            p.progress = AssetRef(path: "fill.png"); p.under = AssetRef(path: "under.png"); p.fillMode = mode
            _ = w.spawn(Transform(position: SIMD2(32, 32)), p)
            return w
        }
        let tex = ["fill.png": TextureData.solid(SIMD4(255, 0, 0, 255)), "under.png": TextureData.solid(SIMD4(0, 0, 255, 255))]
        let ltr = try render(scene(.leftToRight), textures: tex)
        #expect(ltr[14, 32].r == 255 && ltr[22, 32].b == 255 && ltr[22, 32].r == 0, "25 % of the width (10 px) is red, the rest is the blue background")
        let btt = try render(scene(.bottomToTop), textures: tex)
        #expect(btt[32, 50].r == 255 && btt[32, 20].b == 255 && btt[32, 20].r == 0, "fills upward from the bottom")
        #expect(ltr[2, 2].r == 0 && ltr[2, 2].b == 0, "outside the bar")
    }

    @Test func richTextDrawsColoredRunsAndUnderlines() throws {
        var w = World()
        var r = RichText(); r.text = "[color=#ff0000][u]HHHH[/u][/color]"; r.size = 24; r.color = SIMD4(0, 1, 0, 1)
        _ = w.spawn(Transform(position: SIMD2(4, 4)), r)
        let img = try render(w)
        var red = 0, green = 0
        for y in 0..<64 { for x in 0..<64 where img[x, y].r > 200 && img[x, y].g < 60 { red += 1 } }
        for y in 0..<64 { for x in 0..<64 where img[x, y].g > 200 && img[x, y].r < 60 { green += 1 } }
        #expect(red > 30 && green == 0, "the colored run overrides the component color (red \(red), green \(green))")
    }

    @Test func linkButtonDrawsUnderlinedTextWithoutABox() throws {
        var w = World()
        var b = UIButton(); b.style = .link; b.text = "Link"; b.size = SIMD2(40, 20); b.fontSize = 16
        _ = w.spawn(Transform(position: SIMD2(32, 32)), b)
        let img = try render(w)
        // no box: the button rect's corner stays empty; the underline (1 px) shows below the text
        #expect(img[13, 23].r == 0 && img[13, 23].g == 0)
        var lit = 0
        for x in 0..<64 where img[x, 41].r > 100 || img[x, 42].r > 100 { lit += 1 }
        #expect(lit > 10, "underline visible (\(lit) px)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct ModulateTests {
    @Test func canvasItemModulateTintsTheSubtreeAndAccumulates() throws {
        var w = World()
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(16, 16)
        var half = CanvasItem(); half.modulate = SIMD4(0.5, 1, 1, 1)
        let parent = w.spawn(Transform(position: SIMD2(16, 16)), half)
        var again = CanvasItem(); again.modulate = SIMD4(0.5, 1, 1, 1)
        let child = w.spawn(Transform(position: SIMD2(32, 0)), spr, again)
        w.setParent(child, to: parent)
        let plain = w.spawn(Transform(position: SIMD2(16, 48)))
        let leaf = w.spawn(Transform(), spr)
        w.setParent(leaf, to: plain)
        _ = w.spawn(Transform(position: SIMD2(48, 48)), spr)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
        #expect(abs(Int(img[48, 16].r) - 64) < 4 && img[48, 16].g == 255, "0.5 * 0.5 = 0.25 of the red")
        #expect(img[16, 48].r == 255 && img[48, 48].r == 255, "what is not under the modulate stays intact")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct RichTextWrapTests {
    private func rows(maxWidth: Float) throws -> Int {
        var w = World()
        var r = RichText(); r.text = "HH HH HH HH HH HH"; r.size = 10; r.color = SIMD4(1, 1, 1, 1); r.maxWidth = maxWidth
        _ = w.spawn(Transform(position: SIMD2(2, 2)), r)
        let ctx = try #require(OffscreenContext())
        let renderer = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: 128, height: 64) { _ = renderer.encode(world: &world, viewport: (128, 64), into: $0) }.image!
        var lit = 0
        for y in 0..<64 where (0..<128).contains(where: { img[$0, y].r > 128 }) { lit += 1 }
        return lit
    }

    @Test func maxWidthBreaksBetweenWordsOntoMoreLines() throws {
        let single = try rows(maxWidth: 0), wrapped = try rows(maxWidth: 40)
        #expect(single > 3 && wrapped > single * 2, "one line takes \(single) pixel rows; with wrapping \(wrapped)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct OffscreenGroupTests {
    private func render(_ w: World, width: Int = 128, height: Int = 64) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        return try ctx.render(width: width, height: height) { _ = r.encode(world: &world, viewport: (width, height), into: $0) }.image!
    }
    private func white(_ size: Float) -> Sprite {
        var s = Sprite(); s.texture = AssetRef(path: "builtin:white"); s.size = SIMD2(size, size)
        return s
    }

    @Test func subViewportClipsItsContentToItsTextureAndMovesWithTheEntity() throws {
        var w = World()
        var v = SubViewport(); v.size = SIMD2(32, 32)
        let view = w.spawn(Transform(position: SIMD2(96, 32)), v)
        let child = w.spawn(Transform(), white(64))   // twice as big as the viewport
        w.setParent(child, to: view)
        let img = try render(w)
        #expect(img[96, 32].r == 255 && img[82, 32].r == 255 && img[110, 32].r == 255, "inside the 32x32 texture")
        #expect(img[78, 32].r == 0 && img[114, 32].r == 0 && img[96, 10].r == 0, "clipped by the texture, not drawn at 64x64")
        #expect(img[30, 32].r == 0, "the content is not drawn in the main scene at the world position either")
    }

    @Test func aCameraInsideTheSubViewportZoomsOnlyThatView() throws {
        var w = World()
        var v = SubViewport(); v.size = SIMD2(64, 64)
        let view = w.spawn(Transform(position: SIMD2(96, 32)), v)
        var cam = Camera(); cam.current = true; cam.zoom = 2
        let camera = w.spawn(Transform(), cam)
        w.setParent(camera, to: view)
        let small = w.spawn(Transform(), white(8)); w.setParent(small, to: view)
        let outside = w.spawn(Transform(position: SIMD2(16, 32)), white(8))   // main scene, no camera: unzoomed
        _ = outside
        let img = try render(w)
        #expect(img[96 + 7, 32].r == 255 && img[96 + 9, 32].r == 0, "8 px zoomed x2 = 16 px wide (+-8)")
        #expect(img[16 + 3, 32].r == 255 && img[16 + 5, 32].r == 0, "the main scene keeps its own scale (8 px)")
    }

    @Test func canvasGroupFadesOverlappingChildrenAsOneImage() throws {
        var w = World()
        var g = CanvasGroup(); g.size = SIMD2(64, 64); g.opacity = 0.5
        let group = w.spawn(Transform(position: SIMD2(32, 32)), g)
        let a = w.spawn(Transform(position: SIMD2(-6, 0)), white(20)), b = w.spawn(Transform(position: SIMD2(6, 0)), white(20))
        w.setParent(a, to: group); w.setParent(b, to: group)
        let img = try render(w)
        let overlap = Int(img[32, 32].r), onlyA = Int(img[24, 32].r)
        #expect(abs(overlap - onlyA) <= 2 && abs(overlap - 128) <= 4, "overlap \(overlap) vs single \(onlyA): both ~128, not 191")
    }

    @Test func nestedGroupsRenderInsideTheirParentGroup() throws {
        var w = World()
        var outerV = SubViewport(); outerV.size = SIMD2(64, 64)
        let outer = w.spawn(Transform(position: SIMD2(96, 32)), outerV)
        var innerV = SubViewport(); innerV.size = SIMD2(16, 16)
        let inner = w.spawn(Transform(position: SIMD2(10, 0)), innerV)
        w.setParent(inner, to: outer)
        let leaf = w.spawn(Transform(), white(40)); w.setParent(leaf, to: inner)
        let img = try render(w)
        #expect(img[106, 32].r == 255 && img[100, 32].r == 255, "inner 16x16 centered at (10, 0) inside the outer view")
        #expect(img[94, 32].r == 0 && img[116, 32].r == 0, "the 40 px leaf is clipped to the inner texture")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct BackBufferTests {
    @Test func theCapturedFrameIsAvailableAsBuiltinBackbuffer() throws {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var w = World()
        _ = w.spawn(BackBufferCopy())
        var sprite = Sprite(); sprite.texture = AssetRef(path: "builtin:backbuffer"); sprite.size = SIMD2(64, 64)
        _ = w.spawn(Transform(position: SIMD2(32, 32)), sprite)
        var first = w
        let before = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &first, viewport: (64, 64), into: $0) }.image!
        #expect(r.wantsBackBuffer && before[32, 32].r == 255 && before[32, 32].g == 255, "before any capture it is plain white")
        // a "finished frame": solid red
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 64, height: 64, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        let frame = try #require(ctx.device.makeTexture(descriptor: d))
        let queue = try #require(ctx.device.makeCommandQueue())
        let cb = try #require(queue.makeCommandBuffer())
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = frame
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store
        try #require(cb.makeRenderCommandEncoder(descriptor: pass)).endEncoding()
        r.captureBackBuffer(from: frame, commandBuffer: cb)
        cb.commit(); cb.waitUntilCompleted()
        var second = w
        let after = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &second, viewport: (64, 64), into: $0) }.image!
        #expect(after[32, 32].r == 255 && after[32, 32].g == 0 && after[32, 32].b == 0, "now it shows the captured frame")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct MeshRenderTests {
    private func render(_ w: World, textures: [String: TextureData] = [:]) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.loader = { textures[$0.path] }
        var world = w
        return try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
    }

    @Test func texturedMeshUsesPerVertexUVs() throws {
        // 2x1 texture: left texel red, right texel blue; the mesh quad maps u over the whole width
        let tex = TextureData(width: 2, height: 1, rgba: [255, 0, 0, 255, 0, 0, 255, 255])
        var w = World()
        var m = Mesh2D(); m.texture = AssetRef(path: "t.png")
        m.vertices = "-20 -20 0 0\n20 -20 1 0\n20 20 1 1\n-20 20 0 1"; m.indices = "0 1 2\n0 2 3"
        _ = w.spawn(Transform(position: SIMD2(32, 32)), m)
        let img = try render(w, textures: ["t.png": tex])
        #expect(img[18, 32].r > 200 && img[18, 32].b < 60, "left side red")
        #expect(img[46, 32].b > 200 && img[46, 32].r < 60, "right side blue")
        #expect(img[10, 32].r == 0 && img[10, 32].b == 0, "outside the quad")
    }

    @Test func meshUVsCanBeMirrored() throws {
        let tex = TextureData(width: 2, height: 1, rgba: [255, 0, 0, 255, 0, 0, 255, 255])
        var w = World()
        var m = Mesh2D(); m.texture = AssetRef(path: "t.png")
        m.vertices = "-20 -20 1 0\n20 -20 0 0\n20 20 0 1\n-20 20 1 1"; m.indices = "0 1 2\n0 2 3"   // u runs from 1 to 0
        _ = w.spawn(Transform(position: SIMD2(32, 32)), m)
        let img = try render(w, textures: ["t.png": tex])
        #expect(img[18, 32].b > 200 && img[46, 32].r > 200)
    }

    @Test func solidMeshAndTriangleOnly() throws {
        var w = World()
        var m = Mesh2D(); m.vertices = "0 0 0 0\n40 0 0 0\n0 40 0 0"; m.indices = ""; m.tint = SIMD4(0, 1, 0, 1)
        _ = w.spawn(Transform(position: SIMD2(10, 10)), m)
        let img = try render(w)
        #expect(img[20, 20].g == 255 && img[45, 45].g == 0 && img[12, 45].g == 255 && img[40, 12].g == 255)
    }

    @Test func multiSpriteDrawsEveryCopyWithItsOwnTransformAndColor() throws {
        var w = World()
        var ms = MultiSprite(); ms.size = SIMD2(8, 8)
        ms.instances = "0 0 0 1 1 1 0 0 1\n20 0 0 1 1 0 1 0 1\n40 0 0 1 1 0 0 1 1"
        _ = w.spawn(Transform(position: SIMD2(8, 32)), ms)
        let img = try render(w)
        #expect(img[8, 32].r == 255 && img[8, 32].g == 0, "first copy red")
        #expect(img[28, 32].g == 255 && img[28, 32].r == 0, "second copy green")
        #expect(img[48, 32].b == 255 && img[18, 32].r == 0, "third copy blue, nothing in between")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct GraphRenderTests {
    @Test func graphDrawsNodesAndWiresBetweenPorts() throws {
        var w = World()
        var g = GraphEdit(); g.size = SIMD2(128, 64); g.connections = "0:0>1:0"; g.gridSize = 1000
        let graph = w.spawn(Transform(position: SIMD2(64, 32)), g)
        var a = GraphNode(); a.size = SIMD2(30, 30); a.titleHeight = 8; a.inputs = 0; a.outputs = 1; a.title = ""
        var b = a; b.inputs = 1; b.outputs = 0
        let na = w.spawn(Transform(position: SIMD2(-40, 0)), a), nb = w.spawn(Transform(position: SIMD2(40, 0)), b)
        w.setParent(na, to: graph); w.setParent(nb, to: graph)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: 128, height: 64) { _ = r.encode(world: &world, viewport: (128, 64), into: $0) }.image!
        // node A body at x 9..39; the wire runs from its right edge (x 39) to B's left edge (x 89) at y = 32 + 4 (port at body center)
        var wireLit = 0
        for x in 45..<85 { for y in 30..<40 where img[x, y].r > 200 && img[x, y].g > 150 && img[x, y].b < 120 { wireLit += 1; break } }
        #expect(wireLit > 30, "the yellow wire crosses the gap between the nodes (\(wireLit) columns)")
        #expect(img[24, 40].r < 60 && img[24, 40].b > 30, "node body (dark blue-grey) is drawn")
        #expect(img[4, 4].r < 40, "background")
    }
}
