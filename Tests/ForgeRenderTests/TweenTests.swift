// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeMath
import ForgeScene
@testable import ForgeRender

@Suite struct TweenTests {
    private let registry = ComponentRegistry.standard()

    @Test func interpolatesWithDelayAndEndsExactlyOnTarget() throws {
        var w = World()
        let e = w.spawn(Transform(position: SIMD2(0, 0)))
        let tw = TweenSystem()
        let id = tw.start(e, path: "transform.position", to: .vec2(SIMD2(100, 50)), duration: 1, delay: 0.5, ease: .linear)
        #expect(id != nil && tw.count == 1)
        tw.update(&w, dt: 0.4, registry: registry)
        #expect(w.get(Transform.self, for: e)?.position == SIMD2(0, 0), "still in the delay")
        tw.update(&w, dt: 0.2, registry: registry)   // 0.6 s total = 0.1 s after the delay -> 10 %
        let p = try #require(w.get(Transform.self, for: e)).position
        #expect(abs(p.x - 10) < 0.5 && abs(p.y - 5) < 0.5, "\(p)")
        tw.update(&w, dt: 5, registry: registry)
        #expect(w.get(Transform.self, for: e)?.position == SIMD2(100, 50) && tw.count == 0)
    }

    @Test func subFieldsColorsReplacementAndCallbacks() throws {
        var w = World()
        let e = w.spawn(Transform(), Sprite())
        let tw = TweenSystem()
        tw.start(e, path: "transform.position.x", to: .float(40), duration: 1, ease: .linear)
        tw.start(e, path: "sprite.tint", to: .color(SIMD4(0, 0, 0, 1)), duration: 1, ease: .linear)
        tw.update(&w, dt: 0.5, registry: registry)
        #expect(abs((w.get(Transform.self, for: e)?.position.x ?? 0) - 20) < 0.01 && w.get(Sprite.self, for: e)?.tint == SIMD4(0.5, 0.5, 0.5, 1))
        // a new tween on the same property replaces the previous one (starts from the current value)
        tw.start(e, path: "transform.position.x", to: .float(0), duration: 1, ease: .linear)
        #expect(tw.count == 2)
        tw.update(&w, dt: 1, registry: registry)
        #expect(w.get(Transform.self, for: e)?.position.x == 0)
        // invalid path and dead entity
        #expect(tw.start(e, path: "not a path", to: .float(1), duration: 1) == nil)
        tw.start(e, path: "transform.rotation", to: .float(1), duration: 10)
        w.destroy(e)
        tw.update(&w, dt: 1, registry: registry)
        #expect(tw.count == 0)
    }

    @Test func easingCurvesHitTheEndpointsAndBehave() {
        for ease in Ease.allCases { #expect(abs(ease.apply(0)) < 1e-5 && abs(ease.apply(1) - 1) < 1e-4, "\(ease)") }
        #expect(Ease.quadIn.apply(0.5) < 0.5 && Ease.quadOut.apply(0.5) > 0.5 && abs(Ease.sineInOut.apply(0.5) - 0.5) < 1e-5)
        #expect(Ease.backOut.apply(0.8) > 1, "overshoots the target before coming back")
        #expect(Ease.linear.apply(-3) == 0 && Ease.linear.apply(9) == 1)
    }
}
