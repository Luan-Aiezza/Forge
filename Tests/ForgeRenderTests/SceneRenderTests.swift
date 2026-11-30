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
struct SceneRenderTests {
    typealias Pix = RGBAImage.Pixel

    private func solid(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) -> TextureData { .solid(SIMD4(r, g, b, a)) }

    private func render(_ world: inout World, size: Int = 64, setup: (SceneRenderer) -> Void = { _ in }) throws -> (RGBAImage, SceneRenderer.Stats) {
        let context = try #require(OffscreenContext())
        let renderer = try SceneRenderer(device: context.device)
        renderer.register("red.png", solid(255, 0, 0)); renderer.register("green.png", solid(0, 255, 0))
        renderer.register("blue.png", solid(0, 0, 255))
        setup(renderer)
        var stats = SceneRenderer.Stats()
        var w = world
        let frame = try context.render(width: size, height: size) { enc in stats = renderer.encode(world: &w, viewport: (size, size), into: enc) }
        world = w
        return (frame.image!, stats)
    }

    private func sprite(_ path: String, size: Float = 16, tint: SIMD4<Float> = .one, z: Int = 0, layer: Int = 0) -> Sprite {
        var s = Sprite()
        s.texture = AssetRef(path: path); s.size = SIMD2(size, size); s.tint = tint; s.z = z; s.layer = layer
        return s
    }

    @Test func spriteAtTheCameraCenterLandsInTheMiddleOfTheScreen() throws {
        var w = World()
        _ = w.spawn(Transform(), { var c = Camera(); c.current = true; return c }())
        _ = w.spawn(Transform(position: SIMD2(0, 0)), sprite("red.png"))
        let (img, stats) = try render(&w)
        #expect(img[32, 32] == Pix(r: 255, g: 0, b: 0) && img[24, 24] == Pix(r: 255, g: 0, b: 0) && img[39, 39] == Pix(r: 255, g: 0, b: 0))
        #expect(img[23, 32] == Pix(r: 0, g: 0, b: 0) && img[40, 32] == Pix(r: 0, g: 0, b: 0) && img[32, 40] == Pix(r: 0, g: 0, b: 0))
        #expect(stats.sprites == 1 && stats.drawCalls == 1 && stats.missingTextures == 0)
    }

