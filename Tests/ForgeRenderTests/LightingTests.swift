// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeMath
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(a[50, 32].r > 30, "sem sombra, a luz atravessa")
        #expect(b[50, 32].r == 0, "atrás da parede está escuro")
        #expect(b[36, 32].r > 60 && b[20, 32].r > 60, "antes da parede continua iluminado")
        #expect(abs(Int(b[36, 32].r) - Int(a[36, 32].r)) < 12, "a parte iluminada é igual à luz sem sombra (mesma curva de queda)")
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
        #expect(abs(Int(dark[10, 10].r) - 128) < 4, "0,5 × branco ≈ 128 (blend em sRGB, ADR 0013); veio \(dark[10, 10].r)")
        var d = Light2D(); d.kind = .directional; d.color = SIMD4(0.2, 0, 0, 1)
        _ = w.spawn(d)
        let lit = try render(&w)
        #expect(lit[10, 10].r > dark[10, 10].r && lit[10, 10].g == dark[10, 10].g)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(img[32, 32].r == 255 && img[24, 24].r == 255, "dentro da caixa 20×20")
        #expect(img[10, 10].r == 0 && img[50, 50].r == 0 && img[32, 50].r == 0, "fora da caixa é recortado")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct NormalMapTests {
    /// Um sprite 64×64 com mapa de normais constante, aceso por uma luz em `lightAt` (altura 40, raio 200) sobre ambiente `ambient`.
    private func shade(normal: SIMD4<UInt8>, lightAt: SIMD2<Float>, ambient: Float = 0.1, withNormalMap: Bool = true) throws -> RGBAImage {
        var w = World()
        var spr = Sprite(); spr.texture = AssetRef(path: "builtin:white"); spr.size = SIMD2(64, 64)
        if withNormalMap { spr.normalMap = AssetRef(path: "n.png") }
        _ = w.spawn(Transform(position: SIMD2(32, 32)), spr)
        var cm = CanvasModulate(); cm.color = SIMD4(ambient, ambient, ambient, 1)
        _ = w.spawn(cm)
        var l = Light2D(); l.radius = 200; l.height = 40; l.energy = 0.4; l.color = SIMD4(1, 1, 1, 1)
        // `shadows = false` ainda desenha o brilho aditivo; afastamos a luz do centro e olhamos um canto do sprite que o brilho mal alcança
        _ = w.spawn(Transform(position: lightAt), l)
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.loader = { $0.path == "n.png" ? TextureData(width: 1, height: 1, rgba: [normal.x, normal.y, normal.z, 255]) : nil }
        var world = w
        return try ctx.render(width: 64, height: 64) { _ = r.encode(world: &world, viewport: (64, 64), into: $0) }.image!
    }

    @Test func aNormalFacingTheLightIsBrighterThanOneFacingAway() throws {
        // normal para a direita (+x) → (255, 128, 128); luz à direita (x = 120) e à esquerda (x = −56), as duas a 88 px do centro do sprite
        let facing = try shade(normal: SIMD4(255, 128, 128, 255), lightAt: SIMD2(120, 32))
        let away = try shade(normal: SIMD4(255, 128, 128, 255), lightAt: SIMD2(-56, 32))
        #expect(facing[32, 32].r > away[32, 32].r + 15, "virada para a luz: \(facing[32, 32].r) × de costas: \(away[32, 32].r)")
    }

    @Test func withoutNormalMapTheSpriteOnlyGetsTheAmbient() throws {
        let plain = try shade(normal: SIMD4(128, 128, 255, 255), lightAt: SIMD2(120, 32), withNormalMap: false)
        let lit = try shade(normal: SIMD4(128, 128, 255, 255), lightAt: SIMD2(120, 32))
        #expect(lit[10, 32].r > plain[10, 32].r, "o sprite com mapa de normais recebe a luz; o sem mapa fica no ambiente (mais o brilho)")
    }

    @Test func aFlatNormalIsBrightestUnderTheLight() throws {
        let img = try shade(normal: SIMD4(128, 128, 255, 255), lightAt: SIMD2(32, 32))
        #expect(img[32, 32].r > img[8, 32].r + 5, "\(img[32, 32].r) × \(img[8, 32].r)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct NinePatchTests {
    @Test func cornersKeepTheirSizeWhileTheCenterStretches() throws {
        // textura 6×6: borda de 2 px vermelha, miolo verde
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
        #expect(img[12, 12].r == 255 && img[13, 13].r == 255, "canto de 2 px, sem esticar")
        #expect(img[14, 14].g == 255 && img[32, 32].g == 255 && img[49, 32].g == 255, "o miolo estica por toda a área interna")
        #expect(img[51, 32].r == 255 && img[32, 51].r == 255, "a borda do outro lado também mede 2 px")
        #expect(img[10, 10].r == 0 && img[10, 10].g == 0, "fora do painel")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(Int(glossy[32, 32].r) > Int(matte[32, 32].r) + 10, "\(glossy[32, 32].r) × \(matte[32, 32].r)")
        #expect(off[32, 32].r == matte[32, 32].r, "specular 0 = sem brilho")
    }

    @Test func occludersShadowLitSprites() throws {
        let open = try render(base()), shadowed = try render(base(shadows: true, occluder: true))
        #expect(Int(open[56, 32].r) > Int(shadowed[56, 32].r) + 10, "atrás da parede: \(shadowed[56, 32].r) × aberto \(open[56, 32].r)")
        #expect(abs(Int(open[20, 32].r) - Int(shadowed[20, 32].r)) < 6, "do lado da luz nada muda")
    }

    @Test func canvasLayerSpritesAreLitToo() throws {
        let canvas = try render(base(canvas: true))
        #expect(Int(canvas[32, 32].r) > Int(canvas[2, 2].r) + 10, "\(canvas[32, 32].r) × \(canvas[2, 2].r)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(ltr[14, 32].r == 255 && ltr[22, 32].b == 255 && ltr[22, 32].r == 0, "25 % da largura (10 px) vermelhos, o resto é o fundo azul")
        let btt = try render(scene(.bottomToTop), textures: tex)
        #expect(btt[32, 50].r == 255 && btt[32, 20].b == 255 && btt[32, 20].r == 0, "sobe a partir de baixo")
        #expect(ltr[2, 2].r == 0 && ltr[2, 2].b == 0, "fora da barra")
    }

    @Test func richTextDrawsColoredRunsAndUnderlines() throws {
        var w = World()
        var r = RichText(); r.text = "[color=#ff0000][u]HHHH[/u][/color]"; r.size = 24; r.color = SIMD4(0, 1, 0, 1)
        _ = w.spawn(Transform(position: SIMD2(4, 4)), r)
        let img = try render(w)
        var red = 0, green = 0
        for y in 0..<64 { for x in 0..<64 where img[x, y].r > 200 && img[x, y].g < 60 { red += 1 } }
        for y in 0..<64 { for x in 0..<64 where img[x, y].g > 200 && img[x, y].r < 60 { green += 1 } }
        #expect(red > 30 && green == 0, "o trecho colorido sobrescreve a cor do componente (vermelho \(red), verde \(green))")
    }

    @Test func linkButtonDrawsUnderlinedTextWithoutABox() throws {
        var w = World()
        var b = UIButton(); b.style = .link; b.text = "Link"; b.size = SIMD2(40, 20); b.fontSize = 16
        _ = w.spawn(Transform(position: SIMD2(32, 32)), b)
        let img = try render(w)
        // sem caixa: o canto do retângulo do botão fica vazio; o sublinhado (1 px) aparece abaixo do texto
        #expect(img[13, 23].r == 0 && img[13, 23].g == 0)
        var lit = 0
        for x in 0..<64 where img[x, 41].r > 100 || img[x, 42].r > 100 { lit += 1 }
        #expect(lit > 10, "sublinhado visível (\(lit) px)")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(abs(Int(img[48, 16].r) - 64) < 4 && img[48, 16].g == 255, "0,5 × 0,5 = 0,25 do vermelho")
        #expect(img[16, 48].r == 255 && img[48, 48].r == 255, "o que não está sob o modulate fica intacto")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(single > 3 && wrapped > single * 2, "uma linha ocupa \(single) linhas de pixels; com quebra \(wrapped)")
    }
}
