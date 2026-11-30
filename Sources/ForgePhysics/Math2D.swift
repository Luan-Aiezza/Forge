// Copyright © 2026 Luan Aiezza.

import Foundation

/// O Godot compila com `real_t = float`: os limiares (`CMP_EPSILON`, margem 0,08) foram ajustados para 32 bits, então
/// o port usa `Float` em tudo para reproduzir o mesmo comportamento numérico.
public typealias Vec2 = SIMD2<Float>

public let cmpEpsilon: Float = 0.00001

public extension SIMD2<Float> {
    var lengthSquared: Float { x * x + y * y }
    var length: Float { lengthSquared.squareRoot() }
    func dot(_ o: Vec2) -> Float { x * o.x + y * o.y }
    func distanceSquared(to o: Vec2) -> Float { (self - o).lengthSquared }

    /// `Vector2::normalized`: o vetor nulo continua nulo (não vira NaN).
    var normalized: Vec2 {
        let l = x * x + y * y
        if l != 0 { let s = l.squareRoot(); return Vec2(x / s, y / s) }
        return self
    }

    /// `Vector2::orthogonal`: gira 90° no sentido de +X para +Y (Y para baixo).
    var orthogonal: Vec2 { Vec2(y, -x) }
    func slide(_ n: Vec2) -> Vec2 { self - n * dot(n) }
    var isZeroApprox: Bool { abs(x) < cmpEpsilon && abs(y) < cmpEpsilon }
    var isZero: Bool { x == 0 && y == 0 }
    /// `Vector2::plane_project(d, p)`: projeta `p` no plano de normal `self` e distância `d`.
    func planeProject(_ d: Float, _ p: Vec2) -> Vec2 { p - self * (dot(p) - d) }
}

/// Como `Transform2D` do Godot: `columns[0]` e `columns[1]` são os eixos X e Y; `columns[2]` é a origem.
public struct Transform2D: Equatable {
    public var c0 = Vec2(1, 0), c1 = Vec2(0, 1), origin = Vec2(0, 0)

    public init() {}
    public init(c0: Vec2, c1: Vec2, origin: Vec2) { self.c0 = c0; self.c1 = c1; self.origin = origin }
    public init(rotation: Float, origin: Vec2 = .zero) {
        let c = cos(rotation), s = sin(rotation)
        c0 = Vec2(c, s); c1 = Vec2(-s, c); self.origin = origin
    }
    public init(origin: Vec2) { self.origin = origin }

    public func basisXform(_ v: Vec2) -> Vec2 {
        Vec2(c0.x * v.x + c1.x * v.y, c0.y * v.x + c1.y * v.y)
    }
    public func xform(_ v: Vec2) -> Vec2 { basisXform(v) + origin }
    public func basisXformInv(_ v: Vec2) -> Vec2 { Vec2(c0.dot(v), c1.dot(v)) }
    public var basisDeterminant: Float { c0.x * c1.y - c0.y * c1.x }

    public var affineInverse: Transform2D {
        let det = basisDeterminant
        guard det != 0 else { return Transform2D() }
        let idet = 1 / det
        var inv = self
        swap(&inv.c0.x, &inv.c1.y)
        inv.c0 *= Vec2(idet, -idet)
        inv.c1 *= Vec2(-idet, idet)
        inv.origin = inv.basisXform(-inv.origin)
        return inv
    }

    public static func * (a: Transform2D, b: Transform2D) -> Transform2D {
        var r = Transform2D()
        r.origin = a.xform(b.origin)
        let x0 = a.c0.x * b.c0.x + a.c1.x * b.c0.y
        let x1 = a.c0.y * b.c0.x + a.c1.y * b.c0.y
        let y0 = a.c0.x * b.c1.x + a.c1.x * b.c1.y
        let y1 = a.c0.y * b.c1.x + a.c1.y * b.c1.y
        r.c0 = Vec2(x0, x1); r.c1 = Vec2(y0, y1)
        return r
    }

    /// `Transform2D::xform(Rect2)`: caixa que envolve os 4 cantos transformados.
    public func xform(_ r: Rect2) -> Rect2 {
        let x = c0 * r.size.x, y = c1 * r.size.y
        let pos = xform(r.position)
        var out = Rect2(position: pos, size: .zero)
        out.expand(to: pos + x); out.expand(to: pos + y); out.expand(to: pos + x + y)
        return out
    }
}

public struct Rect2: Equatable {
    public var position: Vec2
    public var size: Vec2
    public init(position: Vec2, size: Vec2) { self.position = position; self.size = size }

    public var end: Vec2 { position + size }

    public func merge(_ r: Rect2) -> Rect2 {
        let begin = Vec2(min(r.position.x, position.x), min(r.position.y, position.y))
        let e = Vec2(max(r.end.x, end.x), max(r.end.y, end.y))
        return Rect2(position: begin, size: e - begin)
    }

    public func grow(_ amount: Float) -> Rect2 {
        Rect2(position: position - Vec2(repeating: amount), size: size + Vec2(repeating: amount * 2))
    }

    public mutating func expand(to v: Vec2) {
        var begin = position, e = position + size
        if v.x < begin.x { begin.x = v.x }
        if v.y < begin.y { begin.y = v.y }
        if v.x > e.x { e.x = v.x }
        if v.y > e.y { e.y = v.y }
        position = begin; size = e - begin
    }

    public func intersects(_ r: Rect2) -> Bool {
        if position.x >= r.position.x + r.size.x { return false }
        if position.x + size.x <= r.position.x { return false }
        if position.y >= r.position.y + r.size.y { return false }
        if position.y + size.y <= r.position.y { return false }
        return true
    }
}