    @Test func withoutACameraWorldOriginIsTheTopLeftCorner() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(20, 10)), sprite("green.png", size: 10))
        let (img, _) = try render(&w)
        #expect(img[15, 5] == Pix(r: 0, g: 255, b: 0) && img[24, 14] == Pix(r: 0, g: 255, b: 0))
        #expect(img[14, 5] == Pix(r: 0, g: 0, b: 0) && img[25, 14] == Pix(r: 0, g: 0, b: 0) && img[20, 4] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func hierarchyRotationAndScaleReachTheScreen() throws {
        var w = World()
        let parent = w.spawn(Transform(position: SIMD2(32, 32), rotation: .pi / 2, scale: SIMD2(2, 2)))
        let child = w.spawn(Transform(position: SIMD2(8, 0)), sprite("blue.png", size: 4))
        w.setParent(child, to: parent)
        let (img, _) = try render(&w)
        // filho em (8,0) local: gira 90° e dobra → (0,16) abaixo do pai; lado 8 (4×2) centrado ali
        #expect(img[32, 48] == Pix(r: 0, g: 0, b: 255) && img[28, 44] == Pix(r: 0, g: 0, b: 255) && img[35, 51] == Pix(r: 0, g: 0, b: 255))
        #expect(img[32, 40] == Pix(r: 0, g: 0, b: 0) && img[24, 48] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func drawOrderIsLayerThenZThenTreeOrder() throws {
        func topColor(_ build: (inout World) -> Void) throws -> Pix {
            var w = World(); build(&w)
            return try render(&w).0[10, 10]
        }
        let at = Transform(position: SIMD2(10, 10))
        // mesmo z: o último da árvore fica em cima
        #expect(try topColor { w in _ = w.spawn(at, sprite("red.png")); _ = w.spawn(at, sprite("green.png")) } == Pix(r: 0, g: 255, b: 0))
        // z maior vence, independentemente da ordem
        #expect(try topColor { w in _ = w.spawn(at, sprite("red.png", z: 5)); _ = w.spawn(at, sprite("green.png")) } == Pix(r: 255, g: 0, b: 0))
        // a camada manda mais que o z
        #expect(try topColor { w in
            _ = w.spawn(at, sprite("red.png", z: 100, layer: 0)); _ = w.spawn(at, sprite("green.png", z: -100, layer: 1))
        } == Pix(r: 0, g: 255, b: 0))
        // irmãos seguem a ordem dos irmãos, não a de criação
        #expect(try topColor { w in
            let p = w.spawn(Transform())
            let a = w.spawn(at, sprite("red.png")), b = w.spawn(at, sprite("green.png"))
            w.setParent(b, to: p); w.setParent(a, to: p, at: 1)   // a vem depois de b
        } == Pix(r: 255, g: 0, b: 0))
    }

    @Test func batchingJoinsNeighboursAndBreaksOnStateChange() throws {
        var w = World()
        for i in 0..<4 { _ = w.spawn(Transform(position: SIMD2(Float(i) * 10, 5)), sprite("red.png", size: 8)) }
        _ = w.spawn(Transform(position: SIMD2(50, 5)), sprite("green.png", size: 8))
        _ = w.spawn(Transform(position: SIMD2(5, 30)), sprite("red.png", size: 8))
        let (_, stats) = try render(&w)
        #expect(stats.sprites == 6 && stats.drawCalls == 3, "4 vermelhos juntos, 1 verde, 1 vermelho: nunca reordena por textura")
    }

    @Test func tintAlphaFlipAndBlendModes() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(10, 10)), sprite("red.png", tint: SIMD4(1, 1, 1, 0.5)))
        let half = try render(&w).0[10, 10]
        #expect(abs(Int(half.r) - 128) <= 1 && half.g == 0 && half.b == 0)

        w = World()
        _ = w.spawn(Transform(position: SIMD2(10, 10)), sprite("red.png"))
        var add = sprite("green.png"); add.blend = .add
        _ = w.spawn(Transform(position: SIMD2(10, 10)), add)
        #expect(try render(&w).0[10, 10] == Pix(r: 255, g: 255, b: 0))

        w = World()
        _ = w.spawn(Transform(position: SIMD2(10, 10)), sprite("red.png", tint: SIMD4(0, 1, 0, 1)))   // vermelho × verde = preto
        #expect(try render(&w).0[10, 10] == Pix(r: 0, g: 0, b: 0))

        // espelhamento: textura 2×1 (vermelho | azul)
        w = World()
        var flip = sprite("two.png", size: 8); flip.flipX = true
        _ = w.spawn(Transform(position: SIMD2(10, 10)), flip)
        _ = w.spawn(Transform(position: SIMD2(30, 10)), sprite("two.png", size: 8))
        let img = try render(&w) { $0.register("two.png", TextureData(width: 2, height: 1, rgba: [255, 0, 0, 255, 0, 0, 255, 255])) }.0
        #expect(img[8, 10] == Pix(r: 0, g: 0, b: 255) && img[12, 10] == Pix(r: 255, g: 0, b: 0), "espelhado: azul à esquerda")
        #expect(img[28, 10] == Pix(r: 255, g: 0, b: 0) && img[32, 10] == Pix(r: 0, g: 0, b: 255))
    }

    @Test func cameraZoomOffsetAndCulling() throws {
        var w = World()
        var cam = Camera(); cam.current = true; cam.zoom = 2
        _ = w.spawn(Transform(position: SIMD2(100, 100)), cam)
        _ = w.spawn(Transform(position: SIMD2(100, 100)), sprite("red.png", size: 8))
        _ = w.spawn(Transform(position: SIMD2(5000, 5000)), sprite("green.png", size: 8))
        let (img, stats) = try render(&w)
        #expect(img[32, 32] == Pix(r: 255, g: 0, b: 0) && img[24, 24] == Pix(r: 255, g: 0, b: 0) && img[39, 39] == Pix(r: 255, g: 0, b: 0), "zoom 2: 8 px viram 16")
        #expect(img[22, 32] == Pix(r: 0, g: 0, b: 0) && img[41, 32] == Pix(r: 0, g: 0, b: 0))
        #expect(stats.sprites == 1 && stats.culled == 1)
    }

    @Test func missingTextureIsMagentaAndCounted() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(10, 10)), sprite("nao_existe.png"))
        let (img, stats) = try render(&w)
        #expect(img[10, 10] == Pix(r: 255, g: 0, b: 255) && stats.missingTextures == 1)
        // o carregador resolve o que não foi registrado
        let (img2, s2) = try render(&w) { $0.loader = { $0.path == "nao_existe.png" ? TextureData.solid(SIMD4(1, 2, 3, 255)) : nil } }
        #expect(img2[10, 10] == Pix(r: 1, g: 2, b: 3) && s2.missingTextures == 0)
    }

    /// 3.7: `.forge.json` → `World` → pixels.
    @Test func aSceneFileRendersEndToEnd() throws {
        let text = """
        {"kind":"scene","version":1,"entities":[
          {"id":"cam","components":{"camera":{"current":true}}},
          {"id":"a","components":{"transform":{"position":[-10,0]},"sprite":{"texture":{"path":"red.png"},"size":[8,8]}}},
          {"id":"b","components":{"transform":{"position":[10,0]},"sprite":{"texture":{"path":"blue.png"},"size":[8,8],"z":1}}}
        ]}
        """
        var w = World()
        _ = SceneInstantiator.instantiate(try SceneFile.read(Array(text.utf8)), registry: .standard(), into: &w)
        let (img, stats) = try render(&w)
        #expect(img[22, 32] == Pix(r: 255, g: 0, b: 0) && img[42, 32] == Pix(r: 0, g: 0, b: 255) && img[32, 32] == Pix(r: 0, g: 0, b: 0))
        #expect(stats.sprites == 2)
    }
}

