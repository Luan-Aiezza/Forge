// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import Testing
import ForgeTesting
@testable import ForgeRenderSpike

/// Renderiza sprites na GPU. Sem Metal, os testes são ignorados.
@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct SpriteRenderTests {
    struct Scene {
        var instances: [SpriteInstance] = []
        var states: [SpriteState] = []
        var layers: [Int32] = []
        var z: [Int16] = []

        mutating func add(_ instance: SpriteInstance, _ state: SpriteState, layer: Int32 = 0, z: Int16 = 0) {
            instances.append(instance); states.append(state); layers.append(layer); self.z.append(z)
        }
    }

    private func render(
        _ scene: Scene, textures: [RGBAImage], width: Int, height: Int, background: SIMD4<Float> = SIMD4(0, 0, 0, 1),
        pixelSnap: Bool = false, canvas: CanvasTransform = CanvasTransform()
    ) throws -> RGBAImage {
        let context = try #require(OffscreenContext())
        let renderer = try SpriteRenderer(context: context)
        for t in textures { _ = renderer.makeTexture(t) }
        var sorter = SpriteSorter()
        let order = sorter.sortedOrder(layers: scene.layers, z: scene.z)
        let clear = MTLClearColor(
            red: Double(background.x), green: Double(background.y), blue: Double(background.z), alpha: Double(background.w))
        return try context.render(width: width, height: height, clear: clear) { encoder in
            renderer.encode(
                instances: scene.instances, states: scene.states, order: order, viewport: (width, height),
                canvas: canvas, pixelSnap: pixelSnap, into: encoder)
        }.image!
    }

    private func reference(_ scene: Scene, textures: [RGBAImage], width: Int, height: Int) -> RGBAImage {
        var sorter = SpriteSorter()
        let order = sorter.sortedOrder(layers: scene.layers, z: scene.z)
        return SpriteReference.render(
            instances: scene.instances, order: order, textures: textures, textureOf: scene.states.map(\.texture),
            width: width, height: height)
    }

    private let exact = ImageTolerance(maxChannelDelta: 1, maxDifferingPixelFraction: 0)

    @Test func nearestSamplingAtIntegerScaleIsExactlyTheCPUReference() throws {
        let checker = TestAtlas.checker(8, cell: 2, red, blue)
        var scene = Scene()
        scene.add(SpriteInstance(position: SIMD2(4, 4), size: SIMD2(32, 32)), SpriteState(texture: 0))   // 4× de ampliação
        let gpu = try render(scene, textures: [checker], width: 48, height: 48)
        let cpu = reference(scene, textures: [checker], width: 48, height: 48)
        #expect(ImageComparison.compare(gpu, cpu, tolerance: .exact).passes, "\(ImageComparison.compare(gpu, cpu, tolerance: .exact))")
        // Cada célula de 2 texels vira 8×8 pixels: conferência direta, sem usar a referência.
        #expect(gpu[4 + 3, 4 + 3] == .init(r: 255, g: 0, b: 0, a: 255))
        #expect(gpu[4 + 8, 4 + 3] == .init(r: 0, g: 0, b: 255, a: 255))
    }

    @Test func negativeSourceSizeMirrorsTheSprite() throws {
        var tile = RGBAImage(width: 4, height: 4, fill: black)
        tile[0, 0] = white   // marca no canto superior esquerdo
        var plain = Scene(), flippedX = Scene(), flippedY = Scene()
        let base = SpriteInstance(position: SIMD2(0, 0), size: SIMD2(4, 4))
        plain.add(base, SpriteState(texture: 0))
        var fx = base; fx.srcRect = SIMD4(0, 0, -1, 1)   // a origem continua sendo o canto esquerdo da região
        flippedX.add(fx, SpriteState(texture: 0))
        var fy = base; fy.srcRect = SIMD4(0, 0, 1, -1)
        flippedY.add(fy, SpriteState(texture: 0))
        let a = try render(plain, textures: [tile], width: 4, height: 4)
        let b = try render(flippedX, textures: [tile], width: 4, height: 4)
        let c = try render(flippedY, textures: [tile], width: 4, height: 4)
        #expect(a[0, 0] == .init(r: 255, g: 255, b: 255, a: 255))
        #expect(b[3, 0] == .init(r: 255, g: 255, b: 255, a: 255) && b[0, 0].r == 0)   // espelhado em X
        #expect(c[0, 3] == .init(r: 255, g: 255, b: 255, a: 255) && c[0, 0].r == 0)   // espelhado em Y
    }

    @Test func drawOrderFollowsLayerThenZThenInsertionNeverTheTexture() throws {
        // Dois sprites sobrepostos em texturas diferentes, inseridos de trás para frente em z.
        let redTile = TestAtlas.solid(4, red), blueTile = TestAtlas.solid(4, blue)
        var scene = Scene()
        scene.add(SpriteInstance(position: SIMD2(0, 0), size: SIMD2(8, 8)), SpriteState(texture: 0), z: 10)   // vermelho, z alto
        scene.add(SpriteInstance(position: SIMD2(4, 4), size: SIMD2(8, 8)), SpriteState(texture: 1), z: 0)    // azul, z baixo
        let image = try render(scene, textures: [redTile, blueTile], width: 16, height: 16)
        #expect(image[6, 6] == .init(r: 255, g: 0, b: 0, a: 255))   // o de z maior vence na sobreposição
        #expect(image[10, 10] == .init(r: 0, g: 0, b: 255, a: 255))

        // Mesmo z: vale a ordem de inserção (o último fica por cima).
        var tie = Scene()
        tie.add(SpriteInstance(position: SIMD2(0, 0), size: SIMD2(8, 8)), SpriteState(texture: 0))
        tie.add(SpriteInstance(position: SIMD2(4, 4), size: SIMD2(8, 8)), SpriteState(texture: 1))
        #expect(try render(tie, textures: [redTile, blueTile], width: 16, height: 16)[6, 6] == .init(r: 0, g: 0, b: 255, a: 255))

        // Camada maior fica por cima, mesmo com z menor.
        var layered = Scene()
        layered.add(SpriteInstance(position: SIMD2(0, 0), size: SIMD2(8, 8)), SpriteState(texture: 0), layer: 1, z: -100)
        layered.add(SpriteInstance(position: SIMD2(4, 4), size: SIMD2(8, 8)), SpriteState(texture: 1), layer: 0, z: 4000)
        #expect(try render(layered, textures: [redTile, blueTile], width: 16, height: 16)[6, 6] == .init(r: 255, g: 0, b: 0, a: 255))
    }

    @Test func pixelSnapPlacesTheSpriteOnWholePixels() throws {
        let tile = TestAtlas.checker(6, cell: 1, white, black)
        var integer = Scene(), fractional = Scene()
        integer.add(SpriteInstance(position: SIMD2(11, 6), size: SIMD2(6, 6)), SpriteState(texture: 0))
        for (fx, fy) in [(10.5, 5.5), (10.6, 5.6), (11.4, 6.4), (10.9, 6.2)] as [(Float, Float)] {
            fractional.instances = [SpriteInstance(position: SIMD2(fx, fy), size: SIMD2(6, 6))]
            fractional.states = [SpriteState(texture: 0)]; fractional.layers = [0]; fractional.z = [0]
            let a = try render(integer, textures: [tile], width: 24, height: 16)
            let b = try render(fractional, textures: [tile], width: 24, height: 16, pixelSnap: true)
            #expect(ImageComparison.compare(a, b, tolerance: .exact).passes, "posição \(fx), \(fy)")
        }
    }

    @Test func cameraTransformMovesAndScalesEverything() throws {
        let tile = TestAtlas.solid(4, white)
        var scene = Scene()
        scene.add(SpriteInstance(position: SIMD2(2, 2), size: SIMD2(4, 4)), SpriteState(texture: 0))
        let moved = try render(scene, textures: [tile], width: 32, height: 32, canvas: CanvasTransform(translation: SIMD2(10, 4), scale: 2))
        #expect(moved[14, 8] == .init(r: 255, g: 255, b: 255, a: 255))      // (2·2+10, 2·2+4)
        #expect(moved[21, 15] == .init(r: 255, g: 255, b: 255, a: 255))     // fim do sprite ampliado
        #expect(moved[22, 8].r == 0 && moved[14, 7].r == 0)
    }

    @Test func rotatedSpriteStaysCenteredWhenRotatingAroundItsCenter() throws {
        let tile = TestAtlas.solid(8, white)
        var scene = Scene()
        var s = SpriteInstance(position: .zero, size: SIMD2(8, 8))
        s.dstRect = SIMD4(-4, -4, 8, 8)               // origem no centro
        s.setTransform(position: SIMD2(16, 16), rotation: .pi / 2)
        scene.add(s, SpriteState(texture: 0))
        let image = try render(scene, textures: [tile], width: 32, height: 32)
        for (x, y) in [(12, 12), (19, 12), (12, 19), (19, 19)] { #expect(image[x, y].r == 255, "canto \(x),\(y)") }
        #expect(image[11, 16].r == 0 && image[20, 16].r == 0)
    }

    @Test func gpuMatchesTheCPUReferenceForARandomScene() throws {
        let tiles = [
            TestAtlas.checker(8, cell: 2, red, blue), TestAtlas.checker(8, cell: 1, white, black),
            TestAtlas.solid(8, .init(r: 30, g: 200, b: 90)),
        ]
        let atlas = TestAtlas(tiles: tiles, tileSize: 8, columns: 3, padding: 0)
        var state: UInt64 = 99
        func next(_ n: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(n))
        }
        var scene = Scene()
        for _ in 0..<80 {
            let scale = Float(1 + next(3))
            var s = SpriteInstance(
                position: SIMD2(Float(next(96)), Float(next(96))), size: SIMD2(8 * scale, 8 * scale),
                src: atlas.srcRect(next(3)), modulation: SIMD4(1, 1, 1, Float(next(4) + 1) / 4))
            if next(5) == 0 { s.srcRect.z = -s.srcRect.z }   // espelha em X
            scene.add(s, SpriteState(texture: 0), layer: Int32(next(2)), z: Int16(next(5) - 2))
        }
        let gpu = try render(scene, textures: [atlas.image], width: 128, height: 128)
        let cpu = reference(scene, textures: [atlas.image], width: 128, height: 128)
        let diff = ImageComparison.compare(gpu, cpu, tolerance: exact)
        #expect(diff.passes, "\(diff)")
    }

    // MARK: - Decisões de formato (ADR 0013)

    @Test func linearFilteringBleedsAcrossAtlasTilesWithoutPaddingAndNotWithIt() throws {
        func rightmostBlue(padding: Int) throws -> UInt8 {
            let atlas = TestAtlas(tiles: [TestAtlas.solid(8, red), TestAtlas.solid(8, blue)], tileSize: 8, columns: 2, padding: padding)
            var scene = Scene()
            scene.add(SpriteInstance(position: SIMD2(2, 2), size: SIMD2(24, 24), src: atlas.srcRect(0)),
                      SpriteState(texture: 0, filter: .linear))
            let image = try render(scene, textures: [atlas.image], width: 32, height: 32)
            return image[2 + 23, 14].b          // última coluna do sprite vermelho
        }
        let withoutPadding = try rightmostBlue(padding: 0)
        let withPadding = try rightmostBlue(padding: 1)
        #expect(withoutPadding > 40, "sem gutter o azul do vizinho vaza: b = \(withoutPadding)")
        #expect(withPadding == 0, "com gutter replicado não vaza: b = \(withPadding)")
    }

    @Test func straightAlphaNeedsTheAlphaBorderFixToAvoidADarkHalo() throws {
        // Disco vermelho sobre transparente com RGB preto, ampliado 3,7× com filtro linear sobre branco.
        let disk = TestAtlas.disk(16, radius: 6, red)
        func minRed(_ texture: RGBAImage, blend: SpriteBlend) throws -> UInt8 {
            var scene = Scene()
            scene.add(SpriteInstance(position: SIMD2(2, 2), size: SIMD2(59.2, 59.2)),
                      SpriteState(texture: 0, blend: blend, filter: .linear))
            let image = try render(scene, textures: [texture], width: 64, height: 64, background: SIMD4(1, 1, 1, 1))
            var minimum: UInt8 = 255
            for y in 0..<64 { for x in 0..<64 { minimum = min(minimum, image[x, y].r) } }
            return minimum
        }
        let raw = try minRed(disk, blend: .mix)
        let fixed = try minRed(AlphaBorder.fixed(disk), blend: .mix)
        let premultiplied = try minRed(AlphaBorder.premultiplied(disk), blend: .premultiplied)
        // Sobre fundo branco e disco vermelho (R = 255 em todo lugar), qualquer R < 255 é contorno escuro.
        #expect(raw < 215, "sem correção há contorno escuro: R mínimo = \(raw)")
        #expect(fixed >= 250, "com fix_alpha_border o contorno some: R mínimo = \(fixed)")
        #expect(premultiplied >= 250, "alfa pré-multiplicado também: R mínimo = \(premultiplied)")
    }

    @Test func premultipliedTextureWithPremultipliedBlendMatchesStraightWithMixOnNearest() throws {
        let tile = TestAtlas.checker(8, cell: 2, .init(r: 200, g: 100, b: 50, a: 128), .init(r: 20, g: 220, b: 90, a: 255))
        func draw(_ texture: RGBAImage, _ blend: SpriteBlend) throws -> RGBAImage {
            var scene = Scene()
            scene.add(SpriteInstance(position: SIMD2(0, 0), size: SIMD2(16, 16)), SpriteState(texture: 0, blend: blend))
            return try render(scene, textures: [texture], width: 16, height: 16, background: SIMD4(0.2, 0.4, 0.6, 1))
        }
        let straight = try draw(tile, .mix)
        let premul = try draw(AlphaBorder.premultiplied(tile), .premultiplied)
        #expect(ImageComparison.compare(straight, premul, tolerance: .init(maxChannelDelta: 1, maxDifferingPixelFraction: 0)).passes)
    }

    @Test func textureTableGivesTheSameImageAsPerStateBatchingInOneDrawCall() throws {
        let textures = [TestAtlas.solid(4, red), TestAtlas.solid(4, blue), TestAtlas.checker(4, cell: 1, white, black)]
        var scene = Scene()
        for i in 0..<9 {
            scene.add(SpriteInstance(position: SIMD2(Float(i * 4), 0), size: SIMD2(4, 4)), SpriteState(texture: i % 3), z: Int16(i % 2))
        }
        func draw(_ options: SpriteRendererOptions) throws -> (RGBAImage, Int) {
            let context = try #require(OffscreenContext())
            let renderer = try SpriteRenderer(context: context, options: options)
            for t in textures { _ = renderer.makeTexture(t) }
            var sorter = SpriteSorter()
            let order = sorter.sortedOrder(layers: scene.layers, z: scene.z)
            var calls = 0
            let frame = try context.render(width: 36, height: 4) { encoder in
                calls = renderer.encode(
                    instances: scene.instances, states: scene.states, order: order, viewport: (36, 4), into: encoder).drawCalls
            }
            return (frame.image!, calls)
        }
        let (perState, perStateCalls) = try draw(SpriteRendererOptions())
        let (table, tableCalls) = try draw(SpriteRendererOptions(textureTable: true))
        #expect(ImageComparison.compare(perState, table, tolerance: .exact).passes)
        #expect(perStateCalls > 1 && tableCalls == 1)
    }

    @Test func solidAndSixVertexVariantsDrawTheSameShape() throws {
        let texture = TestAtlas.solid(4, white)
        func draw(_ options: SpriteRendererOptions) throws -> RGBAImage {
            let context = try #require(OffscreenContext())
            let renderer = try SpriteRenderer(context: context, options: options)
            _ = renderer.makeTexture(texture)
            let instances = [SpriteInstance(position: SIMD2(3, 2), size: SIMD2(10, 9))]
            return try context.render(width: 16, height: 16) { encoder in
                renderer.encode(instances: instances, states: [SpriteState(texture: 0)], order: [0], viewport: (16, 16), into: encoder)
            }.image!
        }
        let indexed = try draw(SpriteRendererOptions())
        #expect(ImageComparison.compare(indexed, try draw(SpriteRendererOptions(topology: .sixVertices)), tolerance: .exact).passes)
        #expect(ImageComparison.compare(indexed, try draw(SpriteRendererOptions(solidFragment: true)), tolerance: .exact).passes)
        // Cobertura completa: nenhum pixel do retângulo 10×9 fica de fora (o defeito do triangle strip deixava um corte em V).
        var covered = 0
        for y in 0..<16 { for x in 0..<16 where indexed[x, y].r == 255 { covered += 1 } }
        #expect(covered == 90)
    }

    @Test func batchedDrawCallsAreOnePerRunOfEqualState() throws {
        let context = try #require(OffscreenContext())
        let renderer = try SpriteRenderer(context: context)
        _ = renderer.makeTexture(TestAtlas.solid(4, red)); _ = renderer.makeTexture(TestAtlas.solid(4, blue))
        let instances = (0..<6).map { SpriteInstance(position: SIMD2(Float($0 * 4), 0), size: SIMD2(4, 4)) }
        let states = [0, 0, 1, 1, 0, 0].map { SpriteState(texture: $0) }
        var stats = SpriteFrameStats()
        _ = try context.render(width: 32, height: 8) { encoder in
            stats = renderer.encode(instances: instances, states: states, order: [0, 1, 2, 3, 4, 5], viewport: (32, 8), into: encoder)
        }
        #expect(stats.drawCalls == 3 && stats.instances == 6 && stats.instanceBytes == 6 * 128)
    }
}
