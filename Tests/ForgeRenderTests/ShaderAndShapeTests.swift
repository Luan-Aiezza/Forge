// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import Testing
import ForgeCore
import ForgeScene
import ForgeTesting
import ForgeMath
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct ShaderTests {
    typealias Pix = RGBAImage.Pixel

    private func scene(shader: String) -> World {
        var w = World()
        var s = Sprite(); s.texture = AssetRef(path: "red.png"); s.size = SIMD2(16, 16); s.shader = AssetRef(path: shader)
        _ = w.spawn(Transform(position: SIMD2(16, 16)), s)
        return w
    }

    private func render(_ w: World, sources: [String: String], time: Float = 0) throws -> (RGBAImage, SceneRenderer) {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        r.shaderLoader = { sources[$0.path] }
        r.sprites.time = time
        var world = w
        let img = try ctx.render(width: 32, height: 32) { _ = r.encode(world: &world, viewport: (32, 32), into: $0) }.image!
        return (img, r)
    }

    @Test func userFragmentTransformsTheColor() throws {
        let invert = "float4 forge_fragment(float4 color, float2 uv, float2 pixel, float time) { return float4(1.0 - color.rgb, color.a); }"
        let (img, r) = try render(scene(shader: "invert.metal"), sources: ["invert.metal": invert])
        #expect(img[16, 16] == Pix(r: 0, g: 255, b: 255), "vermelho invertido = ciano")
        #expect(r.shaderErrors.isEmpty)
    }

    @Test func timeUniformReachesTheShader() throws {
        let src = "float4 forge_fragment(float4 color, float2 uv, float2 pixel, float time) { return float4(color.r * time, 0, 0, 1); }"
        let (a, _) = try render(scene(shader: "t.metal"), sources: ["t.metal": src], time: 0.5)
        #expect(abs(Int(a[16, 16].r) - 128) <= 1)
        let (b, _) = try render(scene(shader: "t.metal"), sources: ["t.metal": src], time: 1)
        #expect(b[16, 16].r == 255)
    }

    @Test func pixelPositionIsAvailable() throws {
        let src = "float4 forge_fragment(float4 color, float2 uv, float2 pixel, float time) { return float4(pixel.x < 16.0 ? 1.0 : 0.0, 0, pixel.x < 16.0 ? 0.0 : 1.0, 1); }"
        let (img, _) = try render(scene(shader: "p.metal"), sources: ["p.metal": src])
        #expect(img[10, 16] == Pix(r: 255, g: 0, b: 0) && img[20, 16] == Pix(r: 0, g: 0, b: 255))
    }

    @Test func compileErrorMissingAndOversizedFallBackToTheDefaultShader() throws {
        let broken = "float4 forge_fragment(float4 color, float2 uv, float2 pixel, float time) { return nao_existe; }"
        let (img, r) = try render(scene(shader: "broken.metal"), sources: ["broken.metal": broken])
        #expect(img[16, 16] == Pix(r: 255, g: 0, b: 0), "o sprite continua visível, com o shader padrão")
        #expect(r.shaderErrors["broken.metal"]?.contains("nao_existe") == true)
        let (img2, r2) = try render(scene(shader: "falta.metal"), sources: [:])
        #expect(img2[16, 16] == Pix(r: 255, g: 0, b: 0) && r2.shaderErrors["falta.metal"] == "shader não encontrado")
        let big = String(repeating: "// x\n", count: SpriteRenderer.maxShaderSource)
        let (img3, r3) = try render(scene(shader: "big.metal"), sources: ["big.metal": big])
        #expect(img3[16, 16] == Pix(r: 255, g: 0, b: 0) && r3.shaderErrors["big.metal"]?.contains("passa de") == true)
    }

    @Test func materialsBreakBatchesAndArePerSprite() throws {
        let invert = "float4 forge_fragment(float4 color, float2 uv, float2 pixel, float time) { return float4(1.0 - color.rgb, color.a); }"
        var w = scene(shader: "i.metal")
        var plain = Sprite(); plain.texture = AssetRef(path: "red.png"); plain.size = SIMD2(8, 8)
        _ = w.spawn(Transform(position: SIMD2(4, 4)), plain)
        let (img, _) = try render(w, sources: ["i.metal": invert])
        #expect(img[4, 4] == Pix(r: 255, g: 0, b: 0) && img[20, 20] == Pix(r: 0, g: 255, b: 255))
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct ShapedTilemapRenderTests {
    typealias Pix = RGBAImage.Pixel

    private func render(_ map: Tilemap, at p: SIMD2<Float>) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.register("t.png", TextureData(width: 2, height: 1, rgba: [255, 0, 0, 255, 0, 255, 0, 255]))   // tile 0 vermelho, tile 1 verde
        var w = World()
        _ = w.spawn(Transform(position: p), map)
        return try ctx.render(width: 64, height: 64) { _ = r.encode(world: &w, viewport: (64, 64), into: $0) }.image!
    }

    @Test func isometricCellsLandWhereTheGeometryPutsThem() throws {
        var m = Tilemap(); m.tileset = AssetRef(path: "t.png"); m.shape = .isometric; m.tileSize = SIMD2(1, 1); m.columns = 2
        m.tileSize = SIMD2(1, 1)
        // atlas 2×1 com tiles de 1 px é pequeno demais para ver: usa tiles 8×8 reescalando o atlas
        m.tileSize = SIMD2(8, 8); m.columns = 2
        m.data = "0,1\n1,0"
        let img = try render(m, at: SIMD2(32, 8))
        // célula (1,0): centro = (4, 8)+... com tileSize 8×8: ((1-0)*4, (1+0+1)*4) = (4, 8) → mundo (36, 16)
        let c = TilemapGeometry.center(x: 1, y: 0, shape: .isometric, tileSize: SIMD2(8, 8))
        #expect(c == SIMD2(4, 8))
        #expect(img[Int(32 + c.x), Int(8 + c.y)] == Pix(r: 0, g: 255, b: 0) || img[Int(32 + c.x), Int(8 + c.y)] == Pix(r: 255, g: 0, b: 0), "há tile na posição da célula")
        // célula (0,1): à esquerda do eixo
        let d = TilemapGeometry.center(x: 0, y: 1, shape: .isometric, tileSize: SIMD2(8, 8))
        #expect(d.x < 0 && img[Int(32 + d.x), Int(8 + d.y)] != Pix(r: 0, g: 0, b: 0))
        // onde não há célula (acima do primeiro losango) continua vazio
        #expect(img[32, 2] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func pickerUsesTheSameGeometry() {
        var m = Tilemap(); m.shape = .hexagonalPointy; m.tileSize = SIMD2(16, 16); m.data = "0,0\n0,0"
        var w = World()
        let e = w.spawn(Transform(position: SIMD2(10, 10)), m)
        let c = TilemapGeometry.center(x: 1, y: 1, shape: .hexagonalPointy, tileSize: SIMD2(16, 16))
        #expect(ScenePicker.topEntity(at: SIMD2(10, 10) + c, in: &w, viewport: SIMD2(200, 200)) == e)
        #expect(ScenePicker.topEntity(at: SIMD2(10, 10) + c + SIMD2(200, 0), in: &w, viewport: SIMD2(300, 300)) == nil)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct VertexShaderTests {
    typealias Pix = RGBAImage.Pixel

    private func render(_ shader: String) throws -> (RGBAImage, SceneRenderer) {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        r.shaderLoader = { $0.path == "s.metal" ? shader : nil }
        var w = World()
        var s = Sprite(); s.texture = AssetRef(path: "red.png"); s.size = SIMD2(8, 8); s.shader = AssetRef(path: "s.metal")
        _ = w.spawn(Transform(position: SIMD2(10, 10)), s)
        return (try ctx.render(width: 32, height: 32) { _ = r.encode(world: &w, viewport: (32, 32), into: $0) }.image!, r)
    }

    @Test func vertexHookMovesTheCornersWithoutAFragmentHook() throws {
        let (img, r) = try render("float2 forge_vertex(float2 v, float2 uv, float time) { return v + float2(12.0, 0.0); }")
        #expect(r.shaderErrors.isEmpty)
        #expect(img[22, 10] == Pix(r: 255, g: 0, b: 0), "deslocado 12 px para a direita: o quadrado de 8 px, que ficava em 6…14, fica em 18…26")
        #expect(img[10, 10] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func vertexHookCanStretchTheSprite() throws {
        let (img, _) = try render("float2 forge_vertex(float2 v, float2 uv, float time) { return v * 2.0; }")
        #expect(img[17, 10] == Pix(r: 255, g: 0, b: 0) && img[3, 10] == Pix(r: 255, g: 0, b: 0), "o dobro da largura em torno da origem do item")
    }

    @Test func bothHooksTogetherAndNeitherIsAnError() throws {
        let both = """
        float2 forge_vertex(float2 v, float2 uv, float time) { return v + float2(0.0, 10.0); }
        float4 forge_fragment(float4 c, float2 uv, float2 p, float t) { return float4(c.g, c.r, c.b, c.a); }
        """
        let (img, r0) = try render(both)
        #expect(r0.shaderErrors.isEmpty, "\(r0.shaderErrors)")
        #expect(img[10, 20] == Pix(r: 0, g: 255, b: 0), "movido para baixo e com R/G trocados")
        let (plain, r) = try render("// nada útil")
        #expect(plain[10, 10] == Pix(r: 255, g: 0, b: 0) && r.shaderErrors["s.metal"]?.contains("precisa definir") == true)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct ColorRectTests {
    @Test func builtinWhiteTintsIntoASolidRectangle() throws {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var w = World()
        var s = Sprite(); s.texture = AssetRef(path: "builtin:white"); s.size = SIMD2(10, 10); s.tint = SIMD4(0.2, 0.4, 1, 1)
        _ = w.spawn(Transform(position: SIMD2(16, 16)), s)
        let img = try ctx.render(width: 32, height: 32) { _ = r.encode(world: &w, viewport: (32, 32), into: $0) }.image!
        #expect(img[16, 16] == RGBAImage.Pixel(r: 51, g: 102, b: 255) && img[2, 2] == RGBAImage.Pixel(r: 0, g: 0, b: 0))
    }

    @Test func resolverTreatsBuiltinAsExisting() {
        let resolver = AssetResolver(root: URL(fileURLWithPath: "/nada"), exists: { _ in false })
        #expect(resolver.resolve(AssetRef(path: "builtin:white")) == .byPath(path: "builtin:white", warning: nil))
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct ParallaxTests {
    typealias Pix = RGBAImage.Pixel
    private func render(cameraX: Float, factor: SIMD2<Float>) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var w = World()
        var cam = Camera(); cam.current = true
        _ = w.spawn(Transform(position: SIMD2(cameraX, 0)), cam)
        var s = Sprite(); s.texture = AssetRef(path: "builtin:white"); s.size = SIMD2(6, 6); s.tint = SIMD4(1, 0, 0, 1)
        var p = Parallax(); p.factor = factor
        _ = w.spawn(Transform(position: SIMD2(0, 0)), s, p)
        return try ctx.render(width: 64, height: 32) { _ = r.encode(world: &w, viewport: (64, 32), into: $0) }.image!
    }

    @Test func factorControlsHowMuchTheLayerFollowsTheCamera() throws {
        // sem câmera movendo: o sprite em (0,0) fica no centro (32, 16)
        #expect(try render(cameraX: 0, factor: SIMD2(0.5, 0.5))[32, 16] == Pix(r: 255, g: 0, b: 0))
        // câmera em x = 20: fator 1 → o sprite sai 20 px para a esquerda do centro; fator 0 → fica fixo no centro; 0,5 → 10 px
        let normal = try render(cameraX: 20, factor: SIMD2(1, 1)), fixed = try render(cameraX: 20, factor: SIMD2(0, 0)), half = try render(cameraX: 20, factor: SIMD2(0.5, 0.5))
        #expect(normal[12, 16] == Pix(r: 255, g: 0, b: 0) && normal[32, 16] == Pix(r: 0, g: 0, b: 0))
        #expect(fixed[32, 16] == Pix(r: 255, g: 0, b: 0) && fixed[12, 16] == Pix(r: 0, g: 0, b: 0))
        #expect(half[22, 16] == Pix(r: 255, g: 0, b: 0) && half[32, 16] == Pix(r: 0, g: 0, b: 0))
    }
}
