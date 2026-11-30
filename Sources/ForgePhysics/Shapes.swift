// Copyright © 2026 Luan Aiezza.

import Foundation

/// Mesma ordem de `PhysicsServer2DEnums::ShapeType`; a tabela do SAT indexa por `rawValue - 2`.
public enum ShapeType: Int, Comparable {
    case segment = 2, circle, rectangle, capsule, convexPolygon
    public static func < (a: ShapeType, b: ShapeType) -> Bool { a.rawValue < b.rawValue }
}

public struct Supports {
    public var points: (Vec2, Vec2) = (.zero, .zero)
    public var count = 0
    subscript(i: Int) -> Vec2 {
        get { i == 0 ? points.0 : points.1 }
        set { if i == 0 { points.0 = newValue } else { points.1 = newValue } }
    }
}

/// Forma convexa do GodotPhysics2D. As funções seguem `modules/godot_physics_2d/godot_shape_2d.{h,cpp}`.
public class Shape2D {
    /// `segment_is_valid_support_threshold` e o seno correspondente (`godot_shape_2d.h:44-46`).
    static let supportThreshold: Float = 0.99998
    static let supportThresholdLower = (1 - supportThreshold * supportThreshold).squareRoot()

    public private(set) var aabb = Rect2(position: .zero, size: .zero)
    public var type: ShapeType { fatalError("abstract") }
    public var allowsOneWayCollision: Bool { true }

    func configure(_ r: Rect2) { aabb = r }
    func projectRange(_ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) { fatalError("abstract") }
    func supports(_ normal: Vec2) -> Supports { fatalError("abstract") }

    /// `DEFAULT_PROJECT_RANGE_CAST`: união da projeção no início e no fim do movimento.
    func projectRangeCast(_ cast: Vec2, _ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) {
        let a = projectRange(normal, t)
        var ofs = t
        ofs.origin += cast
        let b = projectRange(normal, ofs)
        return (min(a.min, b.min), max(a.max, b.max))
    }

    /// `get_supports_transformed_cast` (`godot_shape_2d.h:87-123`).
    func supportsTransformedCast(_ cast: Vec2, _ normal: Vec2, _ xf: Transform2D) -> Supports {
        var s = supports(xf.basisXformInv(normal).normalized)
        for i in 0..<s.count { s[i] = xf.xform(s[i]) }
        if s.count == 1 {
            if abs(normal.dot(cast.normalized)) < Self.supportThresholdLower {
                s.count = 2
                s[1] = s[0] + cast
            } else if cast.dot(normal) > 0 {
                s[0] += cast
            }
        } else {
            if abs(normal.dot(cast.normalized)) < Self.supportThresholdLower {
                if (s[1] - s[0]).dot(cast) > 0 { s[1] += cast } else { s[0] += cast }
            } else if cast.dot(normal) > 0 {
                s[0] += cast
                s[1] += cast
            }
        }
        return s
    }
}

public final class SegmentShape: Shape2D {
    public let a: Vec2, b: Vec2
    /// Não normalizado, como no Godot (`set_data`: `n = (b - a).orthogonal()`).
    public let n: Vec2

    public init(a: Vec2, b: Vec2) {
        self.a = a; self.b = b; n = (b - a).orthogonal
        super.init()
        var r = Rect2(position: a, size: .zero)
        r.expand(to: b)
        if r.size.x == 0 { r.size.x = 0.001 }
        if r.size.y == 0 { r.size.y = 0.001 }
        configure(r)
    }

    public override var type: ShapeType { .segment }
    func xformedNormal(_ xf: Transform2D) -> Vec2 { (xf.xform(b) - xf.xform(a)).normalized.orthogonal }

    override func projectRange(_ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) {
        var hi = normal.dot(t.xform(a)), lo = normal.dot(t.xform(b))
        if hi < lo { swap(&hi, &lo) }
        return (lo, hi)
    }

    override func supports(_ normal: Vec2) -> Supports {
        var s = Supports()
        if abs(normal.dot(n)) > Self.supportThreshold {
            s[0] = a; s[1] = b; s.count = 2
            return s
        }
        s[0] = normal.dot(b - a) > 0 ? b : a
        s.count = 1
        return s
    }
}

public final class CircleShape: Shape2D {
    public let radius: Float
    public init(radius: Float) {
        self.radius = radius
        super.init()
        configure(Rect2(position: Vec2(-radius, -radius), size: Vec2(radius * 2, radius * 2)))
    }
    public override var type: ShapeType { .circle }

    override func projectRange(_ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) {
        let d = normal.dot(t.origin)
        let scale = t.basisXformInv(normal).length
        return (d - radius * scale, d + radius * scale)
    }

    override func supports(_ normal: Vec2) -> Supports {
        var s = Supports(); s.count = 1; s[0] = normal * radius
        return s
    }
}

public final class RectangleShape: Shape2D {
    public let halfExtents: Vec2
    public init(halfExtents: Vec2) {
        self.halfExtents = halfExtents
        super.init()
        configure(Rect2(position: -halfExtents, size: halfExtents * 2))
    }
    public override var type: ShapeType { .rectangle }

