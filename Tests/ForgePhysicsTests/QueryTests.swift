// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeScene
@testable import ForgePhysics

@Suite struct PhysicsQueryTests {
    private func collider(_ shape: ColliderShape = .box, _ w: Float = 20, _ h: Float = 20, layers: Int = 1, mask: Int = 1, trigger: Bool = false) -> Collider {
        var c = Collider(); c.shape = shape; c.size = SIMD2(w, h); c.radius = w / 2; c.layers = layers; c.mask = mask; c.isTrigger = trigger
        return c
    }

    private func world(_ build: (inout World) -> Void) -> (World, PhysicsWorld) {
        var w = World(); build(&w)
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        return (w, p)
    }

    @Test func rayHitsBoxTopAndReportsPointNormalAndDistance() throws {
        var ground = Entity(index: 0, generation: 0)
        let (_, p) = world { w in ground = w.spawn(Transform(position: SIMD2(0, 100)), collider(.box, 400, 20)) }
        let hit = try #require(p.raycast(from: SIMD2(5, 0), to: SIMD2(5, 200)))
        #expect(hit.entity == ground && abs(hit.distance - 90) < 1e-3 && hit.point.isApprox(SIMD2(5, 90)) && hit.normal.isApprox(SIMD2(0, -1)))
        let side = try #require(p.raycast(from: SIMD2(-300, 100), to: SIMD2(300, 100)))
        #expect(abs(side.distance - 100) < 1e-3 && side.normal.isApprox(SIMD2(-1, 0)), "de lado: chão vai de −200 a 200")
        #expect(p.raycast(from: SIMD2(5, 0), to: SIMD2(5, 50)) == nil, "curto demais")
        #expect(p.raycast(from: SIMD2(5, 200), to: SIMD2(5, 0))?.normal.isApprox(SIMD2(0, 1)) == true, "por baixo")
        #expect(p.raycast(from: .zero, to: .zero) == nil)
    }

    @Test func rayHitsCirclesCapsulesRotatedBoxesAndPicksTheNearest() throws {
        var a = Entity(index: 0, generation: 0), b = a, c = a
        let (_, p) = world { w in
            a = w.spawn(Transform(position: SIMD2(0, 50)), collider(.circle, 20, 20))
            b = w.spawn(Transform(position: SIMD2(0, 120)), collider(.capsule, 20, 60))
            c = w.spawn(Transform(position: SIMD2(100, 50), rotation: .pi / 4), collider(.box, 20, 20))
        }
        let first = try #require(p.raycast(from: SIMD2(0, 0), to: SIMD2(0, 300)))
        #expect(first.entity == a && abs(first.distance - 40) < 1e-3, "o mais próximo vence")
        let cap = try #require(p.raycast(from: SIMD2(0, 70), to: SIMD2(0, 300)))   // já depois do círculo: cápsula de 60 em y=120 (topo em 90)
        #expect(cap.entity == b && abs(cap.distance - 20) < 1e-3)
        let diamond = try #require(p.raycast(from: SIMD2(100, 0), to: SIMD2(100, 100)))
        #expect(diamond.entity == c && abs(diamond.distance - (50 - 14.142136)) < 0.01, "o losango (caixa girada 45°) começa em 50 − 14,14")
        #expect(abs(diamond.normal.x) < 1e-3 || abs(abs(diamond.normal.x) - 0.7071) < 0.01)
    }

    @Test func maskExcludingAndOriginInside() throws {
        var near = Entity(index: 0, generation: 0), far = near
        let (_, p) = world { w in
            near = w.spawn(Transform(position: SIMD2(0, 50)), collider(layers: 2))
            far = w.spawn(Transform(position: SIMD2(0, 120)), collider(layers: 1))
        }
        #expect(p.raycast(from: .zero, to: SIMD2(0, 300), mask: 1)?.entity == far, "a máscara ignora a camada 2")
        #expect(p.raycast(from: .zero, to: SIMD2(0, 300), excluding: [near])?.entity == far)
        let inside = try #require(p.raycast(from: SIMD2(0, 50), to: SIMD2(0, 300), mask: 2))
        #expect(inside.entity == near && inside.distance == 0, "origem dentro do corpo acerta em 0")
    }

