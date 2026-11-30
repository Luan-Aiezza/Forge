// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeScene
@testable import ForgePhysics

@Suite struct JointTests {
    private func box(_ s: Float = 20) -> Collider { var c = Collider(); c.size = SIMD2(s, s); return c }
    private func dyn() -> RigidBody { var r = RigidBody(); r.type = .dynamic; r.linearDamping = 0; return r }
    private func run(_ w: inout World, _ p: PhysicsWorld, _ seconds: Double) { for _ in 0..<Int(seconds * 60) { p.step(&w, dt: 1.0 / 60) } }

    @Test func pinJointHoldsABodyToAnAnchorBodyAsAPendulum() throws {
        var w = World()
        var anchorC = Collider(); anchorC.size = SIMD2(10, 10)
        let anchor = w.spawn(Transform(position: SIMD2(0, 0)), anchorC)
        let bob = w.spawn(Transform(position: SIMD2(60, 0)), box(10), dyn())
        var pin = PinJointComponent(); pin.bodyA = anchor; pin.bodyB = bob
        _ = w.spawn(Transform(position: SIMD2(0, 0)), pin)    // pin point on the static body
        let p = PhysicsWorld()
        var maxDist: Float = 0, minY: Float = 0
        for _ in 0..<240 {
            p.step(&w, dt: 1.0 / 60)
            let pos = try #require(w.get(Transform.self, for: bob)).position
            maxDist = max(maxDist, pos.length)
            minY = max(minY, pos.y)
        }
        #expect(p.jointCount == 1)
        #expect(maxDist < 60 * 1.08 && maxDist > 60 * 0.9, "the pendulum keeps its radius of 60 (max @\(maxDist))")
        #expect(minY > 40, "swings downward (max y @\(minY))")
    }

    @Test func pinToTheWorldWorksWithoutBodyB() throws {
        var w = World()
        let bob = w.spawn(Transform(position: SIMD2(40, 0)), box(10), dyn())
        var pin = PinJointComponent(); pin.bodyA = bob
        _ = w.spawn(Transform(position: SIMD2(0, 0)), pin)
        let p = PhysicsWorld()
        run(&w, p, 3)
        let pos = try #require(w.get(Transform.self, for: bob)).position
        #expect(abs(pos.length - 40) < 6, "pinned to the world at (0, 0): radius @\(pos.length)")
    }

    @Test func springJointPullsTowardsRestLengthAndSettles() throws {
        var w = World()
        var c = Collider(); c.size = SIMD2(10, 10)
        let top = w.spawn(Transform(position: SIMD2(0, 0)), c)
        var rb = dyn(); rb.gravityScale = 0; rb.density = 100   // mass 1 (Godot's default)
        let weight = w.spawn(Transform(position: SIMD2(0, 120)), box(10), rb)   // far away: the spring (rest 50) pulls upward
        var spring = SpringJointComponent(); spring.bodyA = top; spring.bodyB = weight; spring.length = 120; spring.restLength = 50; spring.stiffness = 20; spring.damping = 1
        _ = w.spawn(Transform(position: SIMD2(0, 0)), spring)
        let p = PhysicsWorld()
        run(&w, p, 0.3)
        let early = try #require(w.get(Transform.self, for: weight)).position.y
        #expect(early < 120, "the spring already pulled (\(early))")
        run(&w, p, 12)
        let settled = try #require(w.get(Transform.self, for: weight)).position.y
        #expect(abs(settled - 50) < 6, "settles near the rest length (\(settled))")
    }

    @Test func grooveJointKeepsBOnTheRail() throws {
        var w = World()
        var c = Collider(); c.size = SIMD2(10, 10)
        let rail = w.spawn(Transform(position: SIMD2(0, 0)), c)
        let slider = w.spawn(Transform(position: SIMD2(0, 20)), box(10), dyn())
        var g = GrooveJointComponent(); g.bodyA = rail; g.bodyB = slider; g.length = 100; g.initialOffset = 20
        _ = w.spawn(Transform(position: SIMD2(0, 0)), g)   // vertical groove at x = 0, from y = 0 to 100
        let p = PhysicsWorld()
        run(&w, p, 2)
        let pos = try #require(w.get(Transform.self, for: slider)).position
        #expect(abs(pos.x) < 3, "does not leave the groove (x = \(pos.x))")
        #expect(pos.y > 60 && pos.y <= 100 + 6, "slides down the groove under gravity and stops at the end (y = \(pos.y))")
    }

    @Test func removingTheJointComponentFreesTheBodies() throws {
        var w = World()
        let bob = w.spawn(Transform(position: SIMD2(40, 0)), box(10), dyn())
        var pin = PinJointComponent(); pin.bodyA = bob
        let j = w.spawn(Transform(), pin)
        let p = PhysicsWorld()
        run(&w, p, 1)
        #expect(p.jointCount == 1)
        w.remove(PinJointComponent.self, from: j)
        run(&w, p, 2)
        #expect(p.jointCount == 0)
        #expect(try #require(w.get(Transform.self, for: bob)).position.y > 200, "without the joint, it falls")
    }
}

