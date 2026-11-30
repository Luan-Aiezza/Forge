// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeMath

private struct RNG {
    var s: UInt64
    mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s }
    mutating func float(_ lo: Float = -1, _ hi: Float = 1) -> Float { lo + Float(next() % 1_000_001) / 1_000_000 * (hi - lo) }
}

@Suite struct ScalarTests {
    @Test func angleDifferenceAndWrapMatchReferenceValues() {
        let pi = Float.pi
        #expect(FMath.isEqualApprox(FMath.angleDifference(0, 1.5 * pi), -0.5 * pi, tolerance: 1e-5))
        #expect(FMath.isEqualApprox(FMath.angleDifference(0.1, 0.1 + 2 * pi), 0, tolerance: 1e-5))
        #expect(FMath.isEqualApprox(FMath.angleDifference(3, -3), 2 * pi - 6, tolerance: 1e-5))
        #expect(FMath.wrap(5, 0, 3) == 2 && FMath.wrap(-1, 0, 3) == 2 && FMath.wrap(3, 0, 3) == 0)
        #expect(FMath.wrap(-1, 0, 3) == 2 && FMath.wrap(7, 2, 5) == 4 && FMath.wrap(9, 5, 5) == 5)
        #expect(FMath.isEqualApprox(FMath.wrap(-0.5, 0, 1), 0.5))
        #expect(FMath.smoothstep(0, 1, 0.5) == 0.5 && FMath.smoothstep(0, 1, -3) == 0 && FMath.smoothstep(0, 1, 9) == 1)
        #expect(FMath.smoothstep(2, 2, 1) == 0 && FMath.smoothstep(2, 2, 3) == 1)
        #expect(FMath.remap(5, 0, 10, 100, 200) == 150 && FMath.inverseLerp(10, 20, 15) == 0.5)
        #expect(FMath.moveToward(0, 10, 3) == 3 && FMath.moveToward(9, 10, 3) == 10 && FMath.moveToward(0, -10, 3) == -3)
        #expect(FMath.isEqualApprox(FMath.rotateToward(0, 1, 0.25), 0.25) && FMath.rotateToward(0, 1, 5) == 1)
        #expect(FMath.snapped(7, step: 5) == 5 && FMath.snapped(7.6, step: 5) == 10 && FMath.snapped(3, step: 0) == 3)
        #expect(FMath.isEqualApprox(FMath.dbToLinear(FMath.linearToDb(0.25)), 0.25))
        #expect(FMath.isEqualApprox(1e6, 1e6 + 5) && !FMath.isEqualApprox(0, 0.001))   // relative tolerance with a floor
        #expect(FMath.wrap(-4 as Int, 0, 3) == 2 && FMath.wrap(3 as Int, 0, 3) == 0 && FMath.wrap(-1 as Int, 0, 3) == 2)
    }

    @Test func vectorBasics() {
        let a = Vector2(3, 4)
        #expect(a.length == 5 && a.normalized.isEqualApprox(Vector2(0.6, 0.8)) && Vector2.zero.normalized == .zero)
        #expect(Vector2(1, 0).rotated(.pi / 2).isEqualApprox(Vector2(0, 1)))
        #expect(Vector2(1, 0).cross(Vector2(0, 1)) == 1 && abs(Vector2(1, 0).angle(to: Vector2(0, 1)) - .pi / 2) < 1e-6)
        #expect(Vector2(1, -1).reflected(Vector2(0, 1)).isEqualApprox(Vector2(-1, -1)))   // 2*n*(n*v) - v
        #expect(Vector2(2, -3).slide(Vector2(0, 1)).isEqualApprox(Vector2(2, 0)))
        #expect(Vector2(10, 0).moveToward(Vector2(0, 0), 4) == Vector2(6, 0) && Vector2(1, 1).moveToward(Vector2(2, 1), 5) == Vector2(2, 1))
        #expect(Vector2(3, 4).limitLength(2).isEqualApprox(Vector2(1.2, 1.6)))
    }
}