    @Test func overlapQueries() {
        var a = Entity(index: 0, generation: 0), b = a
        let (_, p) = world { w in
            a = w.spawn(Transform(position: SIMD2(0, 0)), collider(.box, 20, 20))
            b = w.spawn(Transform(position: SIMD2(30, 0)), collider(.circle, 20, 20))
        }
        #expect(p.overlapPoint(SIMD2(5, 5)) == [a] && p.overlapPoint(SIMD2(100, 100)).isEmpty)
        #expect(p.overlapCircle(center: SIMD2(15, 0), radius: 6) == [a, b], "tocando os dois")
        #expect(p.overlapBox(center: SIMD2(30, 0), halfExtents: SIMD2(3, 3)) == [b])
        #expect(p.overlapCircle(center: SIMD2(15, 0), radius: 6, mask: 4).isEmpty, "máscara sem a camada 1")
    }

    @Test func triggersReportEnterAndExitOnce() throws {
        var w = World()
        let zone = w.spawn(Transform(position: SIMD2(0, 50)), collider(.box, 100, 20, trigger: true))
        let ball = w.spawn(Transform(position: SIMD2(0, 0)), collider(.circle, 10, 10), { var r = RigidBody(); r.type = .dynamic; r.linearDamping = 0; return r }())
        let p = PhysicsWorld()
        var log: [TriggerEvent] = []
        for _ in 0..<90 { p.step(&w, dt: 1.0 / 60); log += p.events }
        #expect(log == [TriggerEvent(kind: .entered, trigger: zone, other: ball), TriggerEvent(kind: .exited, trigger: zone, other: ball)], "entrou e saiu uma vez cada: \\(log)")
        #expect(p.overlaps(of: zone).isEmpty && p.bodyCount == 1, "o gatilho não é corpo")
    }

    @Test func triggerMaskAndDestroyedTrigger() throws {
        var w = World()
        let zone = w.spawn(Transform(position: SIMD2(0, 0)), collider(.box, 100, 100, mask: 2, trigger: true))
        let seen = w.spawn(Transform(), collider(layers: 2))
        _ = w.spawn(Transform(), collider(layers: 1))
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        #expect(p.overlaps(of: zone) == [seen], "só a camada 2")
        #expect(p.events == [TriggerEvent(kind: .entered, trigger: zone, other: seen)])
        w.destroy(zone)
        p.step(&w, dt: 1.0 / 60)
        #expect(p.events == [TriggerEvent(kind: .exited, trigger: zone, other: seen)] && p.overlaps(of: zone).isEmpty, "destruir o gatilho avisa a saída")
    }
}

private extension SIMD2 where Scalar == Float {
    func isApprox(_ o: SIMD2<Float>) -> Bool { abs(x - o.x) < 1e-3 && abs(y - o.y) < 1e-3 }
}

@Suite struct CharacterControllerTests {
    private func box(_ w: Float, _ h: Float) -> Collider { var c = Collider(); c.size = SIMD2(w, h); return c }
    private func run(_ w: inout World, _ p: PhysicsWorld, frames: Int, each: (inout World) -> Void = { _ in }) {
        for _ in 0..<frames { each(&w); p.step(&w, dt: 1.0 / 60) }
    }
    private func gravity(_ e: Entity) -> (inout World) -> Void {
        { w in var c = w.get(CharacterController.self, for: e)!; c.velocity.y += 980 / 60; w.insert(c, to: e) }
    }