    override func projectRange(_ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) {
        var hi: Float = -1e20, lo: Float = 1e20
        for i in 0..<4 {
            let corner = Vec2(Float((i & 1) * 2 - 1) * halfExtents.x, Float((i >> 1) * 2 - 1) * halfExtents.y)
            let d = normal.dot(t.xform(corner))
            if d > hi { hi = d }
            if d < lo { lo = d }
        }
        return (lo, hi)
    }

    override func supports(_ normal: Vec2) -> Supports {
        var s = Supports()
        for i in 0..<2 {
            var ag = Vec2.zero
            ag[i] = 1
            let dp = ag.dot(normal)
            if abs(dp) <= Self.supportThreshold { continue }
            let sgn: Float = dp > 0 ? 1 : -1
            s.count = 2
            var p0 = Vec2.zero, p1 = Vec2.zero
            p0[i] = halfExtents[i] * sgn; p0[i ^ 1] = halfExtents[i ^ 1]
            p1[i] = halfExtents[i] * sgn; p1[i ^ 1] = -halfExtents[i ^ 1]
            s[0] = p0; s[1] = p1
            return s
        }
        s.count = 1
        s[0] = Vec2(normal.x < 0 ? -halfExtents.x : halfExtents.x, normal.y < 0 ? -halfExtents.y : halfExtents.y)
        return s
    }

    func circleAxis(_ xf: Transform2D, _ inv: Transform2D, _ circle: Vec2) -> Vec2 {
        let local = inv.xform(circle)
        let he = Vec2(local.x < 0 ? -halfExtents.x : halfExtents.x, local.y < 0 ? -halfExtents.y : halfExtents.y)
        return (xf.xform(he) - circle).normalized
    }

    func boxAxis(_ xf: Transform2D, _ inv: Transform2D, _ other: RectangleShape, _ xfB: Transform2D, _ invB: Transform2D) -> Vec2 {
        let la = inv.xform(xfB.origin)
        let heA = Vec2(la.x < 0 ? -halfExtents.x : halfExtents.x, la.y < 0 ? -halfExtents.y : halfExtents.y)
        let a = xf.xform(heA)
        let lb = invB.xform(xf.origin)
        let heB = Vec2(lb.x < 0 ? -other.halfExtents.x : other.halfExtents.x, lb.y < 0 ? -other.halfExtents.y : other.halfExtents.y)
        let b = xfB.xform(heB)
        return (a - b).normalized
    }
}

/// `height` inclui as duas semiesferas (como `CapsuleShape2D` do Godot).
public final class CapsuleShape: Shape2D {
    public let radius: Float, height: Float
    public init(radius: Float, height: Float) {
        self.radius = radius; self.height = height
        super.init()
        configure(Rect2(position: Vec2(-radius, -height * 0.5), size: Vec2(radius * 2, height)))
    }
    public override var type: ShapeType { .capsule }

    override func projectRange(_ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) {
        var n = t.basisXformInv(normal).normalized
        let h = height * 0.5 - radius
        n *= radius
        n.y += n.y > 0 ? h : -h
        var hi = normal.dot(t.xform(n)), lo = normal.dot(t.xform(-n))
        if hi < lo { swap(&hi, &lo) }
        return (lo, hi)
    }

    override func supports(_ normal: Vec2) -> Supports {
        var s = Supports()
        var n = normal
        let h = height * 0.5 - radius
        if h > 0, abs(n.x) > Self.supportThreshold {
            n.y = 0
            n.x = (n.x < 0 ? -1 : 1) * radius
            s.count = 2
            s[0] = n; s[0].y += h
            s[1] = n; s[1].y -= h
        } else {
            n *= radius
            n.y += n.y > 0 ? h : -h
            s.count = 1
            s[0] = n
        }
        return s
    }
}

public final class ConvexPolygonShape: Shape2D {
    public let points: [Vec2]
    /// Normal do segmento que sai de cada ponto até o próximo.
    public let normals: [Vec2]

    public init(points: [Vec2]) {
        precondition(!points.isEmpty)
        self.points = points
        normals = points.indices.map { i in (points[(i + 1) % points.count] - points[i]).orthogonal.normalized }
        super.init()
        var r = Rect2(position: points[0], size: .zero)
        for p in points.dropFirst() { r.expand(to: p) }
        configure(r)
    }
    public override var type: ShapeType { .convexPolygon }

    func xformedSegmentNormal(_ xf: Transform2D, _ i: Int) -> Vec2 {
        let a = points[i]
        let b = points[i + 1 == points.count ? 0 : i + 1]
        return (xf.xform(b) - xf.xform(a)).normalized.orthogonal
    }

    override func projectRange(_ normal: Vec2, _ t: Transform2D) -> (min: Float, max: Float) {
        var lo = normal.dot(t.xform(points[0])), hi = lo
        for p in points.dropFirst() {
            let d = normal.dot(t.xform(p))
            if d > hi { hi = d }
            if d < lo { lo = d }
        }
        return (lo, hi)
    }

    override func supports(_ normal: Vec2) -> Supports {
        var s = Supports()
        var idx = -1
        var d: Float = -1e10
        for i in points.indices {
            let ld = normal.dot(points[i])
            if ld > d { idx = i; d = ld }
            if normals[i].dot(normal) > Self.supportThreshold {
                s.count = 2
                s[0] = points[i]
                s[1] = points[(i + 1) % points.count]
                return s
            }
        }
        s.count = 1
        s[0] = points[idx]
        return s
    }
}
