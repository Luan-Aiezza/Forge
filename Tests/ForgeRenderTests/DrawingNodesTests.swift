// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeMath
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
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
        // L shape: the corner is covered by the join
        var w2 = World()
        var corner = Line2D(); corner.points = "6 6\n26 6\n26 26"; corner.width = 4; corner.color = red
        _ = w2.spawn(Transform(), corner)
        img = try render(&w2)
        #expect(img[27, 5] == Pix(r: 255, g: 0, b: 0), "the outer corner of the join leaves no gap")
        // closed: the side that closes the square shows
        var w3 = World()
        var sq = Line2D(); sq.points = "6 6\n26 6\n26 26\n6 26"; sq.width = 2; sq.color = red; sq.closed = true
        _ = w3.spawn(Transform(), sq)
        img = try render(&w3)
        #expect(img[6, 16] == Pix(r: 255, g: 0, b: 0) && img[16, 16] == Pix(r: 0, g: 0, b: 0))
        // the entity's transform applies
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
        #expect(img[8, 8] == Pix(r: 255, g: 0, b: 0) && img[14, 14] == Pix(r: 255, g: 0, b: 0), "inside the triangle")
        #expect(img[24, 24] == Pix(r: 0, g: 0, b: 0) && img[2, 2] == Pix(r: 0, g: 0, b: 0), "outside (past the hypotenuse)")
        // concave L: the notch (corner) stays empty
        var w2 = World()
        var ell = Polygon2D(); ell.points = "4 4\n28 4\n28 12\n12 12\n12 28\n4 28"; ell.color = red
        _ = w2.spawn(Transform(), ell)
        img = try render(&w2)
        #expect(img[8, 20] == Pix(r: 255, g: 0, b: 0) && img[20, 8] == Pix(r: 255, g: 0, b: 0) && img[20, 20] == Pix(r: 0, g: 0, b: 0), "the L's notch is empty")
        // both point orders; an invalid polygon neither draws nor crashes
        var w3 = World()
        var cw = tri; cw.points = "4 28\n28 4\n4 4"
        _ = w3.spawn(Transform(), cw)
        #expect(try render(&w3)[8, 8] == Pix(r: 255, g: 0, b: 0))
        var w4 = World()
        var bad = tri; bad.points = "1 2\n3 4"
        _ = w4.spawn(Transform(), bad); _ = w4.spawn(Transform(), { var p = tri; p.points = "junk"; return p }())
        #expect(try render(&w4)[16, 16] == Pix(r: 0, g: 0, b: 0))
    }

    @Test func canvasLayerIgnoresTheCameraAndDrawsOnTop() throws {
        var w = World()
        var cam = Camera(); cam.current = true
        _ = w.spawn(Transform(position: SIMD2(500, 500)), cam)                       // camera far from the origin
        var hud = Sprite(); hud.texture = AssetRef(path: "builtin:white"); hud.size = SIMD2(8, 8); hud.tint = red; hud.layer = 0
        let layer = w.spawn(Transform(), CanvasLayer())
        let child = w.spawn(Transform(position: SIMD2(10, 10)), hud)
        w.setParent(child, to: layer)
        var world = Sprite(); world.texture = AssetRef(path: "builtin:white"); world.size = SIMD2(40, 40); world.tint = SIMD4(0, 1, 0, 1); world.layer = 5
        _ = w.spawn(Transform(position: SIMD2(500, 500)), world)                      // covers the whole screen from below, on layer 5
        let img = try render(&w)
        #expect(img[10, 10] == Pix(r: 255, g: 0, b: 0), "the HUD sits at (10, 10) on screen, even with the camera at (500, 500)")
        #expect(img[26, 26] == Pix(r: 0, g: 255, b: 0), "and the world is still seen through the camera, below the HUD (layer 1000 > 5)")
    }

    @Test func visibilityNotifierTracksTheScreen() throws {
        var w = World()
        let near = w.spawn(Transform(position: SIMD2(16, 16)), VisibilityNotifier())
        let far = w.spawn(Transform(position: SIMD2(500, 16)), VisibilityNotifier())
        var rot = VisibilityNotifier(); rot.rect = SIMD2(100, 4)
        let edge = w.spawn(Transform(position: SIMD2(-60, 16)), rot)               // half the box enters from the left (-110...-10: outside)
        _ = try render(&w)
        #expect(w.get(VisibilityNotifier.self, for: near)!.onScreen && !w.get(VisibilityNotifier.self, for: far)!.onScreen && !w.get(VisibilityNotifier.self, for: edge)!.onScreen)
        w.insert(Transform(position: SIMD2(-40, 16)), to: edge)                      // now -90...10: touches the screen
        _ = try render(&w)
        #expect(w.get(VisibilityNotifier.self, for: edge)!.onScreen)
        w.insert(Transform(position: SIMD2(16, 16)), to: far)
        _ = try render(&w)
        #expect(w.get(VisibilityNotifier.self, for: far)!.onScreen, "came back")
    }
}
