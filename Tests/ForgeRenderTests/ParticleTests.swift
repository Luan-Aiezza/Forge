// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite struct ParticleSystemTests {
    private func emitter(_ build: (inout ParticleEmitter) -> Void) -> ParticleEmitter { var e = ParticleEmitter(); build(&e); return e }

    private func run(_ e: ParticleEmitter, seconds: Double, step: Double = 1.0 / 60) -> (ParticleSystem, Entity, World) {
        var w = World()
        let ent = w.spawn(Transform(position: SIMD2(100, 50)), e)
        let ps = ParticleSystem()
        TransformSystem.propagate(&w)
        for _ in 0..<Int((seconds / step).rounded()) { ps.update(&w, dt: step) }
        return (ps, ent, w)
    }

    @Test func spawnsAtTheBirthRateAndExpiresByLifetime() {
        let (ps, e, _) = run(emitter { $0.birthRate = 60; $0.lifetime = 0.5 }, seconds: 2)
        let n = ps.count(for: e)
        #expect((29...31).contains(n), "60/s with a 0.5 s lifetime = about 30 alive (got \(n))")
    }

    @Test func maxParticlesStopsEmission() {
        let (ps, e, _) = run(emitter { $0.birthRate = 100; $0.maxParticles = 7; $0.lifetime = 10 }, seconds: 1)
        #expect(ps.count(for: e) == 7)
    }

    @Test func motionFollowsSpeedAngleAndAcceleration() {
        var w = World()
        let e = w.spawn(Transform(position: SIMD2(100, 50)), emitter { $0.birthRate = 60; $0.maxParticles = 1; $0.speed = 60; $0.angle = 0; $0.acceleration = SIMD2(0, 120); $0.lifetime = 5 })
        let ps = ParticleSystem()
        TransformSystem.propagate(&w)
        for _ in 0..<61 { ps.update(&w, dt: 1.0 / 60) }   // born on the 1st step and lives about 1 s
        let inst = ps.instances(for: e, emitter: ParticleEmitter(), textureSize: nil)
        #expect(inst.count == 1)
        let p = inst[0].worldOrigin
        #expect(p.x > 150 && p.x < 165, "60 px/s to the right: x ~ 160 (\(p.x))")
        #expect(p.y > 105 && p.y < 115, "acceleration of 120 px/s^2 downward: y ~ 50 + 60 (\(p.y))")
    }

    @Test func isDeterministicAndRemovesStateOfDestroyedEmitters() {
        let e = emitter { $0.birthRate = 40; $0.speed = 50; $0.speedRange = 20; $0.angleRange = 1; $0.positionRange = SIMD2(5, 5) }
        let (a, ea, _) = run(e, seconds: 1)
        let (b, eb, _) = run(e, seconds: 1)
        #expect(a.instances(for: ea, emitter: e, textureSize: nil).map(\.worldOrigin) == b.instances(for: eb, emitter: e, textureSize: nil).map(\.worldOrigin))
        var (ps, ent, w) = run(e, seconds: 0.5)
        #expect(ps.count(for: ent) > 0)
        w.destroy(ent)
        ps.update(&w, dt: 1.0 / 60)
        #expect(ps.count(for: ent) == 0)
    }

    @Test func absurdBirthRateIsCapped() {
        let (ps, e, _) = run(emitter { $0.birthRate = 1e9; $0.lifetime = 100 }, seconds: 0.2)
        #expect(ps.count(for: e) <= ParticleSystem.maxPerEmitter)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct ParticleRenderTests {
    @Test func particlesAreDrawnThroughTheSpritePath() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        var e = ParticleEmitter(); e.birthRate = 30; e.lifetime = 5; e.speed = 0; e.startColor = SIMD4(0, 1, 0, 1)
        _ = rt.simulation.world.spawn(Transform(position: SIMD2(16, 16)), e)
        rt.step(frames: 30)
        let img = try ctx.render(width: 32, height: 32) { rt.encode(viewport: (32, 32), into: $0) }.image!
        #expect(img[16, 16] == .init(r: 0, g: 255, b: 0), "particles at rest at the origin (8 px square)")
        #expect(img[2, 2] == .init(r: 0, g: 0, b: 0))
    }
}
