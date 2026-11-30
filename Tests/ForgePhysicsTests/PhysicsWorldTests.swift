// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeScene
@testable import ForgePhysics

@Suite struct PhysicsWorldTests {
    private func box(_ w: Float, _ h: Float, layers: Int = 1, mask: Int = 1, trigger: Bool = false) -> Collider {
        var c = Collider(); c.shape = .box; c.size = SIMD2(w, h); c.layers = layers; c.mask = mask; c.isTrigger = trigger
        return c
    }
    private func dynamic(_ build: (inout RigidBody) -> Void = { _ in }) -> RigidBody { var r = RigidBody(); r.type = .dynamic; build(&r); return r }
    private func run(_ w: inout World, _ p: PhysicsWorld, seconds: Double) { for _ in 0..<Int(seconds * 60) { p.step(&w, dt: 1.0 / 60) } }

    @Test func aBoxFallsAndRestsOnStaticGround() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))                                  // chão: topo em y = 90
        let b = w.spawn(Transform(position: SIMD2(0, 0)), box(20, 20), dynamic())
        let p = PhysicsWorld()
        run(&w, p, seconds: 0.2)
        let early = try #require(w.get(Transform.self, for: b)).position.y
        #expect(early > 5 && early < 40, "ainda caindo (y = \(early))")
        run(&w, p, seconds: 2)
        let y = try #require(w.get(Transform.self, for: b)).position.y
        #expect(abs(y - 80) < 1.5, "repousa sobre o chão: centro em ≈ 80 (veio \(y))")
        let t = try #require(w.get(Transform.self, for: b))
        #expect(abs(t.position.x) < 0.5 && abs(t.rotation) < 0.01, "sem deriva nem giro")
        #expect(p.bodyCount == 2)
    }

    @Test func restitutionMakesABallBounceHigher() throws {
        func peakAfterBounce(_ restitution: Float) -> Float {
            var w = World()
            var ground = Collider(); ground.size = SIMD2(400, 20)
            _ = w.spawn(Transform(position: SIMD2(0, 100)), ground)
            var ball = Collider(); ball.shape = .circle; ball.radius = 5
            let e = w.spawn(Transform(position: SIMD2(0, 20)), ball, dynamic { $0.restitution = restitution; $0.linearDamping = 0 })
            let p = PhysicsWorld()
            var minY: Float = 1000, touched = false
            for _ in 0..<240 {
                p.step(&w, dt: 1.0 / 60)
                let y = w.get(Transform.self, for: e)!.position.y
                if y > 83 { touched = true }
                if touched { minY = min(minY, y) }
            }
            return 85 - minY   // altura que subiu depois de tocar o chão (o chão fica em y ≈ 85 para a bola)
        }
        #expect(peakAfterBounce(0.9) > peakAfterBounce(0.1) + 10)
    }

    @Test func layersAndMasksDecideWhoCollides() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20, layers: 2))
        let hits = w.spawn(Transform(position: SIMD2(-50, 0)), box(20, 20, mask: 2), dynamic())
        let ghost = w.spawn(Transform(position: SIMD2(50, 0)), box(20, 20, mask: 4), dynamic())    // não enxerga a camada 2
        run(&w, PhysicsWorld(), seconds: 2)
        #expect(abs(w.get(Transform.self, for: hits)!.position.y - 80) < 1.5)
        #expect(w.get(Transform.self, for: ghost)!.position.y > 300, "atravessa o chão")
    }

    @Test func childBodiesWriteBackInTheParentsSpace() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        let parent = w.spawn(Transform(position: SIMD2(50, 0)))   // sem escala nem rotação: só um deslocamento
        let child = w.spawn(Transform(position: SIMD2(0, 0)), box(20, 20), dynamic())
        w.setParent(child, to: parent)
        run(&w, PhysicsWorld(), seconds: 2)
        let local = try #require(w.get(Transform.self, for: child)).position
        #expect(abs(local.x) < 0.5 && abs(local.y - 80) < 1.5, "posição local = mundo − pai (\(local))")
        let g = try #require(w.get(GlobalTransform.self, for: child)).matrix.origin
        #expect(abs(g.x - 50) < 0.5 && abs(g.y - 80) < 1.5)
    }

    @Test func lockRotationKeepsATiltedBoxFromSpinning() throws {
        func finalRotation(lock: Bool) -> Float {
            var w = World()
            _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
            let e = w.spawn(Transform(position: SIMD2(0, 40), rotation: 0.4), box(20, 20), dynamic { $0.lockRotation = lock })
            run(&w, PhysicsWorld(), seconds: 3)
            return w.get(Transform.self, for: e)!.rotation
        }
        #expect(abs(finalRotation(lock: false)) < 0.05, "livre: assenta de lado, fica plana")
        #expect(abs(finalRotation(lock: true) - 0.4) < 0.01, "travada: continua com 0,4 rad")
    }

    @Test func teleportResetsVelocityAndEditsRebuildTheBody() throws {
        var w = World()
        let e = w.spawn(Transform(position: SIMD2(0, 0)), box(10, 10), dynamic { $0.gravityScale = 1 })
        let p = PhysicsWorld()
        run(&w, p, seconds: 0.5)
        let body = try #require(p.body(for: e))
        #expect(body.linearVelocity.y > 100)
        w.insert(Transform(position: SIMD2(300, -500)), to: e)         // teleporte pelo editor/código
        p.step(&w, dt: 1.0 / 60)
        #expect(abs(w.get(Transform.self, for: e)!.position.x - 300) < 0.01 && p.body(for: e)!.linearVelocity.y < 30, "velocidade zerada")
        let before = p.body(for: e)!
        w.insert(box(40, 40), to: e)                                      // editar o colisor
        p.step(&w, dt: 1.0 / 60)
        #expect(p.body(for: e) !== before && p.bodyCount == 1, "corpo recriado com a forma nova")
    }

    @Test func destroyedAndTriggerEntitiesLeaveTheSolver() throws {
        var w = World()
        let ground = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        let sensor = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20, trigger: true))
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        #expect(p.bodyCount == 1 && p.body(for: sensor) == nil, "trigger não vira corpo")
        w.destroy(ground)
        p.step(&w, dt: 1.0 / 60)
        #expect(p.bodyCount == 0)
    }

    @Test func kinematicPlatformCarriesTheBoxUpward() throws {
        var w = World()
        var k = RigidBody(); k.type = .kinematic
        let platform = w.spawn(Transform(position: SIMD2(0, 100)), box(100, 10), k)
        let b = w.spawn(Transform(position: SIMD2(0, 80)), box(10, 10), dynamic())
        let p = PhysicsWorld()
        run(&w, p, seconds: 0.5)
        for _ in 0..<60 {                                              // a plataforma sobe 30 px em 1 s
            var t = w.get(Transform.self, for: platform)!
            t.position.y -= 0.5
            w.insert(t, to: platform)
            p.step(&w, dt: 1.0 / 60)
        }
        let y = w.get(Transform.self, for: b)!.position.y
        #expect(y < 62, "a caixa subiu junto (y = \(y))")
    }

    @Test func projectGravityChangesTheFall() throws {
        var w = World()
        let e = w.spawn(Transform(), box(10, 10), dynamic { $0.linearDamping = 0 })
        let p = PhysicsWorld()
        p.gravity = SIMD2(500, 0)                                       // para a direita
        run(&w, p, seconds: 0.5)
        let t = w.get(Transform.self, for: e)!
        #expect(t.position.x > 40 && abs(t.position.y) < 1)
    }
}