@Suite struct FileTextureLoaderTests {
    @Test func loadsPNGWithStraightAlphaAndRejectsEscapes() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-tex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("art"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var img = RGBAImage(width: 2, height: 1, fill: .init(r: 0, g: 0, b: 0, a: 0))
        img[0, 0] = .init(r: 200, g: 100, b: 50, a: 255); img[1, 0] = .init(r: 200, g: 100, b: 50, a: 128)
        try img.pngData().write(to: dir.appendingPathComponent("art/t.png"))
        let loader = FileTextureLoader(root: dir)
        let t = try #require(loader.load(AssetRef(path: "art/t.png")))
        #expect(t.width == 2 && t.height == 1)
        #expect(Array(t.rgba[0..<4]) == [200, 100, 50, 255])
        #expect(abs(Int(t.rgba[4]) - 200) <= 2 && t.rgba[7] == 128, "alfa reto: a cor não escurece com a transparência")
        #expect(loader.load(AssetRef(path: "../x.png")) == nil && loader.load(AssetRef(path: "/etc/passwd")) == nil)
        #expect(loader.load(AssetRef(path: "art/nao.png")) == nil)
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("art/lixo.png"))
        #expect(loader.load(AssetRef(path: "art/lixo.png")) == nil, "arquivo corrompido não derruba")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct TilemapRenderTests {
    typealias Pix = RGBAImage.Pixel

    /// Atlas 12×4: tile 0 vermelho, tile 1 verde, tile 2 metade vermelha e metade azul.
    private func atlas() -> TextureData {
        var px: [UInt8] = []
        for _ in 0..<4 {
            for x in 0..<12 {
                switch x / 4 {
                case 0: px += [255, 0, 0, 255]
                case 1: px += [0, 255, 0, 255]
                default: px += (x % 4 < 2) ? [255, 0, 0, 255] : [0, 0, 255, 255]
                }
            }
        }
        return TextureData(width: 12, height: 4, rgba: px)
    }

    private func render(_ world: inout World, size: Int = 16) throws -> (RGBAImage, SceneRenderer.Stats) {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.register("tiles.png", atlas())
        var stats = SceneRenderer.Stats()
        var w = world
        let img = try ctx.render(width: size, height: size) { stats = r.encode(world: &w, viewport: (size, size), into: $0) }.image!
        return (img, stats)
    }