    @Test func landsOnTheFloorAndReportsIt() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        let hero = w.spawn(Transform(position: SIMD2(0, 20)), box(12, 16), CharacterController())
        let p = PhysicsWorld()
        run(&w, p, frames: 120, each: gravity(hero))
        let t = try #require(w.get(Transform.self, for: hero)), c = try #require(w.get(CharacterController.self, for: hero))
        #expect(abs(t.position.y - 82) < 1, "topo do chão em 90, meia altura 8 → 82 (veio \(t.position.y))")
        #expect(c.onFloor && !c.onWall && !c.onCeiling && abs(c.floorNormal.y + 1) < 1e-3)
        #expect(p.character(for: hero) != nil && p.bodyCount == 1 + 0, "só o chão é corpo comum")
    }

    @Test func slidesAlongWallsAndStopsAtThem() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        _ = w.spawn(Transform(position: SIMD2(60, 40)), box(20, 100))                              // parede em x = 50…70
        let hero = w.spawn(Transform(position: SIMD2(0, 82)), box(12, 16), CharacterController())
        let p = PhysicsWorld()
        run(&w, p, frames: 60) { w in
            var c = w.get(CharacterController.self, for: hero)!; c.velocity.x = 100; c.velocity.y += 980 / 60; w.insert(c, to: hero)
        }
        let t = try #require(w.get(Transform.self, for: hero)), c = try #require(w.get(CharacterController.self, for: hero))
        #expect(abs(t.position.x - 44) < 1, "para na parede: 50 − 6 (veio \(t.position.x))")
        #expect(c.onWall && c.onFloor)
    }

    @Test func jumpHitsTheCeilingAndPlatformsCarryTheCharacter() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        _ = w.spawn(Transform(position: SIMD2(0, 40)), box(100, 10))                              // teto baixo: base em y = 45
        let hero = w.spawn(Transform(position: SIMD2(0, 82)), box(12, 16), CharacterController())
        let p = PhysicsWorld()
        run(&w, p, frames: 5, each: gravity(hero))
        var hit = false
        run(&w, p, frames: 30) { w in
            var c = w.get(CharacterController.self, for: hero)!
            if c.onFloor { c.velocity.y = -400 } else { c.velocity.y += 980 / 60 }
            if c.onCeiling { hit = true }
            w.insert(c, to: hero)
        }
        #expect(hit, "bateu no teto")
        let y = w.get(Transform.self, for: hero)!.position.y
        #expect(y >= 45 + 8 - 1, "nunca passa do teto (y = \(y))")
    }

    @Test func teleportAndRebuildAndRemoval() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        let hero = w.spawn(Transform(position: SIMD2(0, 82)), box(12, 16), CharacterController())
        let p = PhysicsWorld()
        run(&w, p, frames: 10, each: gravity(hero))
        w.insert(Transform(position: SIMD2(150, 82)), to: hero)                                  // teleporte
        run(&w, p, frames: 2, each: gravity(hero))
        #expect(abs(w.get(Transform.self, for: hero)!.position.x - 150) < 0.5)
        let before = p.character(for: hero)
        w.insert(box(30, 30), to: hero)                                                          // editar o colisor recria
        p.step(&w, dt: 1.0 / 60)
        #expect(p.character(for: hero) !== before)
        w.destroy(hero)
        p.step(&w, dt: 1.0 / 60)
        #expect(p.character(for: hero) == nil)
    }

    @Test func rigidBodiesStandOnCharactersAndSchemaIsRegistered() throws {
        let reg = ComponentRegistry.standard()
        #expect(reg.descriptor(named: "characterBody")?.fields.contains { $0.name == "onFloor" && $0.options.usage == .readOnly } == true)
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        let hero = w.spawn(Transform(position: SIMD2(0, 82)), box(40, 16), CharacterController())
        var rb = RigidBody(); rb.type = .dynamic
        let crate = w.spawn(Transform(position: SIMD2(0, 20)), box(10, 10), rb)
        let p = PhysicsWorld()
        run(&w, p, frames: 120, each: gravity(hero))
        let y = w.get(Transform.self, for: crate)!.position.y
        #expect(abs(y - (82 - 8 - 5)) < 1.5, "a caixa repousa em cima do personagem (y = \(y))")
    }
}

@Suite struct ContactEventTests {
    private func box(_ w: Float, _ h: Float) -> Collider { var c = Collider(); c.size = SIMD2(w, h); return c }