@Suite struct RectTests {
    @Test func containsIntersectsMerge() {
        let r = Rect2(x: 0, y: 0, width: 10, height: 10)
        #expect(r.contains(Vector2(0, 0)) && r.contains(Vector2(9.99, 9.99)) && !r.contains(Vector2(10, 5)), "end is exclusive")
        #expect(r.intersects(Rect2(x: 5, y: 5, width: 10, height: 10)) && !r.intersects(Rect2(x: 10, y: 0, width: 5, height: 5)))
        #expect(r.intersects(Rect2(x: 10, y: 0, width: 5, height: 5), includeBorders: true))
        #expect(r.intersection(Rect2(x: 5, y: 5, width: 10, height: 10)) == Rect2(x: 5, y: 5, width: 5, height: 5))
        #expect(r.intersection(Rect2(x: 20, y: 20, width: 1, height: 1)) == Rect2())
        #expect(r.merged(Rect2(x: -5, y: 5, width: 2, height: 2)) == Rect2(x: -5, y: 0, width: 15, height: 10))
        #expect(r.expanded(by: 2) == Rect2(x: -2, y: -2, width: 14, height: 14) && r.center == Vector2(5, 5) && r.area == 100)
        #expect(Rect2(x: 10, y: 10, width: -10, height: -10).absolute == r)
    }
}

@Suite struct Transform2DTests {
    @Test func rotationTranslationAndComposition() {
        let t = Transform2D(rotation: .pi / 2, position: Vector2(10, 0))
        #expect(t.xform(Vector2(1, 0)).isEqualApprox(Vector2(10, 1)))
        #expect(t.basisXform(Vector2(1, 0)).isEqualApprox(Vector2(0, 1)))
        let s = Transform2D().scaled(Vector2(2, 3))
        // (t * s) applies s first
        #expect((t * s).xform(Vector2(1, 1)).isEqualApprox(t.xform(s.xform(Vector2(1, 1)))))
        #expect((s * t).xform(Vector2(1, 1)).isEqualApprox(s.xform(t.xform(Vector2(1, 1)))))
        #expect(abs(abs(t.rotated(.pi / 2).rotation) - .pi) < 1e-5, "90 deg + 90 deg = +/-180 deg")
    }

    @Test func inversesAndDecompositionOverRandomTransforms() {
        var rng = RNG(s: 99)
        for _ in 0..<1000 {
            let t = Transform2D(rotation: rng.float(-3, 3), scale: Vector2(rng.float(0.2, 4) * (rng.next() % 2 == 0 ? 1 : -1), rng.float(0.2, 4)),
                                skew: rng.float(-0.5, 0.5), position: Vector2(rng.float(-100, 100), rng.float(-100, 100)))
            let p = Vector2(rng.float(-50, 50), rng.float(-50, 50))
            let back = t.affineInverse.xform(t.xform(p))
            #expect(abs(back.x - p.x) < 1e-3 && abs(back.y - p.y) < 1e-3, "affine")
            let id = t.affineInverse * t
            #expect(id.x.isEqualApprox(Vector2(1, 0), tolerance: 1e-3) && id.y.isEqualApprox(Vector2(0, 1), tolerance: 1e-3) && id.origin.isEqualApprox(.zero, tolerance: 1e-2), "M⁻¹·M = I")
            // rotation and scale recompose (no skew)
            let r = Transform2D(rotation: t.rotation, scale: t.scale, skew: t.skew, position: t.origin)
            #expect(abs(r.x.x - t.x.x) < 1e-3 && abs(r.y.y - t.y.y) < 1e-3, "decomposition")
        }
        let rot = Transform2D(rotation: 0.7, position: Vector2(3, 4))
        #expect(rot.inverse.isEqualApprox(rot.affineInverse))
    }

    @Test func scaleSignAndRect() {
        let flip = Transform2D().scaled(Vector2(1, -1))
        #expect(flip.scale == Vector2(1, -1) && flip.determinant == -1)
        let r = Transform2D(rotation: .pi / 2).xform(Rect2(x: 0, y: 0, width: 4, height: 2))
        #expect(abs(r.size.x - 2) < 1e-5 && abs(r.size.y - 4) < 1e-5)
    }

    @Test func interpolationTakesTheShortestRotationPath() {
        let a = Transform2D(rotation: 3, position: .zero), b = Transform2D(rotation: -3, position: Vector2(10, 0))
        let mid = a.interpolated(with: b, 0.5)
        #expect(abs(abs(mid.rotation) - .pi) < 0.01, "passes through pi, not through 0")
        #expect(mid.origin.isEqualApprox(Vector2(5, 0)))
    }
}

private extension SIMD2 where Scalar == Float {
    func isEqualApprox(_ o: Vector2, tolerance: Float) -> Bool { abs(x - o.x) < tolerance && abs(y - o.y) < tolerance }
}

