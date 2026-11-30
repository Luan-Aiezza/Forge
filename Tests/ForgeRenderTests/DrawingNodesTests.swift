// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeMath
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct DrawingNodesTests {
    typealias Pix = RGBAImage.Pixel
    private let red = SIMD4<Float>(1, 0, 0, 1)

    private func render(_ w: inout World, size: Int = 32) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var world = w
        let img = try ctx.render(width: size, height: size) { _ = r.encode(world: &world, viewport: (size, size), into: $0) }.image!
        w = world
        return img
    }

    @Test func line2DDrawsSegmentsWithWidthJoinsAndClosing() throws {
        var w = World()
        var l = Line2D(); l.points = "4 16\n28 16"; l.width = 4; l.color = red
        _ = w.spawn(Transform(), l)
        var img = try render(&w)
        #expect(img[16, 16] == Pix(r: 255, g: 0, b: 0) && img[16, 14] == Pix(r: 255, g: 0, b: 0) && img[16, 12] == Pix(r: 0, g: 0, b: 0) && img[2, 16] == Pix(r: 0, g: 0, b: 0))
        // L: a quina é coberta pela junção
        var w2 = World()
        var corner = Line2D(); corner.points = "6 6\n26 6\n26 26"; corner.width = 4; corner.color = red
        _ = w2.spawn(Transform(), corner)
        img = try render(&w2)
        #expect(img[27, 5] == Pix(r: 255, g: 0, b: 0), "o canto externo da junção não deixa fresta")
        // fechado: o lado que fecha o quadrado aparece
        var w3 = World()
        var sq = Line2D(); sq.points = "6 6\n26 6\n26 26\n6 26"; sq.width = 2; sq.color = red; sq.closed = true
        _ = w3.spawn(Transform(), sq)
        img = try render(&w3)
        #expect(img[6, 16] == Pix(r: 255, g: 0, b: 0) && img[16, 16] == Pix(r: 0, g: 0, b: 0))
        // a transformação da entidade vale
        var w4 = World()
        _ = w4.spawn(Transform(position: SIMD2(0, 10)), l)
        img = try render(&w4)
        #expect(img[16, 26] == Pix(r: 255, g: 0, b: 0) && img[16, 16] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func polygon2DFillsTrianglesAndConcaveShapes() throws {
        var w = World()
        var tri = Polygon2D(); tri.points = "4 4\n28 4\n4 28"; tri.color = red
        _ = w.spawn(Transform(), tri)
        var img = try render(&w)
        #expect(img[8, 8] == Pix(r: 255, g: 0, b: 0) && img[14, 14] == Pix(r: 255, g: 0, b: 0), "dentro do triângulo")
        #expect(img[24, 24] == Pix(r: 0, g: 0, b: 0) && img[2, 2] == Pix(r: 0, g: 0, b: 0), "fora (depois da hipotenusa)")
        // L côncavo: o recorte (canto) fica vazio
        var w2 = World()
        var ell = Polygon2D(); ell.points = "4 4\n28 4\n28 12\n12 12\n12 28\n4 28"; ell.color = red
        _ = w2.spawn(Transform(), ell)
        img = try render(&w2)
        #expect(img[8, 20] == Pix(r: 255, g: 0, b: 0) && img[20, 8] == Pix(r: 255, g: 0, b: 0) && img[20, 20] == Pix(r: 0, g: 0, b: 0), "o miolo do L é vazio")
        // ambos os sentidos de pontos, e polígono inválido não desenha nem quebra
        var w3 = World()
        var cw = tri; cw.points = "4 28\n28 4\n4 4"
        _ = w3.spawn(Transform(), cw)
        #expect(try render(&w3)[8, 8] == Pix(r: 255, g: 0, b: 0))
        var w4 = World()
        var bad = tri; bad.points = "1 2\n3 4"
        _ = w4.spawn(Transform(), bad); _ = w4.spawn(Transform(), { var p = tri; p.points = "lixo"; return p }())
        #expect(try render(&w4)[16, 16] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func canvasLayerIgnoresTheCameraAndDrawsOnTop() throws {
        var w = World()
        var cam = Camera(); cam.current = true
        _ = w.spawn(Transform(position: SIMD2(500, 500)), cam)                       // câmera longe da origem
        var hud = Sprite(); hud.texture = AssetRef(path: "builtin:white"); hud.size = SIMD2(8, 8); hud.tint = red; hud.layer = 0
        let layer = w.spawn(Transform(), CanvasLayer())
        let child = w.spawn(Transform(position: SIMD2(10, 10)), hud)
        w.setParent(child, to: layer)
        var world = Sprite(); world.texture = AssetRef(path: "builtin:white"); world.size = SIMD2(40, 40); world.tint = SIMD4(0, 1, 0, 1); world.layer = 5
        _ = w.spawn(Transform(position: SIMD2(500, 500)), world)                      // tapa a tela inteira por baixo, na camada 5
        let img = try render(&w)
        #expect(img[10, 10] == Pix(r: 255, g: 0, b: 0), "o HUD fica em (10, 10) da tela, mesmo com a câmera em (500, 500)")
        #expect(img[26, 26] == Pix(r: 0, g: 255, b: 0), "e o mundo continua sendo visto pela câmera, abaixo do HUD (camada 1000 > 5)")
    }

    @Test func visibilityNotifierTracksTheScreen() throws {
        var w = World()
        let near = w.spawn(Transform(position: SIMD2(16, 16)), VisibilityNotifier())
        let far = w.spawn(Transform(position: SIMD2(500, 16)), VisibilityNotifier())
        var rot = VisibilityNotifier(); rot.rect = SIMD2(100, 4)
        let edge = w.spawn(Transform(position: SIMD2(-60, 16)), rot)               // metade da caixa entra pela esquerda (−110…−10: fora)
        _ = try render(&w)
        #expect(w.get(VisibilityNotifier.self, for: near)!.onScreen && !w.get(VisibilityNotifier.self, for: far)!.onScreen && !w.get(VisibilityNotifier.self, for: edge)!.onScreen)
        w.insert(Transform(position: SIMD2(-40, 16)), to: edge)                      // agora −90…10: toca a tela
        _ = try render(&w)
        #expect(w.get(VisibilityNotifier.self, for: edge)!.onScreen)
        w.insert(Transform(position: SIMD2(16, 16)), to: far)
        _ = try render(&w)
        #expect(w.get(VisibilityNotifier.self, for: far)!.onScreen, "voltou")
    }
}
