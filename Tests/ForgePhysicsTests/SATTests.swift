// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgePhysics

// MARK: - Independent oracle: Double polygons + simple SAT

private typealias Point2D = SIMD2<Double>

private struct RNG {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state }
    mutating func unit() -> Float { Float(next() % 1_000_000) / 1_000_000 }
    mutating func range(_ lo: Float, _ hi: Float) -> Float { lo + unit() * (hi - lo) }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
}

/// Description of a test shape, used to create the `Shape2D` and the oracle polygon.
private enum Spec {
    case segment(Vec2, Vec2)
    case circle(Float)
    case rectangle(Vec2)
    case capsule(radius: Float, height: Float)
    case convex([Vec2])

    func make() -> Shape2D {
        switch self {
        case .segment(let a, let b): return SegmentShape(a: a, b: b)
        case .circle(let r): return CircleShape(radius: r)
        case .rectangle(let h): return RectangleShape(halfExtents: h)
        case .capsule(let r, let h): return CapsuleShape(radius: r, height: h)
        case .convex(let pts): return ConvexPolygonShape(points: pts)
        }
    }

    /// Polygon (counter-clockwise in local coordinates) approximating the shape; circles with 120 sides and capsules with 2×61 points (shape error < 0.01 px).
    func polygon(_ t: Transform2D) -> [Point2D] {
        func x(_ p: Point2D) -> Point2D {
            let o = t.xform(Vec2(Float(p.x), Float(p.y)))      // same (Float) matrix as the SAT: only the geometry is independent
            return Point2D(Double(o.x), Double(o.y))
        }
        switch self {
        case .segment(let a, let b): return [x(Point2D(Double(a.x), Double(a.y))), x(Point2D(Double(b.x), Double(b.y)))]
        case .circle(let r):
            return (0..<120).map { i in let a = Double(i) / 120 * 2 * .pi; return x(Point2D(cos(a), sin(a)) * Double(r)) }
        case .rectangle(let h):
            let hx = Double(h.x), hy = Double(h.y)
            return [x(Point2D(-hx, -hy)), x(Point2D(hx, -hy)), x(Point2D(hx, hy)), x(Point2D(-hx, hy))]
        case .capsule(let r, let height):
            let r = Double(r), h = Double(height) * 0.5 - r
            var pts: [Point2D] = []
            for i in 0...60 { let a = Double(i) / 60 * .pi; pts.append(x(Point2D(cos(a), -sin(a)) * r + Point2D(0, -h))) }   // top arc
            for i in 0...60 { let a = Double(i) / 60 * .pi; pts.append(x(Point2D(-cos(a), sin(a)) * r + Point2D(0, h))) }   // bottom arc
            return pts
        case .convex(let pts): return pts.map { x(Point2D(Double($0.x), Double($0.y))) }
        }
    }
}

private func axes(of poly: [Point2D]) -> [Point2D] {
    var out: [Point2D] = []
    for i in poly.indices {
        let e = poly[(i + 1) % poly.count] - poly[i]
        let l = (e.x * e.x + e.y * e.y).squareRoot()
        if l > 1e-12 { out.append(Point2D(e.y, -e.x) / l) }
    }
    return out
}

private func project(_ poly: [Point2D], _ axis: Point2D) -> (Double, Double) {
    var lo = Double.infinity, hi = -Double.infinity
    for p in poly { let d = p.x * axis.x + p.y * axis.y; lo = min(lo, d); hi = max(hi, d) }
    return (lo, hi)
}

/// Minimum penetration depth (SAT in Double); `<= 0` if separated or merely touching.
private func oracleDepth(_ a: [Point2D], _ b: [Point2D]) -> Double {
    var best = Double.infinity
    for axis in axes(of: a) + axes(of: b) {
        let (minA, maxA) = project(a, axis), (minB, maxB) = project(b, axis)
        let overlap = min(maxA - minB, maxB - minA)
        if overlap <= 0 { return overlap }
        best = min(best, overlap)
    }
    return best
}

private func segmentDistance(_ p: Point2D, _ q: Point2D, _ r: Point2D, _ s: Point2D) -> Double {
    func pointSeg(_ pt: Point2D, _ a: Point2D, _ b: Point2D) -> Double {
        let ab = b - a
        let l2 = ab.x * ab.x + ab.y * ab.y
        let t = l2 == 0 ? 0 : max(0, min(1, ((pt - a).x * ab.x + (pt - a).y * ab.y) / l2))
        let c = a + ab * t
        let d = pt - c
        return (d.x * d.x + d.y * d.y).squareRoot()
    }
    return min(pointSeg(p, r, s), pointSeg(q, r, s), pointSeg(r, p, q), pointSeg(s, p, q))
}

