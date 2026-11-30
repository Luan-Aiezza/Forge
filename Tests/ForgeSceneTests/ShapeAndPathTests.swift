// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeMath
@testable import ForgeScene

@Suite struct PointListTests {
    @Test func parsesBothSeparatorsAndRoundTrips() throws {
        let a = try #require(PointList(text: "0 0\n10 0\n10.5 -3"))
        let b = try #require(PointList(text: "0,0; 10,0 ; 10.5,-3\n\n"))
        #expect(a == b && a.count == 3 && a.text == "0 0\n10 0\n10.5 -3" && PointList(text: a.text) == a)
        for bad in ["1", "1 2 3", "a b", "1 nan", "1 inf", "1,2;3"] { #expect(PointList(text: bad) == nil, "\(bad)") }
        #expect(PointList(text: "")?.count == 0)
    }

    @Test func lengthAndSampling() throws {
        let l = try #require(PointList(text: "0 0\n10 0\n10 10"))
        #expect(l.length() == 20 && l.length(closed: true) == 20 + (SIMD2<Float>(0, 0) - SIMD2(10, 10)).length)
        let mid = try #require(l.sample(at: 15))
        #expect(mid.point == SIMD2(10, 5) && mid.tangent == SIMD2(0, 1) && mid.segment == 1)
        #expect(l.sample(at: -5)?.point == SIMD2(0, 0) && l.sample(at: 99)?.point == SIMD2(10, 10), "sem laço: limitado às pontas")
        #expect(l.sample(at: 25, loop: true)?.point == SIMD2(5, 0) && l.sample(at: -5, loop: true)?.point == SIMD2(10, 5), "com laço: dá a volta")
        let closed = try #require(l.sample(at: 25, closed: true))
        #expect(closed.segment == 2, "no fecho, o último segmento volta ao início")
        #expect(PointList().sample(at: 3) == nil && PointList([SIMD2(4, 4)]).sample(at: 3)?.point == SIMD2(4, 4))
    }
}

@Suite struct PathSystemTests {
    @Test func followerWalksThePathWithRotationInWorldSpace() throws {
        var w = World()
        var gp = GamePath(); gp.points = "0 0\n100 0\n100 100"
        let pathEntity = w.spawn(Transform(position: SIMD2(10, 20)), gp)
        var f = PathFollower(); f.path = pathEntity; f.speed = 50; f.loop = false
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        PathSystem.update(&w, dt: 1)                                    // 50 px: no meio do 1º segmento
        #expect(w.get(Transform.self, for: e)!.position == SIMD2(60, 20) && abs(w.get(Transform.self, for: e)!.rotation) < 1e-5)
        PathSystem.update(&w, dt: 2)                                    // 150 px: dobrou para baixo (segmento 2, +50)
        let t = w.get(Transform.self, for: e)!
        #expect(t.position == SIMD2(110, 70) && abs(t.rotation - .pi / 2) < 1e-5, "desce: rotação de +90° (Y para baixo)")
        PathSystem.update(&w, dt: 10)
        #expect(w.get(Transform.self, for: e)!.position == SIMD2(110, 120) && w.get(PathFollower.self, for: e)!.progress == 200, "sem laço: para na ponta")
    }

    @Test func loopingClosedPathsAndMissingPaths() throws {
        var w = World()
        var gp = GamePath(); gp.points = "0 0\n10 0\n10 10\n0 10"; gp.closed = true
        let p = w.spawn(Transform(), gp)
        var f = PathFollower(); f.path = p; f.speed = 10; f.rotates = false
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        for _ in 0..<5 { PathSystem.update(&w, dt: 1) }                 // 50 px num caminho de 40: dá a volta
        #expect(w.get(PathFollower.self, for: e)!.progress == 10 && w.get(Transform.self, for: e)!.position == SIMD2(10, 0))
        var orphan = PathFollower(); orphan.path = nil
        let o = w.spawn(Transform(position: SIMD2(5, 5)), orphan)
        w.destroy(p)
        PathSystem.update(&w, dt: 1)
        #expect(w.get(Transform.self, for: o)!.position == SIMD2(5, 5) && w.get(Transform.self, for: e)!.position == SIMD2(10, 0), "sem caminho vivo: não mexe")
    }
}
