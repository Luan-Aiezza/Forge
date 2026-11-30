// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeScene

/// Resultado de `raycast`.
public struct RayHit {
    public var entity: Entity
    public var point: SIMD2<Float>
    /// Normal da superfície atingida (unitária, apontando para fora do corpo, contra o raio).
    public var normal: SIMD2<Float>
    public var distance: Float
}

/// Contato entre dois corpos: começou ou terminou (o par vem ordenado por `index`).
public struct ContactEvent: Equatable {
    public enum Kind { case began, ended }
    public var kind: Kind
    public var a: Entity
    public var b: Entity
    /// Impulso normal acumulado no passo em que o contato começou (0 no fim); mede a força da batida.
    public var impulse: Float
}

/// Evento de gatilho: `other` entrou ou saiu da área de `trigger`.
public struct TriggerEvent: Equatable {
    public enum Kind { case entered, exited }
    public var kind: Kind
    public var trigger: Entity
    public var other: Entity
}

/// Interseção raio × forma, em coordenadas locais da forma (o raio vem já transformado).
/// Devolve `t` (distância ao longo de `dir` unitária) e a normal local.
enum RayShape {
    static func hit(_ shape: Shape2D, origin o: Vec2, dir d: Vec2, maxT: Float) -> (t: Float, normal: Vec2)? {
        switch shape {
        case let s as CircleShape: return circle(o, d, Vec2.zero, s.radius, maxT)
        case let s as RectangleShape: return box(o, d, s.halfExtents, maxT)
        case let s as CapsuleShape:
            let h = max(s.height * 0.5 - s.radius, 0)
            var best: (t: Float, normal: Vec2)?
            for cand in [box(o, d, Vec2(s.radius, h), maxT), circle(o, d, Vec2(0, -h), s.radius, maxT), circle(o, d, Vec2(0, h), s.radius, maxT)] {
                if let c = cand, best == nil || c.t < best!.t { best = c }
            }
            return best
        case let s as SegmentShape: return segment(o, d, s.a, s.b, maxT)
        case let s as ConvexPolygonShape: return polygon(o, d, s, maxT)
        default: return nil
        }
    }

    /// Raio × segmento: a normal aponta contra o raio.
    private static func segment(_ o: Vec2, _ d: Vec2, _ a: Vec2, _ b: Vec2, _ maxT: Float) -> (t: Float, normal: Vec2)? {
        let e = b - a
        let denom = d.x * e.y - d.y * e.x
        guard abs(denom) > 1e-9 else { return nil }   // paralelo
        let ao = a - o
        let t = (ao.x * e.y - ao.y * e.x) / denom
        let s = (ao.x * d.y - ao.y * d.x) / denom
        guard t >= 0, t <= maxT, s >= 0, s <= 1 else { return nil }
        var n = e.orthogonal.normalized
        if n.dot(d) > 0 { n = -n }
        return (t, n)
    }

    /// Raio × polígono convexo (Cyrus–Beck): entra pelo plano mais distante e sai pelo mais próximo.
    private static func polygon(_ o: Vec2, _ d: Vec2, _ s: ConvexPolygonShape, _ maxT: Float) -> (t: Float, normal: Vec2)? {
        let center = s.points.reduce(Vec2.zero, +) / Float(s.points.count)
        var tEnter: Float = 0, tExit = maxT
        var normal = Vec2.zero
        for (i, p) in s.points.enumerated() {
            var n = s.normals[i]
            if n.dot(center - p) > 0 { n = -n }              // normal para fora, qualquer que seja o sentido dos pontos
            let denom = n.dot(d), num = n.dot(p - o)
            if abs(denom) < 1e-9 {
                if num < 0 { return nil }                    // paralelo e fora
            } else {
                let t = num / denom
                if denom < 0 { if t > tEnter { tEnter = t; normal = n } } else { tExit = min(tExit, t) }
                if tEnter > tExit { return nil }
            }
        }
        return (tEnter, tEnter == 0 && normal == .zero ? -d : normal)
    }