/// Distance between disjoint convex polygons.
private func oracleDistance(_ a: [Point2D], _ b: [Point2D]) -> Double {
    var best = Double.infinity
    for i in a.indices {
        for j in b.indices {
            best = min(best, segmentDistance(a[i], a[(i + 1) % a.count], b[j], b[(j + 1) % b.count]))
        }
    }
    return best
}

private func randomSpec(_ rng: inout RNG) -> Spec {
    switch rng.int(5) {
    case 0:
        let a = Vec2(rng.range(-30, 30), rng.range(-30, 30))
        return .segment(a, a + Vec2(rng.range(10, 50), rng.range(-30, 30)))
    case 1: return .circle(rng.range(5, 25))
    case 2: return .rectangle(Vec2(rng.range(5, 30), rng.range(5, 30)))
    case 3:
        let r = rng.range(5, 15)
        return .capsule(radius: r, height: r * 2 + rng.range(2, 30))
    default:
        let n = 3 + rng.int(5)
        let r = rng.range(10, 30)
        // convex polygon: points on a circle with increasing angles and equal radii (always convex)
        var angles = (0..<n).map { _ in rng.range(0, 2 * .pi) }.sorted()
        for i in 1..<angles.count where angles[i] - angles[i - 1] < 0.4 { angles[i] = angles[i - 1] + 0.4 }
        if angles.last! - angles.first! > 2 * .pi - 0.4 { angles = (0..<n).map { Float($0) / Float(n) * 2 * .pi } }
        return .convex(angles.map { Vec2(cos($0), sin($0)) * r })
    }
}

private func randomTransform(_ rng: inout RNG, spread: Float) -> Transform2D {
    Transform2D(rotation: rng.range(0, 2 * .pi), origin: Vec2(rng.range(-spread, spread), rng.range(-spread, spread)))
}

private func deepestContact(_ a: Shape2D, _ ta: Transform2D, _ b: Shape2D, _ tb: Transform2D, margin: Float = 0) -> (collided: Bool, a: Vec2, b: Vec2) {
    var best: (Vec2, Vec2)?
    let collided = sat2DCalculatePenetration(a, ta, .zero, b, tb, .zero, callback: { pa, pb in
        if best == nil || (pa - pb).lengthSquared > (best!.0 - best!.1).lengthSquared { best = (pa, pb) }
    }, marginA: margin)
    return (collided, best?.0 ?? .zero, best?.1 ?? .zero)
}

@Suite struct SATDifferentialTests {
    @Test func collisionAgreesWithAnIndependentPolygonSATForEveryShapePair() {
        var rng = RNG(1)
        var checked = 0, collisions = 0
        for _ in 0..<4000 {
            let sa = randomSpec(&rng), sb = randomSpec(&rng)
            let ta = randomTransform(&rng, spread: 20), tb = randomTransform(&rng, spread: 60)
            let depth = oracleDepth(sa.polygon(ta), sb.polygon(tb))
            if abs(depth) < 0.05 { continue }                    // nearly tangent: ambiguous between Float and Double
            if case .segment = sa, case .segment = sb { continue } // two segments only "collide" if they cross; not the focus
            let contact = deepestContact(sa.make(), ta, sb.make(), tb)
            #expect(contact.collided == (depth > 0), "\(sa) × \(sb): oracle \(depth), SAT \(contact.collided)")
            checked += 1
            if depth > 0 { collisions += 1 }
        }
        #expect(checked > 3000 && collisions > 600, "coverage: \(checked) cases, \(collisions) collisions")
    }

    @Test func theDeepestContactIsTheMinimumTranslationThatSeparatesTheShapes() {
        var rng = RNG(2)
        var checked = 0
        for _ in 0..<6000 {
            let sa = randomSpec(&rng), sb = randomSpec(&rng)
            if case .segment = sa { continue }
            if case .segment = sb { continue }                   // segments have zero thickness: depth only within the margin
            let ta = randomTransform(&rng, spread: 15), tb = randomTransform(&rng, spread: 25)
            let polyA = sa.polygon(ta), polyB = sb.polygon(tb)
            let depth = oracleDepth(polyA, polyB)
            if depth < 0.5 { continue }
            let contact = deepestContact(sa.make(), ta, sb.make(), tb)
            guard contact.collided else { Issue.record("should collide: \(sa) × \(sb) depth \(depth)"); continue }
            // Godot convention: moving A by (b − a) resolves the penetration.
            let t = contact.b - contact.a
            let length = Double(t.length)
            #expect(abs(length - depth) < max(0.05, depth * 0.01), "\(sa) × \(sb): SAT depth \(length), oracle \(depth)")
            var moved = ta
            moved.origin += t
            #expect(oracleDepth(sa.polygon(moved), polyB) < 0.05, "moving A by (b − a) should separate: \(sa) × \(sb)")
            var partial = ta
            partial.origin += t * 0.9
            #expect(oracleDepth(sa.polygon(partial), polyB) > 0, "90% of the displacement should still penetrate")
            checked += 1
        }
        #expect(checked > 1000, "coverage: \(checked)")
    }