@Suite struct PolygonColliderTests {
    private func ball(_ w: inout World, at p: SIMD2<Float>) -> Entity {
        var c = Collider(); c.shape = .circle; c.radius = 5
        var r = RigidBody(); r.type = .dynamic
        return w.spawn(Transform(position: p), c, r)
    }

    @Test func concavePolygonKeepsItsVoidAndItsSolidParts() throws {
        var w = World()
        var poly = Collider(); poly.shape = .polygon
        poly.points = "0 0\n100 0\n100 20\n20 20\n20 80\n0 80"   // "L": bar on top, column on the left, empty below/right
        _ = w.spawn(Transform(position: SIMD2(0, 100)), poly)
        let onBar = ball(&w, at: SIMD2(60, 60)), inVoid = ball(&w, at: SIMD2(60, 160))
        let p = PhysicsWorld()
        for _ in 0..<120 { p.step(&w, dt: 1.0 / 60) }
        let y1 = try #require(w.get(Transform.self, for: onBar)).position.y
        let y2 = try #require(w.get(Transform.self, for: inVoid)).position.y
        #expect(abs(y1 - 95) < 3, "lands on the bar (y = \(y1))")
        #expect(y2 > 400, "the concave void is not filled: the ball falls through it (y = \(y2))")
    }

    @Test func clockwiseAndCounterClockwiseVerticesBothWork() throws {
        for pts in ["0 0\n100 0\n100 20\n0 20", "0 20\n100 20\n100 0\n0 0"] {
            var w = World()
            var poly = Collider(); poly.shape = .polygon; poly.points = pts
            _ = w.spawn(Transform(position: SIMD2(0, 100)), poly)
            let b = ball(&w, at: SIMD2(50, 60))
            let p = PhysicsWorld()
            for _ in 0..<120 { p.step(&w, dt: 1.0 / 60) }
            #expect(abs(try #require(w.get(Transform.self, for: b)).position.y - 95) < 3, "\(pts)")
        }
    }

    @Test func polygonAsChildShapeOfABody() throws {
        var w = World()
        var body = Collider(); body.shape = .none
        let ground = w.spawn(Transform(position: SIMD2(0, 100)), body)
        var cs = CollisionShape(); cs.shape = .polygon; cs.points = "-100 0\n100 0\n100 10\n-100 10"
        let k = w.spawn(Transform(), cs)
        w.setParent(k, to: ground)
        let b = ball(&w, at: SIMD2(0, 60))
        let p = PhysicsWorld()
        for _ in 0..<120 { p.step(&w, dt: 1.0 / 60) }
        #expect(abs(try #require(w.get(Transform.self, for: b)).position.y - 95) < 3)
    }
}

@Suite struct ShapeCastTests {
    @Test func castStopsAtTheFirstContactAndReportsIt() throws {
        var w = World()
        var wall = Collider(); wall.size = SIMD2(200, 20)
        let wallE = w.spawn(Transform(position: SIMD2(0, 60)), wall)   // top at y = 50
        var cast = ShapeCast(); cast.shape = .circle; cast.radius = 8; cast.target = SIMD2(0, 100)
        let e = w.spawn(Transform(), cast)
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        let r = try #require(w.get(ShapeCast.self, for: e))
        #expect(r.isColliding && r.collider == wallE)
        #expect(abs(r.point.y - 42) < 2, "the center touches with an 8 px radius: y ≈ 42 (got \(r.point.y))")
        #expect(abs(r.fraction - 0.42) < 0.03)
    }

    @Test func missesDisabledAndMaskedCasts() throws {
        var w = World()
        var wall = Collider(); wall.size = SIMD2(200, 20); wall.layers = 2
        _ = w.spawn(Transform(position: SIMD2(0, 60)), wall)
        var cast = ShapeCast(); cast.shape = .box; cast.size = SIMD2(10, 10); cast.target = SIMD2(0, 100); cast.mask = 1
        let e = w.spawn(Transform(), cast)
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        #expect(w.get(ShapeCast.self, for: e)?.isColliding == false, "the wall's layer is not in the mask")
        cast.mask = 2; w.insert(cast, to: e)
        p.step(&w, dt: 1.0 / 60)
        #expect(w.get(ShapeCast.self, for: e)?.isColliding == true)
        cast.enabled = false; w.insert(cast, to: e)
        p.step(&w, dt: 1.0 / 60)
        #expect(w.get(ShapeCast.self, for: e)?.isColliding == false && w.get(ShapeCast.self, for: e)?.fraction == 1)
    }
}