@Suite struct ColorTests {
    @Test func hsvHexAndSRGB() {
        #expect(Color(h: 0, s: 1, v: 1) == Color(r: 1, g: 0, b: 0))
        #expect(Color(h: 1.0 / 3, s: 1, v: 1).isEqualApprox(Color(r: 0, g: 1, b: 0)) && Color(h: 2.0 / 3, s: 1, v: 1).isEqualApprox(Color(r: 0, g: 0, b: 1)))
        var rng = RNG(s: 5)
        for _ in 0..<2000 {
            let c = Color(r: rng.float(0, 1), g: rng.float(0, 1), b: rng.float(0, 1), a: rng.float(0, 1))
            let h = Color(h: c.h, s: c.s, v: c.v, a: c.a)
            #expect(abs(h.r - c.r) < 1e-4 && abs(h.g - c.g) < 1e-4 && abs(h.b - c.b) < 1e-4, "HSV round trip")
            let s = c.srgbToLinear.linearToSRGB
            #expect(abs(s.r - c.r) < 1e-4 && abs(s.b - c.b) < 1e-4, "sRGB round trip")
        }
        #expect(Color(hex: "#ff8000")?.toHex() == "ff8000ff" && Color(hex: "f80")?.toHex(includeAlpha: false) == "ff8800")
        #expect(Color(hex: "#11223344")?.a == Float(0x44) / 255 && Color(hex: "xyz") == nil && Color(hex: "#12345") == nil)
        #expect(Color(r: 0.5, g: 0.5, b: 0.5).srgbToLinear.r < 0.25)
    }
}

@Suite struct TriangulateTests {
    private func polygonArea(_ c: [Vector2]) -> Float { abs(Triangulate.area(c)) }
    private func trianglesArea(_ c: [Vector2], _ idx: [Int]) -> Float {
        stride(from: 0, to: idx.count, by: 3).reduce(0) { $0 + abs(Triangulate.area([c[idx[$1]], c[idx[$1 + 1]], c[idx[$1 + 2]]])) }
    }

    @Test func squareAndConcaveShapes() throws {
        let sq = [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]
        #expect(try #require(Triangulate.triangulate(sq)).count == 6)
        let l = [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(2, 2), Vector2(2, 6), Vector2(0, 6)]
        let idx = try #require(Triangulate.triangulate(l))
        #expect(idx.count == 12 && abs(trianglesArea(l, idx) - polygonArea(l)) < 1e-3)
        #expect(Triangulate.triangulate([Vector2(0, 0), Vector2(1, 1)]) == nil)
        // clockwise also works
        let cw = Array(sq.reversed())
        #expect(try #require(Triangulate.triangulate(cw)).count == 6)
    }

    @Test func randomStarPolygonsCoverTheirAreaExactly() throws {
        var rng = RNG(s: 1234)
        for _ in 0..<300 {
            let n = 5 + Int(rng.next() % 40)
            let poly: [Vector2] = (0..<n).map { i in
                let a = Float(i) / Float(n) * 2 * .pi, r = rng.float(2, 10)
                return Vector2(cosf(a) * r, sinf(a) * r)
            }
            let idx = try #require(Triangulate.triangulate(poly))
            #expect(idx.count == (n - 2) * 3)
            #expect(abs(trianglesArea(poly, idx) - polygonArea(poly)) < 1e-2 * polygonArea(poly))
        }
    }

    @Test func degenerateAndNonSimpleInputsNeverCrash() {
        var rng = RNG(s: 77)
        for _ in 0..<500 {
            let n = 3 + Int(rng.next() % 12)
            let poly = (0..<n).map { _ in Vector2(rng.float(-5, 5).rounded(), rng.float(-5, 5).rounded()) }   // repeated and collinear points
            _ = Triangulate.triangulate(poly)
        }
        _ = Triangulate.triangulate([Vector2(0, 0), Vector2(1, 0), Vector2(2, 0)])   // collinear: with or without triangles, but must not hang
    }
}

@Suite struct ViewportTests {
    private func compute(_ mode: StretchPolicy.Mode, _ aspect: StretchPolicy.Aspect, base: Vector2, window: Vector2,
                         scale: StretchPolicy.Scale = .fractional, factor: Float = 1) -> StretchPolicy.Result {
        StretchPolicy(mode: mode, aspect: aspect, scale: scale, baseSize: base, scaleFactor: factor).compute(windowSize: window)
    }

    @Test func disabledModeMatchesTheWindow() {
        let r = compute(.disabled, .keep, base: Vector2(1280, 720), window: Vector2(800, 600))
        #expect(r.viewportSize == Vector2(800, 600) && r.logicalSize == Vector2(800, 600) && r.windowTransform == .identity)
    }

