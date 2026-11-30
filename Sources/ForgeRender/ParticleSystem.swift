// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeMath
import ForgeScene

/// Partículas em CPU, determinísticas (RNG semeado pelo índice da entidade). Um emissor = um componente
/// `ParticleEmitter`; as partículas vivem no espaço do **mundo** (não seguem o emissor depois de nascer).
public final class ParticleSystem {
    struct Particle {
        var position: Vector2, velocity: Vector2
        var age: Float = 0, life: Float
        var scale: Float, rotation: Float, alpha: Float
    }
    struct Rng {
        var s: UInt64
        mutating func unit() -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Float(s % 1_000_001) / 1_000_000 }
        mutating func signed() -> Float { unit() * 2 - 1 }
    }
    final class State {
        var particles: [Particle] = []
        var carry: Float = 0
        var emitted = 0
        var rng: Rng
        init(seed: UInt64) { rng = Rng(s: seed &* 0x9E37_79B9_7F4A_7C15 | 1) }
    }

    /// Limite por emissor (proteção contra `birthRate` absurdo).
    public static let maxPerEmitter = 20_000
    private var states: [Entity: State] = [:]

    public init() {}

    public func count(for entity: Entity) -> Int { states[entity]?.particles.count ?? 0 }

    public func update(_ world: inout World, dt: Double) {
        let dt = Float(dt)
        guard dt > 0 else { return }
        var alive: Set<Entity> = []
        world.forEach(ParticleEmitter.self) { e, em in
            alive.insert(e)
            let m = world.get(GlobalTransform.self, for: e)?.matrix ?? world.get(Transform.self, for: e)?.matrix ?? .identity
            let st = states[e] ?? State(seed: UInt64(e.index) &+ 1)
            states[e] = st
            // avança as vivas
            var next: [Particle] = []
            next.reserveCapacity(st.particles.count)
            for var p in st.particles {
                p.age += dt
                guard p.age < p.life else { continue }
                p.velocity += em.acceleration * dt
                p.position += p.velocity * dt
                p.scale = max(0, p.scale + em.scaleSpeed * dt)
                p.rotation += em.rotationSpeed * dt
                p.alpha += em.alphaSpeed * dt
                next.append(p)
            }
            st.particles = next
            // nascem novas
            st.carry += em.birthRate * dt
            while st.carry >= 1 {
                st.carry -= 1
                if em.maxParticles > 0, st.emitted >= em.maxParticles { st.carry = 0; break }
                guard st.particles.count < Self.maxPerEmitter else { st.carry = 0; break }
                st.emitted += 1
                let offset = Vector2(st.rng.signed() * em.positionRange.x, st.rng.signed() * em.positionRange.y)
                let angle = em.angle + m.rotation + st.rng.signed() * em.angleRange
                let speed = em.speed + st.rng.signed() * em.speedRange
                st.particles.append(Particle(
                    position: m.origin + m.basisXform(offset), velocity: Vector2.fromAngle(angle) * speed,
                    life: max(0.001, em.lifetime + st.rng.signed() * em.lifetimeRange),
                    scale: max(0, em.startScale + st.rng.signed() * em.scaleRange), rotation: em.startRotation + m.rotation,
                    alpha: em.startColor.w))
            }
        }
        for e in states.keys where !alive.contains(e) { states[e] = nil }
    }

    /// Instâncias de uma entidade: quadrado de `size` px (ou o tamanho da textura) por partícula.
    func instances(for e: Entity, emitter em: ParticleEmitter, textureSize: Vector2?) -> [SpriteInstance] {
        guard let st = states[e] else { return [] }
        let base = textureSize ?? Vector2(8, 8)
        return st.particles.map { p in
            var inst = SpriteInstance()
            inst.setTransform(position: p.position, rotation: p.rotation, scale: Vector2(p.scale, p.scale))
            inst.dstRect = SIMD4(-base.x / 2, -base.y / 2, base.x, base.y)
            inst.modulation = SIMD4(em.startColor.x, em.startColor.y, em.startColor.z, min(max(p.alpha, 0), 1))
            return inst
        }
    }
}