    private func map(_ data: String, z: Int = 0) -> Tilemap {
        var m = Tilemap()
        m.tileset = AssetRef(path: "tiles.png"); m.tileSize = SIMD2(4, 4); m.columns = 3; m.data = data; m.z = z
        return m
    }

    @Test func drawsCellsFromTheAtlasWithFlipsAndSkipsEmptyOnes() throws {
        var w = World()
        _ = w.spawn(Transform(), map("0,1,2h\n,2,0"))
        let (img, stats) = try render(&w)
        #expect(img[1, 1] == Pix(r: 255, g: 0, b: 0) && img[5, 1] == Pix(r: 0, g: 255, b: 0), "tiles 0 e 1")
        #expect(img[8, 1] == Pix(r: 0, g: 0, b: 255) && img[11, 1] == Pix(r: 255, g: 0, b: 0), "tile 2 espelhado: azul à esquerda")
        #expect(img[1, 5] == Pix(r: 0, g: 0, b: 0), "célula vazia")
        #expect(img[4, 5] == Pix(r: 255, g: 0, b: 0) && img[7, 5] == Pix(r: 0, g: 0, b: 255), "tile 2 sem espelho")
        #expect(img[9, 5] == Pix(r: 255, g: 0, b: 0))
        #expect(stats.sprites == 5 && stats.drawCalls == 1, "um draw para todas as células")
    }

    @Test func onlyVisibleCellsBecomeInstances() throws {
        var w = World()
        let rows = (0..<200).map { _ in String(repeating: "0,", count: 199) + "0" }.joined(separator: "\n")   // 200×200 = 40 mil células
        _ = w.spawn(Transform(position: SIMD2(-400, -400)), map(rows))                                           // a janela 16×16 vê só uma região
        let (_, stats) = try render(&w)
        #expect(stats.sprites <= 25, "visíveis: \(stats.sprites)")
        var inside = World()
        _ = inside.spawn(Transform(position: SIMD2(-398, -398)), map(rows))
        let (img, s2) = try render(&inside)
        #expect(s2.sprites > 0 && s2.sprites <= 25 && img[8, 8] == RGBAImage.Pixel(r: 255, g: 0, b: 0))
    }

    @Test func tilemapSortsWithSpritesByZ() throws {
        var w = World()
        _ = w.spawn(Transform(), map("0,0\n0,0", z: 0))
        var s = Sprite(); s.texture = AssetRef(path: "tiles.png"); s.size = SIMD2(4, 4); s.z = -1   // abaixo do mapa
        _ = w.spawn(Transform(position: SIMD2(2, 2)), s)
        let (img, _) = try render(&w)
        #expect(img[2, 2] == Pix(r: 255, g: 0, b: 0), "o mapa (z 0) cobre o sprite (z −1)")
    }
}

@Suite struct PickerTests {
    private func sprite(_ size: Float, z: Int = 0, layer: Int = 0, tint: SIMD4<Float> = .one) -> Sprite {
        var s = Sprite(); s.size = SIMD2(size, size); s.z = z; s.layer = layer; s.tint = tint
        return s
    }

    @Test func returnsTopmostFirstInDrawOrderAndHonorsTransformAndCamera() {
        var w = World()
        let back = w.spawn(Transform(position: SIMD2(50, 50)), sprite(40))
        let front = w.spawn(Transform(position: SIMD2(60, 50)), sprite(40, z: 1))
        let far = w.spawn(Transform(position: SIMD2(500, 500)), sprite(10))
        let vp = SIMD2<Float>(200, 100)
        #expect(ScenePicker.entities(at: SIMD2(55, 50), in: &w, viewport: vp) == [front, back], "z maior primeiro")
        #expect(ScenePicker.topEntity(at: SIMD2(35, 50), in: &w, viewport: vp) == back)
        #expect(ScenePicker.entities(at: SIMD2(10, 10), in: &w, viewport: vp).isEmpty)
        // câmera: centro em (500,500) → o ponto central da tela é o `far`
        _ = w.spawn(Transform(position: SIMD2(500, 500)), { var c = Camera(); c.current = true; return c }())
        #expect(ScenePicker.topEntity(at: SIMD2(100, 50), in: &w, viewport: vp) == far)
    }