    /// Values computed by hand following the reference formulas.
    @Test func keepAspectAddsBlackBars() {
        // base 1280x720 (16:9) in a 1920x1200 window (16:10): bars on top and bottom
        let r = compute(.canvasItems, .keep, base: Vector2(1280, 720), window: Vector2(1920, 1200))
        #expect(r.screenRect == Rect2(x: 0, y: 60, width: 1920, height: 1080))
        #expect(r.logicalSize == Vector2(1280, 720))
        // wider window (21:9): bars on the sides
        let w = compute(.canvasItems, .keep, base: Vector2(1280, 720), window: Vector2(2560, 1080))
        #expect(w.screenRect == Rect2(x: 320, y: 0, width: 1920, height: 1080) && w.logicalSize == Vector2(1280, 720))
        // same aspect: no bars
        #expect(compute(.canvasItems, .keep, base: Vector2(1280, 720), window: Vector2(640, 360)).screenRect == Rect2(x: 0, y: 0, width: 640, height: 360))
    }

    @Test func expandAndKeepWidthHeightChangeTheLogicalSize() {
        let expand = compute(.canvasItems, .expand, base: Vector2(1280, 720), window: Vector2(2560, 1080))
        #expect(expand.logicalSize == Vector2(1706, 720) && expand.screenRect == Rect2(x: 0, y: 0, width: 2560, height: 1080))
        let keepWidth = compute(.canvasItems, .keepWidth, base: Vector2(1280, 720), window: Vector2(1000, 1000))
        #expect(keepWidth.logicalSize == Vector2(1280, 1280))
        let keepHeight = compute(.canvasItems, .keepHeight, base: Vector2(1280, 720), window: Vector2(2560, 1080))
        #expect(keepHeight.logicalSize == Vector2(1706, 720))
        let ignore = compute(.canvasItems, .ignore, base: Vector2(1280, 720), window: Vector2(1000, 1000))
        #expect(ignore.logicalSize == Vector2(1280, 720) && ignore.screenRect == Rect2(x: 0, y: 0, width: 1000, height: 1000))
    }

    @Test func integerScalingPicksTheLargestWholeFactor() {
        // base 320x180 in 1000x700: the largest whole factor that fits is 3 -> 960x540, centered
        let r = compute(.viewport, .keep, base: Vector2(320, 180), window: Vector2(1000, 700), scale: .integer)
        #expect(r.screenRect == Rect2(x: 20, y: 80, width: 960, height: 540))
        #expect(r.viewportSize == Vector2(320, 180) && r.logicalSize == Vector2(320, 180))
        // window smaller than the base: minimum factor 1
        #expect(compute(.viewport, .keep, base: Vector2(320, 180), window: Vector2(200, 100), scale: .integer).screenRect.size == Vector2(320, 180))
    }

    @Test func viewportModeMapsWindowPixelsToGamePixels() {
        let r = compute(.viewport, .keep, base: Vector2(320, 180), window: Vector2(1280, 720))
        // window pixel (640, 360) is the game center (160, 90)
        #expect(r.windowTransform.affineInverse.xform(Vector2(640, 360)).isEqualApprox(Vector2(160, 90)))
        let bars = compute(.viewport, .keep, base: Vector2(320, 180), window: Vector2(1000, 1000))
        #expect(bars.windowTransform.affineInverse.xform(Vector2(500, 500)).isEqualApprox(Vector2(160, 90)))
        let scaled = compute(.canvasItems, .keep, base: Vector2(1280, 720), window: Vector2(1280, 720), factor: 2)
        #expect(scaled.logicalSize == Vector2(640, 360), "scale factor 2 shows half the world")
    }

    @Test func cameraMapsCenterZoomAndRotation() {
        let cam = Camera2DView(center: Vector2(100, 50), zoom: Vector2(2, 2), rotation: 0, viewportSize: Vector2(800, 600))
        #expect(cam.worldToScreen.xform(Vector2(100, 50)).isEqualApprox(Vector2(400, 300)), "the center lands in the middle of the screen")
        #expect(cam.worldToScreen.xform(Vector2(110, 50)).isEqualApprox(Vector2(420, 300)), "zoom 2: 10 world px = 20 screen px")
        #expect(cam.screenToWorld.xform(Vector2(0, 0)).isEqualApprox(Vector2(-100, -100)))
        #expect(cam.visibleWorldRect == Rect2(x: -100, y: -100, width: 400, height: 300))
        var rotated = cam; rotated.rotation = .pi / 2; rotated.zoom = Vector2(1, 1)
        let p = Vector2(137, -21)
        #expect(rotated.screenToWorld.xform(rotated.worldToScreen.xform(p)).isEqualApprox(p))
        #expect(abs(rotated.visibleWorldRect.size.x - 600) < 1e-3 && abs(rotated.visibleWorldRect.size.y - 800) < 1e-3, "rotating 90 deg swaps visible width and height")
    }
}
