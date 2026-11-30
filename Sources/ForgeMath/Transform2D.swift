// Copyright © 2026 Luan Aiezza.

import Foundation

/// Matriz 3×2 (dois eixos + origem), porta de `Transform2D` do Godot. `columns.0` = eixo X, `columns.1` = eixo Y.
public struct Transform2D: Equatable, Sendable {
    public var x: Vector2
    public var y: Vector2
    public var origin: Vector2

    public static let identity = Transform2D()
    public init() { x = Vector2(1, 0); y = Vector2(0, 1); origin = .zero }
    public init(x: Vector2, y: Vector2, origin: Vector2) { self.x = x; self.y = y; self.origin = origin }
    public init(rotation: Float, position: Vector2 = .zero) {
        let c = cosf(rotation), s = sinf(rotation)
        x = Vector2(c, s); y = Vector2(-s, c); origin = position
    }
    public init(rotation: Float, scale: Vector2, skew: Float, position: Vector2) {
        x = Vector2(cosf(rotation) * scale.x, sinf(rotation) * scale.x)
        y = Vector2(-sinf(rotation + skew) * scale.y, cosf(rotation + skew) * scale.y)
        origin = position
    }

    public var determinant: Float { x.x * y.y - x.y * y.x }

    public func xform(_ v: Vector2) -> Vector2 { Vector2(tdotx(v) + origin.x, tdoty(v) + origin.y) }
    private func tdotx(_ v: Vector2) -> Float { x.x * v.x + y.x * v.y }
    private func tdoty(_ v: Vector2) -> Float { x.y * v.x + y.y * v.y }
    /// Só a parte linear (direções, não posições).
    public func basisXform(_ v: Vector2) -> Vector2 { Vector2(tdotx(v), tdoty(v)) }
    public func basisXformInv(_ v: Vector2) -> Vector2 { Vector2(x.dot(v), y.dot(v)) }
    public func xformInv(_ v: Vector2) -> Vector2 { basisXformInv(v - origin) }

    /// Inversa só para rotação (sem escala): transposta. Use `affineInverse` com escala.
    public var inverse: Transform2D {
        var t = self
        swap(&t.x.y, &t.y.x)
        t.origin = t.basisXform(-origin)
        return t
    }

    public var affineInverse: Transform2D {
        let det = determinant
        let idet = 1 / det
        var t = self
        swap(&t.x.x, &t.y.y)
        t.x *= Vector2(idet, -idet)
        t.y *= Vector2(-idet, idet)
        t.origin = t.basisXform(-origin)
        return t
    }

    public var rotation: Float { atan2f(x.y, x.x) }
    public var scale: Vector2 {
        let sign: Float = determinant > 0 ? 1 : (determinant < 0 ? -1 : 0)
        return Vector2(x.length, sign * y.length)
    }
    public var skew: Float {
        let sign: Float = determinant > 0 ? 1 : (determinant < 0 ? -1 : 0)
        return acosf(x.normalized.dot(y.normalized * sign)) - Float.pi * 0.5
    }

    public mutating func setRotation(_ r: Float) {
        let sc = scale
        let c = cosf(r), s = sinf(r)
        x = Vector2(c, s); y = Vector2(-s, c)
        setScale(sc)
    }
    public mutating func setScale(_ s: Vector2) {
        x = x.normalized * s.x
        y = y.normalized * s.y
    }

    public func rotated(_ a: Float) -> Transform2D { Transform2D(rotation: a) * self }
    public func scaled(_ s: Vector2) -> Transform2D {
        var t = self
        t.x *= Vector2(s.x, s.y); t.y *= Vector2(s.x, s.y); t.origin *= s
        return t
    }
    public func translatedLocal(_ v: Vector2) -> Transform2D { var t = self; t.origin += basisXform(v); return t }
    public func translated(_ v: Vector2) -> Transform2D { var t = self; t.origin += v; return t }

    public var orthonormalized: Transform2D {
        var t = self
        let nx = x.normalized
        var ny = y - nx * nx.dot(y)
        ny = ny.normalized
        t.x = nx; t.y = ny
        return t
    }

    /// `a * b`: aplica `b` primeiro, depois `a` (como no Godot).
    public static func * (a: Transform2D, b: Transform2D) -> Transform2D {
        Transform2D(x: a.basisXform(b.x), y: a.basisXform(b.y), origin: a.xform(b.origin))
    }

    public static func *= (a: inout Transform2D, b: Transform2D) { a = a * b }

    public func isEqualApprox(_ o: Transform2D) -> Bool { x.isEqualApprox(o.x) && y.isEqualApprox(o.y) && origin.isEqualApprox(o.origin) }
    public var isFinite: Bool { x.x.isFinite && x.y.isFinite && y.x.isFinite && y.y.isFinite && origin.x.isFinite && origin.y.isFinite }

    /// Retângulo envolvente do retângulo transformado.
    public func xform(_ r: Rect2) -> Rect2 {
        let p0 = xform(r.position), p1 = xform(Vector2(r.position.x + r.size.x, r.position.y))
        let p2 = xform(Vector2(r.position.x, r.position.y + r.size.y)), p3 = xform(r.end)
        var out = Rect2(position: p0, size: .zero)
        for p in [p1, p2, p3] { out = out.expanded(toInclude: p) }
        return out
    }

    /// Interpolação como `interpolate_with` do Godot: rotação e inclinação pelo caminho curto, escala e origem lineares.
    public func interpolated(with o: Transform2D, _ t: Float) -> Transform2D {
        Transform2D(rotation: FMath.lerpAngle(rotation, o.rotation, t), scale: scale.lerp(to: o.scale, t),
                    skew: FMath.lerpAngle(skew, o.skew, t), position: origin.lerp(to: o.origin, t))
    }
}