    private static func circle(_ o: Vec2, _ d: Vec2, _ c: Vec2, _ r: Float, _ maxT: Float) -> (t: Float, normal: Vec2)? {
        let m = o - c
        let b = m.dot(d), cc = m.dot(m) - r * r
        if cc > 0 && b > 0 { return nil }                   // fora e se afastando
        let disc = b * b - cc
        if disc < 0 { return nil }
        let t = cc <= 0 ? 0 : -b - disc.squareRoot()        // origem dentro: acerta em 0
        guard t >= 0, t <= maxT else { return nil }
        let p = o + d * t
        return (t, cc <= 0 ? -d : (p - c).normalized)
    }

    private static func box(_ o: Vec2, _ d: Vec2, _ h: Vec2, _ maxT: Float) -> (t: Float, normal: Vec2)? {
        var tmin: Float = 0, tmax = maxT
        var normal = Vec2.zero
        for axis in 0..<2 {
            let oa = axis == 0 ? o.x : o.y, da = axis == 0 ? d.x : d.y, ha = axis == 0 ? h.x : h.y
            if abs(da) < 1e-9 {
                if abs(oa) > ha { return nil }
            } else {
                var t1 = (-ha - oa) / da, t2 = (ha - oa) / da
                var n: Float = -1
                if t1 > t2 { swap(&t1, &t2); n = 1 }
                if t1 > tmin { tmin = t1; normal = axis == 0 ? Vec2(n, 0) : Vec2(0, n) }
                tmax = min(tmax, t2)
                if tmin > tmax { return nil }
            }
        }
        return (tmin, tmin == 0 && normal == .zero ? -d : normal)
    }
}

extension PhysicsWorld {
    /// Primeiro corpo atingido pelo raio de `from` a `to` (`nil` se nada). `mask` é comparada com as camadas dos corpos.
    /// Gatilhos não são atingidos; segmentos e polígonos convexos ainda não têm raycast.
    public func raycast(from: SIMD2<Float>, to: SIMD2<Float>, mask: UInt32 = .max, excluding: Set<Entity> = []) -> RayHit? {
        let delta = to - from
        let len = delta.length
        guard len > 1e-9 else { return nil }
        let dir = delta / len
        var best: RayHit?
        for (e, body) in bodies where !excluding.contains(e) && body.layer & mask != 0 {
            for sh in body.shapes where !sh.disabled {
                let xf = body.transform * sh.transform
                let inv = xf.affineInverse
                let lo = inv.xform(from), ld = inv.basisXform(dir)
                let scale = ld.length
                guard scale > 1e-9 else { continue }
                // a distância local pode diferir da do mundo se houver escala; dividimos pela escala do raio
                guard let h = RayShape.hit(sh.shape, origin: lo, dir: ld / scale, maxT: len * scale) else { continue }
                let t = h.t / scale
                if best == nil || t < best!.distance {
                    let n = xf.basisXform(h.normal).normalized
                    best = RayHit(entity: e, point: from + dir * t, normal: n, distance: t)
                }
            }
        }
        return best
    }

    /// Corpos que contêm o ponto.
    public func overlapPoint(_ p: SIMD2<Float>, mask: UInt32 = .max) -> [Entity] {
        let probe = CircleShape(radius: 0.001)
        return overlapShape(probe, Transform2D(origin: p), mask: mask)
    }

    public func overlapCircle(center: SIMD2<Float>, radius: Float, mask: UInt32 = .max) -> [Entity] {
        overlapShape(CircleShape(radius: max(radius, 0.001)), Transform2D(origin: center), mask: mask)
    }

    public func overlapBox(center: SIMD2<Float>, halfExtents: SIMD2<Float>, rotation: Float = 0, mask: UInt32 = .max) -> [Entity] {
        overlapShape(RectangleShape(halfExtents: halfExtents), Transform2D(rotation: rotation, origin: center), mask: mask)
    }

    func overlapShape(_ shape: Shape2D, _ transform: Transform2D, mask: UInt32) -> [Entity] {
        let area = transform.xform(shape.aabb)
        var out: [Entity] = []
        for (e, body) in bodies.sorted(by: { $0.key.index < $1.key.index }) where body.layer & mask != 0 {
            for (i, sh) in body.shapes.enumerated() where !sh.disabled {
                let xf = body.transform * sh.transform
                guard xf.xform(sh.shape.aabb).intersects(area) else { continue }
                _ = i
                if sat2DCalculatePenetration(shape, transform, .zero, sh.shape, xf, .zero, callback: nil) { out.append(e); break }
            }
        }
        return out
    }
}