    @Test func rotatedAndTransparentSpritesAndLayers() {
        var w = World()
        let thin = w.spawn(Transform(position: SIMD2(50, 50), rotation: .pi / 2), { var s = Sprite(); s.size = SIMD2(40, 4); return s }())
        #expect(ScenePicker.topEntity(at: SIMD2(50, 65), in: &w, viewport: SIMD2(100, 100)) == thin, "girado 90°: ocupa a vertical")
        #expect(ScenePicker.topEntity(at: SIMD2(65, 50), in: &w, viewport: SIMD2(100, 100)) == nil)
        let ghost = w.spawn(Transform(position: SIMD2(10, 10)), sprite(8, tint: SIMD4(1, 1, 1, 0)))
        #expect(ScenePicker.topEntity(at: SIMD2(10, 10), in: &w, viewport: SIMD2(100, 100)) != ghost, "alfa 0 não é clicável")
        let upper = w.spawn(Transform(position: SIMD2(80, 80)), sprite(10, z: -50, layer: 3))
        _ = w.spawn(Transform(position: SIMD2(80, 80)), sprite(10, z: 100, layer: 0))
        #expect(ScenePicker.topEntity(at: SIMD2(80, 80), in: &w, viewport: SIMD2(100, 100)) == upper, "a camada manda mais que o z")
    }

    @Test func tilemapOnlyCountsNonEmptyCells() {
        var w = World()
        var m = Tilemap(); m.tileSize = SIMD2(10, 10); m.data = "0,\n,0"
        let e = w.spawn(Transform(position: SIMD2(20, 20)), m)
        #expect(ScenePicker.topEntity(at: SIMD2(25, 25), in: &w, viewport: SIMD2(100, 100)) == e)
        #expect(ScenePicker.topEntity(at: SIMD2(35, 25), in: &w, viewport: SIMD2(100, 100)) == nil, "célula vazia")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct DebugDrawTests {
    typealias Pix = RGBAImage.Pixel
    @Test func linesDrawOnTopInWorldAndScreenSpace() throws {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        var w = World()
        var s = Sprite(); s.texture = AssetRef(path: "red.png"); s.size = SIMD2(20, 20); s.z = 100
        _ = w.spawn(Transform(position: SIMD2(16, 16)), s)
        r.debug.line(from: SIMD2(0, 16), to: SIMD2(32, 16), color: Color(r: 0, g: 1, b: 0), width: 2)           // por cima do sprite (z 100)
        r.debug.rect(Rect2(x: 2, y: 2, width: 6, height: 6), color: Color(r: 0, g: 0, b: 1), width: 2, screen: true)
        let img = try ctx.render(width: 32, height: 32) { _ = r.encode(world: &w, viewport: (32, 32), into: $0) }.image!
        #expect(img[16, 16] == Pix(r: 0, g: 255, b: 0) && img[16, 12] == Pix(r: 255, g: 0, b: 0), "linha de mundo cobre o sprite")
        #expect(img[5, 2] == Pix(r: 0, g: 0, b: 255), "retângulo em espaço de tela")
        r.debug.clear()
        let clean = try ctx.render(width: 32, height: 32) { _ = r.encode(world: &w, viewport: (32, 32), into: $0) }.image!
        #expect(clean[16, 16] == Pix(r: 255, g: 0, b: 0))
    }

    @Test func shapesProduceTheExpectedNumberOfSegments() {
        let d = DebugDraw()
        d.rect(Rect2(x: 0, y: 0, width: 4, height: 4)); #expect(d.items.count == 4)
        d.circle(center: .zero, radius: 5, segments: 12); #expect(d.items.count == 16)
        d.cross(at: .zero); #expect(d.items.count == 18)
        d.line(from: .zero, to: .zero); #expect(d.items.count == 18, "linha sem comprimento é ignorada")
        d.clear(); #expect(d.items.isEmpty)
    }
}
