// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeMath
@testable import ForgeScene

@Suite struct RemoteTransformTests {
    @Test func targetFollowsTheGlobalTransformInItsOwnParentSpace() throws {
        var w = World()
        let holder = w.spawn(Transform(position: SIMD2(100, 50), rotation: 0))
        var r = RemoteTransform()
        let source = w.spawn(Transform(position: SIMD2(10, 0)), r)
        w.setParent(source, to: holder)
        let shifted = w.spawn(Transform(position: SIMD2(1000, 1000)))   // pai do alvo, em outro lugar
        let target = w.spawn(Transform())
        w.setParent(target, to: shifted)
        r.target = target
        w.insert(r, to: source)
        TransformSystem.propagate(&w)
        RemoteTransformSystem.update(&w)
        #expect(w.get(Transform.self, for: target)?.position == SIMD2<Float>(110 - 1000, 50 - 1000), "posição global (110, 50) em espaço local do pai")
        TransformSystem.propagate(&w)
        #expect(w.get(GlobalTransform.self, for: target)?.matrix.origin == SIMD2(110, 50))
    }

    @Test func eachFlagCanBeTurnedOff() throws {
        var w = World()
        var r = RemoteTransform(); r.updatePosition = false; r.updateScale = false
        let target = w.spawn(Transform(position: SIMD2(5, 5), scale: SIMD2(2, 2)))
        let source = w.spawn(Transform(position: SIMD2(100, 100), rotation: 0.5, scale: SIMD2(3, 3)))
        r.target = target
        w.insert(r, to: source)
        TransformSystem.propagate(&w)
        RemoteTransformSystem.update(&w)
        let t = try #require(w.get(Transform.self, for: target))
        #expect(t.position == SIMD2(5, 5) && t.scale == SIMD2(2, 2) && abs(t.rotation - 0.5) < 1e-5)
    }
}

@Suite struct CameraAndLayoutTests {
    @Test func smoothingChasesTheTargetAndLimitsClampTheView() throws {
        var w = World()
        var cam = Camera(); cam.current = true; cam.smoothing = 5
        let e = w.spawn(Transform(position: SIMD2(0, 0)), cam)
        TransformSystem.propagate(&w)
        CameraSystem.update(&w, dt: 1.0 / 60)
        #expect(w.get(Camera.self, for: e)?.smoothed == SIMD2(0, 0))
        w.insert(Transform(position: SIMD2(100, 0)), to: e)
        TransformSystem.propagate(&w)
        CameraSystem.update(&w, dt: 1.0 / 60)
        let first = try #require(w.get(Camera.self, for: e)).smoothed.x
        #expect(first > 0 && first < 100, "anda uma fração do caminho (\(first))")
        for _ in 0..<600 { CameraSystem.update(&w, dt: 1.0 / 60) }
        #expect(abs(try #require(w.get(Camera.self, for: e)).smoothed.x - 100) < 0.5)
        // limites: vista 200×100 dentro de [0, 400] × [0, 300]
        var c = Camera(); c.limitEnabled = true; c.limitLeft = 0; c.limitTop = 0; c.limitRight = 400; c.limitBottom = 300
        #expect(CameraSystem.center(of: c, position: SIMD2(-50, 500), viewport: SIMD2(200, 100)) == SIMD2(100, 250))
        #expect(CameraSystem.center(of: c, position: SIMD2(200, 150), viewport: SIMD2(200, 100)) == SIMD2(200, 150))
        c.limitRight = 150   // área menor que a vista: centraliza
        #expect(CameraSystem.center(of: c, position: SIMD2(0, 150), viewport: SIMD2(200, 100)).x == 75)
        c.zoom = 2   // com zoom 2 a vista cobre metade do mundo
        c.limitRight = 400
        #expect(CameraSystem.center(of: c, position: SIMD2(0, 150), viewport: SIMD2(200, 100)).x == 50)
    }

    @Test func centerAndFlowContainers() throws {
        var w = World()
        func button(_ s: SIMD2<Float>) -> Entity { var b = UIButton(); b.size = s; return w.spawn(Transform(), b) }
        var c = UIContainer(); c.layout = .center
        let center = w.spawn(Transform(), c)
        let big = button(SIMD2(100, 40)), small = button(SIMD2(20, 20))
        w.setParent(big, to: center); w.setParent(small, to: center)
        var f = UIContainer(); f.layout = .flow; f.wrapWidth = 100; f.separation = 10
        let flow = w.spawn(Transform(), f)
        let items = [button(SIMD2(40, 20)), button(SIMD2(40, 20)), button(SIMD2(40, 30))]
        for i in items { w.setParent(i, to: flow) }
        UISystem.layout(&w)
        #expect(w.get(Transform.self, for: small)?.position == SIMD2(50, 20) && w.get(UIContainer.self, for: center)?.size == SIMD2(100, 40))
        #expect(w.get(Transform.self, for: items[0])?.position == SIMD2(20, 10))
        #expect(w.get(Transform.self, for: items[1])?.position == SIMD2(70, 10), "40 + 10 + 40 = 90 ≤ 100: cabe na 1ª linha")
        #expect(w.get(Transform.self, for: items[2])?.position == SIMD2<Float>(20, 20 + 10 + 15), "o terceiro quebra para a linha de baixo")
        #expect(w.get(UIContainer.self, for: flow)?.size == SIMD2(90, 60))
    }
}
