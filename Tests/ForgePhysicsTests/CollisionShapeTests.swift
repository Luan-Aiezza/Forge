// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeScene
@testable import ForgePhysics

@Suite struct CollisionShapeTests {
    private func shapeChild(_ w: inout World, of body: Entity, at p: SIMD2<Float>, size: SIMD2<Float>) {
        var cs = CollisionShape(); cs.size = size
        let k = w.spawn(Transform(position: p), cs)
        w.setParent(k, to: body)
    }
    private func bodyless() -> Collider { var c = Collider(); c.shape = .none; return c }
    private func dynamic() -> RigidBody { var r = RigidBody(); r.type = .dynamic; return r }
    private func run(_ w: inout World, _ p: PhysicsWorld, seconds: Double) { for _ in 0..<Int(seconds * 60) { p.step(&w, dt: 1.0 / 60) } }

    @Test func staticBodyWithChildShapesCollides() throws {
        var w = World()
        let ground = w.spawn(Transform(position: SIMD2(0, 100)), bodyless())
        shapeChild(&w, of: ground, at: SIMD2(0, 0), size: SIMD2(400, 20))   // top at y = 90
        let b = w.spawn(Transform(position: SIMD2(0, 0)), { var c = Collider(); c.size = SIMD2(20, 20); return c }(), dynamic())
        run(&w, PhysicsWorld(), seconds: 2)
        #expect(abs(try #require(w.get(Transform.self, for: b)).position.y - 80) < 1.5)
    }

    @Test func compoundShapesCoverOffsetAreasOnly() throws {
        var w = World()
        let platform = w.spawn(Transform(position: SIMD2(0, 100)), bodyless())
        shapeChild(&w, of: platform, at: SIMD2(-100, 0), size: SIMD2(40, 20))   // two platforms separated by a gap
        shapeChild(&w, of: platform, at: SIMD2(100, 0), size: SIMD2(40, 20))
        func ball(_ x: Float, _ w: inout World) -> Entity {
            var c = Collider(); c.shape = .circle; c.radius = 5
            return w.spawn(Transform(position: SIMD2(x, 0)), c, dynamic())
        }
        let onLeft = ball(-100, &w), inGap = ball(0, &w)
        run(&w, PhysicsWorld(), seconds: 2)
        #expect(try #require(w.get(Transform.self, for: onLeft)).position.y < 95, "landed on the left platform")
        #expect(try #require(w.get(Transform.self, for: inGap)).position.y > 150, "fell through the gap")
    }

    @Test func disabledChildShapeIsIgnoredAndAreaUsesChildren() throws {
        var w = World()
        var z = Collider(); z.shape = .none; z.isTrigger = true
        let zone = w.spawn(Transform(position: SIMD2(200, 0)), z)
        shapeChild(&w, of: zone, at: SIMD2(0, 0), size: SIMD2(40, 40))
        var ballC = Collider(); ballC.shape = .circle; ballC.radius = 5
        let seen = w.spawn(Transform(position: SIMD2(210, 0)), ballC)
        let far = w.spawn(Transform(position: SIMD2(0, 0)), ballC)
        let p = PhysicsWorld()
        run(&w, p, seconds: 0.1)
        #expect(p.overlaps(of: zone) == [seen] && !p.overlaps(of: zone).contains(far))
    }

    @Test func editingTheChildRebuildsTheBody() throws {
        var w = World()
        let ground = w.spawn(Transform(position: SIMD2(0, 100)), bodyless())
        shapeChild(&w, of: ground, at: .zero, size: SIMD2(400, 20))
        let p = PhysicsWorld()
        var c = Collider(); c.shape = .circle; c.radius = 5
        let ball = w.spawn(Transform(position: SIMD2(0, 0)), c, dynamic())
        run(&w, p, seconds: 1)
        #expect(try #require(w.get(Transform.self, for: ball)).position.y < 95)
        let kid = w.children(of: ground)[0]
        var cs = try #require(w.get(CollisionShape.self, for: kid)); cs.disabled = true
        w.insert(cs, to: kid)
        run(&w, p, seconds: 1)
        #expect(try #require(w.get(Transform.self, for: ball)).position.y > 150, "with no shape, the ball passes through")
    }
}