    @Test func marginMakesTheShapesCollideExactlyWithinTheMarginDistance() {
        var rng = RNG(3)
        var checked = 0
        for _ in 0..<3000 {
            let sa = randomSpec(&rng), sb = randomSpec(&rng)
            let ta = randomTransform(&rng, spread: 20), tb = randomTransform(&rng, spread: 70)
            let polyA = sa.polygon(ta), polyB = sb.polygon(tb)
            if oracleDepth(polyA, polyB) > 0 { continue }        // separated only
            let distance = oracleDistance(polyA, polyB)
            let margin = rng.range(1, 6)
            if abs(distance - Double(margin)) < 0.1 { continue }
            let contact = deepestContact(sa.make(), ta, sb.make(), tb, margin: margin)
            #expect(contact.collided == (distance < Double(margin)), "\(sa) × \(sb): distance \(distance), margin \(margin), SAT \(contact.collided)")
            checked += 1
        }
        #expect(checked > 1500, "coverage: \(checked)")
    }

    @Test func swappingTheShapesFlipsTheContactAndKeepsTheDepth() {
        var rng = RNG(4)
        var checked = 0
        for _ in 0..<3000 {
            let sa = randomSpec(&rng), sb = randomSpec(&rng)
            if case .segment = sa { continue }
            if case .segment = sb { continue }
            let ta = randomTransform(&rng, spread: 15), tb = randomTransform(&rng, spread: 25)
            let ab = deepestContact(sa.make(), ta, sb.make(), tb)
            let ba = deepestContact(sb.make(), tb, sa.make(), ta)
            #expect(ab.collided == ba.collided)
            guard ab.collided, oracleDepth(sa.polygon(ta), sb.polygon(tb)) > 0.5 else { continue }
            #expect(abs((ab.b - ab.a).length - (ba.b - ba.a).length) < 0.05)
            #expect((ab.b - ab.a).dot(ba.b - ba.a) < 0, "the directions must be opposite")
            checked += 1
        }
        #expect(checked > 600)
    }

    @Test func sweptCastBracketsTheTrueFirstContactFraction() {
        var rng = RNG(5)
        var checked = 0
        for _ in 0..<2500 {
            let sa = randomSpec(&rng), sb = randomSpec(&rng)
            if case .segment = sa { continue }
            let ta = randomTransform(&rng, spread: 10)
            let tb = randomTransform(&rng, spread: 90)
            let motion = Vec2(rng.range(-150, 150), rng.range(-150, 150))
            guard motion.length > 20 else { continue }
            let polyA0 = sa.polygon(ta), polyB = sb.polygon(tb)
            if oracleDepth(polyA0, polyB) > -0.5 { continue }        // starts clearly separated

            // First-contact fraction: coarse sweep (300 steps) + bisection with the oracle.
            func overlaps(_ f: Double) -> Bool {
                var t = ta
                t.origin += motion * Float(f)
                return oracleDepth(sa.polygon(t), polyB) > 0
            }
            var first: Double?
            var previous = 0.0
            for i in 0...300 where overlaps(Double(i) / 300) { first = Double(i) / 300; break; }
            guard var f = first, f > 0.01, f < 0.99 else { continue }
            // Refines between the last free step and the first overlapping one by bisection with the oracle.
            previous = f - 1.0 / 300
            var hiF = f
            for _ in 0..<20 { let mid = (previous + hiF) / 2; if overlaps(mid) { hiF = mid } else { previous = mid } }
            f = hiF
            let lo = previous

            let space = Space()
            let target = space.addBody(.static, shapes: [ShapeInstance(sb.make())])
            target.transform = tb
            let body = space.addBody(.kinematic, shapes: [ShapeInstance(sa.make())])
            body.transform = ta
            body.mask = 1; target.layer = 1
            var result = MotionResult()
            let collided = space.testBodyMotion(body, MotionParameters(from: ta, motion: motion, margin: 0.08), result: &result)
            #expect(collided, "\(sa) × \(sb): oracle says it collides at \(f)")
            #expect(Double(result.collisionSafeFraction) <= lo + 0.003, "safe \(result.collisionSafeFraction) > contact \(f)")
            #expect(Double(result.collisionUnsafeFraction) >= f - 0.003, "unsafe \(result.collisionUnsafeFraction) < contact \(f)")
            #expect(Double(result.collisionUnsafeFraction - result.collisionSafeFraction) <= 1.0 / 128 + 1e-4, "8-step bisection")
            checked += 1
        }
        #expect(checked > 200, "coverage: \(checked)")
    }
}