    @Test func landingBeginsOneContactWithImpulseAndRestingDoesNotFlicker() throws {
        var w = World()
        let ground = w.spawn(Transform(position: SIMD2(0, 100)), box(400, 20))
        var rb = RigidBody(); rb.type = .dynamic; rb.restitution = 0   // sem quique: um único contato
        let crate = w.spawn(Transform(position: SIMD2(0, 20)), box(20, 20), rb)
        let p = PhysicsWorld()
        var log: [ContactEvent] = []
        for _ in 0..<240 { p.step(&w, dt: 1.0 / 60); log += p.contactEvents }
        #expect(log.count == 1, "um único \"começou\", sem pisca-pisca com a caixa parada: \(log)")
        let e = try #require(log.first)
        #expect(e.kind == .began && Set([e.a, e.b]) == Set([ground, crate]) && e.impulse > 0)
    }

    @Test func bouncingBallBeginsAndEndsContactsAndBouncesHarderWithMoreImpulse() throws {
        func run(height: Float) -> (events: [ContactEvent], maxImpulse: Float) {
            var w = World()
            var g = Collider(); g.size = SIMD2(400, 20)
            _ = w.spawn(Transform(position: SIMD2(0, 200)), g)
            var c = Collider(); c.shape = .circle; c.radius = 5
            var rb = RigidBody(); rb.type = .dynamic; rb.restitution = 0.8; rb.linearDamping = 0
            _ = w.spawn(Transform(position: SIMD2(0, height)), c, rb)
            let p = PhysicsWorld()
            var log: [ContactEvent] = []
            for _ in 0..<300 { p.step(&w, dt: 1.0 / 60); log += p.contactEvents }
            return (log, log.filter { $0.kind == .began }.map(\.impulse).max() ?? 0)
        }
        let low = run(height: 150), high = run(height: 0)
        #expect(low.events.filter { $0.kind == .began }.count >= 2 && low.events.filter { $0.kind == .ended }.count >= 1, "quica: começa, termina, começa de novo")
        #expect(high.maxImpulse > low.maxImpulse, "queda maior bate mais forte (\(high.maxImpulse) × \(low.maxImpulse))")
        // pares terminam antes de recomeçar (alternância correta)
        for r in [low, high] { for (a, b) in zip(r.events, r.events.dropFirst()) { #expect(a.kind != b.kind) } }
    }

    @Test func staticAgainstStaticNeverReports() {
        var w = World()
        var a = Collider(); a.size = SIMD2(50, 50)
        _ = w.spawn(Transform(), a); _ = w.spawn(Transform(), a)
        let p = PhysicsWorld()
        for _ in 0..<10 { p.step(&w, dt: 1.0 / 60) }
        #expect(p.contactEvents.isEmpty)
    }
}

@Suite struct ExtraRayShapeTests {
    @Test func raySegmentAndConvexPolygon() throws {
        let seg = SegmentShape(a: Vec2(-10, 0), b: Vec2(10, 0))
        let h = try #require(RayShape.hit(seg, origin: Vec2(0, -20), dir: Vec2(0, 1), maxT: 100))
        #expect(abs(h.t - 20) < 1e-4 && abs(h.normal.y + 1) < 1e-4, "vem de cima: normal para cima")
        let below = try #require(RayShape.hit(seg, origin: Vec2(0, 20), dir: Vec2(0, -1), maxT: 100))
        #expect(abs(below.normal.y - 1) < 1e-4)
        #expect(RayShape.hit(seg, origin: Vec2(50, -20), dir: Vec2(0, 1), maxT: 100) == nil, "passa ao lado")
        #expect(RayShape.hit(seg, origin: Vec2(0, -20), dir: Vec2(1, 0), maxT: 100) == nil, "paralelo")
        #expect(RayShape.hit(seg, origin: Vec2(0, -20), dir: Vec2(0, 1), maxT: 10) == nil, "curto demais")
        for pts in [[Vec2(0, -10), Vec2(10, 10), Vec2(-10, 10)], [Vec2(-10, 10), Vec2(10, 10), Vec2(0, -10)]] {   // os dois sentidos
            let tri = ConvexPolygonShape(points: pts)
            let top = try #require(RayShape.hit(tri, origin: Vec2(0, -50), dir: Vec2(0, 1), maxT: 200))
            #expect(abs(top.t - 40) < 1e-3, "ponta do triângulo em y = −10")
            let side = try #require(RayShape.hit(tri, origin: Vec2(-50, 5), dir: Vec2(1, 0), maxT: 200))
            #expect(side.t > 40 && side.t < 50 && side.normal.x < 0, "lado esquerdo inclinado")
            #expect(RayShape.hit(tri, origin: Vec2(0, 0), dir: Vec2(0, 1), maxT: 200)?.t == 0, "origem dentro: acerta em 0")
            #expect(RayShape.hit(tri, origin: Vec2(40, 0), dir: Vec2(0, 1), maxT: 200) == nil)
        }
    }

    @Test func characterPlatformOnLeaveReachesTheBody() throws {
        var w = World()
        var ground = Collider(); ground.size = SIMD2(400, 20)
        _ = w.spawn(Transform(position: SIMD2(0, 100)), ground)
        var c = Collider(); c.size = SIMD2(12, 16)
        var ch = CharacterController(); ch.platformOnLeave = .doNothing
        let hero = w.spawn(Transform(position: SIMD2(0, 82)), c, ch)
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        #expect(p.character(for: hero)?.platformOnLeave == .doNothing)
        ch.platformOnLeave = .addUpwardVelocity
        w.insert(ch, to: hero)
        p.step(&w, dt: 1.0 / 60)
        #expect(p.character(for: hero)?.platformOnLeave == .addUpwardVelocity)
    }
}

@Suite struct RayCastComponentTests {
    @Test func rayCastWritesItsResultEveryStepAndIgnoresItsOwnBody() throws {
        var w = World()
        var ground = Collider(); ground.size = SIMD2(400, 20)
        let floor = w.spawn(Transform(position: SIMD2(0, 100)), ground)
        var own = Collider(); own.size = SIMD2(10, 10)
        var ray = RayCast(); ray.target = SIMD2(0, 200)
        let sensor = w.spawn(Transform(position: SIMD2(0, 0)), own, ray)     // o raio sai de dentro do próprio colisor
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        var r = try #require(w.get(RayCast.self, for: sensor))
        #expect(r.isColliding && r.collider == floor && abs(r.point.y - 90) < 1e-3 && abs(r.normal.y + 1) < 1e-3)
        w.insert(Transform(position: SIMD2(0, 70)), to: sensor)            // mais perto do chão
        p.step(&w, dt: 1.0 / 60)
        r = try #require(w.get(RayCast.self, for: sensor))
        #expect(abs(r.point.y - 90) < 1e-3, "mesmo ponto: o chão não se mexeu")
        var short = r; short.target = SIMD2(0, 5); w.insert(short, to: sensor)
        p.step(&w, dt: 1.0 / 60)
        #expect(w.get(RayCast.self, for: sensor)!.isColliding == false && w.get(RayCast.self, for: sensor)!.collider == nil, "curto demais: nada")
        var off = short; off.enabled = false; off.target = SIMD2(0, 200); w.insert(off, to: sensor)
        p.step(&w, dt: 1.0 / 60)
        #expect(w.get(RayCast.self, for: sensor)!.isColliding == false, "desligado não dispara")
        var masked = off; masked.enabled = true; masked.mask = 2; w.insert(masked, to: sensor)
        p.step(&w, dt: 1.0 / 60)
        #expect(w.get(RayCast.self, for: sensor)!.isColliding == false, "a máscara 2 não enxerga a camada 1")
    }

    @Test func rotatedOwnerRotatesTheRay() throws {
        var w = World()
        var wall = Collider(); wall.size = SIMD2(10, 200)
        let target = w.spawn(Transform(position: SIMD2(100, 0)), wall)
        var ray = RayCast(); ray.target = SIMD2(0, 200)                       // para baixo no espaço local
        let sensor = w.spawn(Transform(position: SIMD2(0, 0), rotation: -.pi / 2), ray)   // girar −90° aponta para +X... conforme `Transform2D`
        let p = PhysicsWorld()
        p.step(&w, dt: 1.0 / 60)
        let r = try #require(w.get(RayCast.self, for: sensor))
        #expect(r.isColliding && r.collider == target && abs(r.point.x - 95) < 1e-2)
    }
}
