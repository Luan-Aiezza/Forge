// Copyright © 2026 Luan Aiezza.

import Foundation

/// Callback de contato: `(pontoA, pontoB)`, com B penetrando em A (`A − B` aponta de B para A).
public typealias ContactCallback = (Vec2, Vec2) -> Void

/// Eixo separador reaproveitado entre chamadas (`Vector2 *sep_axis` do Godot).
public final class SepAxis {
    public var value: Vec2
    public init(_ v: Vec2 = .zero) { value = v }
}

/// Port de `_CollectorCallback2D` e das funções de contato (`godot_collision_solver_2d_sat.cpp:33-162`).
final class Collector {
    var callback: ContactCallback?
    var swap = false
    var collided = false
    var normal = Vec2.zero
    var sepAxis: SepAxis?

    func call(_ a: Vec2, _ b: Vec2) {
        if swap { callback?(b, a) } else { callback?(a, b) }
    }
}

private func closestPointToSegmentUncapped(_ point: Vec2, _ a: Vec2, _ b: Vec2) -> Vec2 {
    let p = point - a, n = b - a
    let l2 = n.lengthSquared
    if l2 < 1e-20 { return a }
    return a + n * (n.dot(p) / l2)
}

private func generateContactsPointPoint(_ a: [Vec2], _ b: [Vec2], _ c: Collector) { c.call(a[0], b[0]) }

private func generateContactsPointEdge(_ a: [Vec2], _ b: [Vec2], _ c: Collector) {
    c.call(a[0], closestPointToSegmentUncapped(a[0], b[0], b[1]))
}

private func generateContactsEdgeEdge(_ pa: [Vec2], _ pb: [Vec2], _ c: Collector) {
    let n = c.normal
    let t = n.orthogonal
    let dA = n.dot(pa[0]), dB = n.dot(pb[0])
    var dvec: [(a: Bool, idx: Int, d: Float)] = [
        (true, 0, t.dot(pa[0])), (true, 1, t.dot(pa[1])), (false, 0, t.dot(pb[0])), (false, 1, t.dot(pb[1])),
    ]
    // Ordenação estável crescente por `d` (o Godot usa SortArray sobre 4 elementos).
    dvec = dvec.enumerated().sorted { ($0.element.d, $0.offset) < ($1.element.d, $1.offset) }.map(\.element)
    for i in 1...2 {
        if dvec[i].a {
            let a = pa[dvec[i].idx]
            let b = n.planeProject(dB, a)
            if n.dot(a) > n.dot(b) - cmpEpsilon { continue }
            c.call(a, b)
        } else {
            let b = pb[dvec[i].idx]
            let a = n.planeProject(dA, b)
            if n.dot(a) > n.dot(b) - cmpEpsilon { continue }
            c.call(a, b)
        }
    }
}

private func generateContactsFromSupports(_ sa: Supports, _ sb: Supports, _ c: Collector) {
    var pointsA = (0..<sa.count).map { sa[$0] }
    var pointsB = (0..<sb.count).map { sb[$0] }
    if pointsA.count > pointsB.count {
        c.swap.toggle()
        c.normal = -c.normal
        swap(&pointsA, &pointsB)
    }
    switch (min(pointsA.count, 2), min(pointsB.count, 2)) {
    case (1, 1): generateContactsPointPoint(pointsA, pointsB, c)
    case (1, 2): generateContactsPointEdge(pointsA, pointsB, c)
    case (2, 2): generateContactsEdgeEdge(pointsA, pointsB, c)
    default: break    // (2, 1) não existe na tabela do Godot (tabela[1][0] = nullptr)
    }
}

/// `SeparatorAxisTest2D<ShapeA, ShapeB, castA, castB, withMargin>` com as três flags em tempo de execução.
struct SeparatorAxisTest {
    let shapeA: Shape2D, shapeB: Shape2D
    let transformA: Transform2D, transformB: Transform2D
    let castA: Bool, castB: Bool, withMargin: Bool
    let motionA: Vec2, motionB: Vec2
    let marginA: Float, marginB: Float
    let collector: Collector
    var bestDepth: Float = 1e15
    var bestAxis = Vec2.zero

    mutating func testPreviousAxis() -> Bool {
        if let sep = collector.sepAxis, !sep.value.isZero { return testAxis(sep.value) }
        return true
    }

    mutating func testCast() -> Bool {
        if castA {
            let na = motionA.normalized
            if !testAxis(na) { return false }
            if !testAxis(na.orthogonal) { return false }
        }
        if castB {
            let nb = motionB.normalized
            if !testAxis(nb) { return false }
            if !testAxis(nb.orthogonal) { return false }
        }
        return true
    }

    mutating func testAxis(_ pAxis: Vec2) -> Bool {
        var axis = pAxis
        if abs(axis.x) < cmpEpsilon && abs(axis.y) < cmpEpsilon { axis = Vec2(0, 1) }   // eixo "para cima" arbitrário

        var (minA, maxA) = castA ? shapeA.projectRangeCast(motionA, axis, transformA) : shapeA.projectRange(axis, transformA)
        var (minB, maxB) = castB ? shapeB.projectRangeCast(motionB, axis, transformB) : shapeB.projectRange(axis, transformB)

        if withMargin {
            minA -= marginA; maxA += marginA
            minB -= marginB; maxB += marginB
        }

        minB -= (maxA - minA) * 0.5
        maxB += (maxA - minA) * 0.5

        var dmin = minB - (minA + maxA) * 0.5
        let dmax = maxB - (minA + maxA) * 0.5

        if dmin > 0 || dmax < 0 {
            collector.sepAxis?.value = axis
            return false
        }

        dmin = abs(dmin)
        if dmax < dmin {
            if dmax < bestDepth { bestDepth = dmax; bestAxis = axis }
        } else if dmin < bestDepth {
            bestDepth = dmin
            bestAxis = -axis           // mantém como eixo de A
        }
        return true
    }

    /// `TEST_POINT`: devolve `true` se algum eixo separa (e a função deve retornar).
    mutating func testPoint(_ a: Vec2, _ b: Vec2) -> Bool {
        if !testAxis((a - b).normalized) { return true }
        if castA, !testAxis((a + motionA - b).normalized) { return true }
        if castB, !testAxis((a - (b + motionB)).normalized) { return true }
        if castA, castB, !testAxis((a + motionA - (b + motionB)).normalized) { return true }
        return false
    }

    func generateContacts() {
        if bestAxis.isZero { return }
        collector.collided = true
        if collector.callback == nil { return }

        var sa: Supports
        if castA {
            sa = shapeA.supportsTransformedCast(motionA, -bestAxis, transformA)
        } else {
            sa = shapeA.supports(transformA.basisXformInv(-bestAxis).normalized)
            for i in 0..<sa.count { sa[i] = transformA.xform(sa[i]) }
        }
        if withMargin { for i in 0..<sa.count { sa[i] += -bestAxis * marginA } }

        var sb: Supports
        if castB {
            sb = shapeB.supportsTransformedCast(motionB, bestAxis, transformB)
        } else {
            sb = shapeB.supports(transformB.basisXformInv(bestAxis).normalized)
            for i in 0..<sb.count { sb[i] = transformB.xform(sb[i]) }
        }
        if withMargin { for i in 0..<sb.count { sb[i] += bestAxis * marginB } }

        collector.normal = bestAxis
        generateContactsFromSupports(sa, sb, collector)
        if let sep = collector.sepAxis, !sep.value.isZero { sep.value = .zero }    // invalida o eixo anterior
    }
}

struct SATArgs {
    var ta: Transform2D, tb: Transform2D
    var motionA: Vec2, motionB: Vec2
    var marginA: Float, marginB: Float
    var castA: Bool, castB: Bool, withMargin: Bool
    var collector: Collector

    func separator(_ a: Shape2D, _ b: Shape2D) -> SeparatorAxisTest {
        SeparatorAxisTest(
            shapeA: a, shapeB: b, transformA: ta, transformB: tb, castA: castA, castB: castB, withMargin: withMargin,
            motionA: motionA, motionB: motionB, marginA: marginA, marginB: marginB, collector: collector)
    }
}

// MARK: - pares (na ordem e com os eixos exatos do Godot)

private func segmentSegment(_ a: SegmentShape, _ b: SegmentShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(a.xformedNormal(g.ta)) || !s.testAxis(b.xformedNormal(g.tb)) { return }
    if g.withMargin {
        if s.testPoint(g.ta.xform(a.a), g.tb.xform(b.a)) { return }
        if s.testPoint(g.ta.xform(a.a), g.tb.xform(b.b)) { return }
        if s.testPoint(g.ta.xform(a.b), g.tb.xform(b.a)) { return }
        if s.testPoint(g.ta.xform(a.b), g.tb.xform(b.b)) { return }
    }
    s.generateContacts()
}

private func segmentCircle(_ a: SegmentShape, _ b: CircleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis((g.ta.xform(a.b) - g.ta.xform(a.a)).normalized.orthogonal) { return }
    if s.testPoint(g.ta.xform(a.a), g.tb.origin) { return }
    if s.testPoint(g.ta.xform(a.b), g.tb.origin) { return }
    s.generateContacts()
}

private func segmentRectangle(_ a: SegmentShape, _ b: RectangleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(a.xformedNormal(g.ta)) { return }
    if !s.testAxis(g.tb.c0.normalized) { return }
    if !s.testAxis(g.tb.c1.normalized) { return }
    if g.withMargin {
        let inv = g.tb.affineInverse
        let pa = g.ta.xform(a.a), pb = g.ta.xform(a.b)
        if !s.testAxis(b.circleAxis(g.tb, inv, pa)) { return }
        if !s.testAxis(b.circleAxis(g.tb, inv, pb)) { return }
        if g.castA {
            if !s.testAxis(b.circleAxis(g.tb, inv, pa + g.motionA)) { return }
            if !s.testAxis(b.circleAxis(g.tb, inv, pb + g.motionA)) { return }
        }
        if g.castB {
            if !s.testAxis(b.circleAxis(g.tb, inv, pa - g.motionB)) { return }
            if !s.testAxis(b.circleAxis(g.tb, inv, pb - g.motionB)) { return }
        }
        if g.castA, g.castB {
            if !s.testAxis(b.circleAxis(g.tb, inv, pa - g.motionB + g.motionA)) { return }
            if !s.testAxis(b.circleAxis(g.tb, inv, pb - g.motionB + g.motionA)) { return }
        }
    }
    s.generateContacts()
}

private func segmentCapsule(_ a: SegmentShape, _ b: CapsuleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(a.xformedNormal(g.ta)) { return }
    if !s.testAxis(g.tb.c0.normalized) { return }
    let dir = b.height * 0.5 - b.radius
    if s.testPoint(g.ta.xform(a.a), g.tb.origin + g.tb.c1 * dir) { return }
    if s.testPoint(g.ta.xform(a.a), g.tb.origin - g.tb.c1 * dir) { return }
    if s.testPoint(g.ta.xform(a.b), g.tb.origin + g.tb.c1 * dir) { return }
    if s.testPoint(g.ta.xform(a.b), g.tb.origin - g.tb.c1 * dir) { return }
    s.generateContacts()
}

private func segmentConvex(_ a: SegmentShape, _ b: ConvexPolygonShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(a.xformedNormal(g.ta)) { return }
    for i in b.points.indices {
        if !s.testAxis(b.xformedSegmentNormal(g.tb, i)) { return }
        if g.withMargin {
            if s.testPoint(g.ta.xform(a.a), g.tb.xform(b.points[i])) { return }
            if s.testPoint(g.ta.xform(a.b), g.tb.xform(b.points[i])) { return }
        }
    }
    s.generateContacts()
}

private func circleCircle(_ a: CircleShape, _ b: CircleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if s.testPoint(g.ta.origin, g.tb.origin) { return }
    s.generateContacts()
}

private func circleRectangle(_ a: CircleShape, _ b: RectangleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    let sphere = g.ta.origin
    if !s.testAxis(g.tb.c0.normalized) { return }
    if !s.testAxis(g.tb.c1.normalized) { return }
    let binv = g.tb.affineInverse
    if !s.testAxis(b.circleAxis(g.tb, binv, sphere)) { return }
    if g.castA, !s.testAxis(b.circleAxis(g.tb, binv, sphere + g.motionA)) { return }
    if g.castB, !s.testAxis(b.circleAxis(g.tb, binv, sphere - g.motionB)) { return }
    if g.castA, g.castB, !s.testAxis(b.circleAxis(g.tb, binv, sphere - g.motionB + g.motionA)) { return }
    s.generateContacts()
}

private func circleCapsule(_ a: CircleShape, _ b: CapsuleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(g.tb.c0.normalized) { return }
    let dir = b.height * 0.5 - b.radius
    if s.testPoint(g.ta.origin, g.tb.origin + g.tb.c1 * dir) { return }
    if s.testPoint(g.ta.origin, g.tb.origin - g.tb.c1 * dir) { return }
    s.generateContacts()
}

private func circleConvex(_ a: CircleShape, _ b: ConvexPolygonShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    for i in b.points.indices {
        if s.testPoint(g.ta.origin, g.tb.xform(b.points[i])) { return }
        if !s.testAxis(b.xformedSegmentNormal(g.tb, i)) { return }
    }
    s.generateContacts()
}

private func rectangleRectangle(_ a: RectangleShape, _ b: RectangleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(g.ta.c0.normalized) || !s.testAxis(g.ta.c1.normalized) { return }
    if !s.testAxis(g.tb.c0.normalized) || !s.testAxis(g.tb.c1.normalized) { return }
    if g.withMargin {
        let invA = g.ta.affineInverse, invB = g.tb.affineInverse
        if !s.testAxis(a.boxAxis(g.ta, invA, b, g.tb, invB)) { return }
        if g.castA || g.castB {
            var aofs = g.ta; aofs.origin += g.motionA
            var bofs = g.tb; bofs.origin += g.motionB
            let aofsInv = aofs.affineInverse, bofsInv = bofs.affineInverse
            if g.castA, !s.testAxis(a.boxAxis(aofs, aofsInv, b, g.tb, invB)) { return }
            if g.castB, !s.testAxis(a.boxAxis(g.ta, invA, b, bofs, bofsInv)) { return }
            if g.castA, g.castB, !s.testAxis(a.boxAxis(aofs, aofsInv, b, bofs, bofsInv)) { return }
        }
    }
    s.generateContacts()
}

private func rectangleCapsule(_ a: RectangleShape, _ b: CapsuleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(g.ta.c0.normalized) || !s.testAxis(g.ta.c1.normalized) { return }
    if !s.testAxis(g.tb.c0.normalized) { return }
    let boxInv = g.ta.affineInverse
    var dir = b.height * 0.5 - b.radius
    // O laço roda 2 vezes e inverte `capsule_dir` no fim de cada volta: a segunda testa o outro extremo da cápsula.
    for _ in 0..<2 {
        var endpoint = g.tb.origin + g.tb.c1 * dir
        if !s.testAxis(a.circleAxis(g.ta, boxInv, endpoint)) { return }
        if g.castA {
            endpoint = g.tb.origin + g.tb.c1 * dir
            endpoint -= g.motionA
            if !s.testAxis(a.circleAxis(g.ta, boxInv, endpoint)) { return }
        }
        if g.castB {
            endpoint = g.tb.origin + g.tb.c1 * dir
            endpoint += g.motionB
            if !s.testAxis(a.circleAxis(g.ta, boxInv, endpoint)) { return }
        }
        if g.castA, g.castB {
            endpoint = g.tb.origin + g.tb.c1 * dir
            endpoint -= g.motionA
            endpoint += g.motionB
            if !s.testAxis(a.circleAxis(g.ta, boxInv, endpoint)) { return }
        }
        dir *= -1
    }
    s.generateContacts()
}

private func rectangleConvex(_ a: RectangleShape, _ b: ConvexPolygonShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(g.ta.c0.normalized) || !s.testAxis(g.ta.c1.normalized) { return }
    let boxInv = g.withMargin ? g.ta.affineInverse : Transform2D()
    for i in b.points.indices {
        if !s.testAxis(b.xformedSegmentNormal(g.tb, i)) { return }
        if g.withMargin {
            let p = g.tb.xform(b.points[i])
            if !s.testAxis(a.circleAxis(g.ta, boxInv, p)) { return }
            if g.castA, !s.testAxis(a.circleAxis(g.ta, boxInv, p - g.motionA)) { return }
            if g.castB, !s.testAxis(a.circleAxis(g.ta, boxInv, p + g.motionB)) { return }
            if g.castA, g.castB, !s.testAxis(a.circleAxis(g.ta, boxInv, p + g.motionB - g.motionA)) { return }
        }
    }
    s.generateContacts()
}

private func capsuleCapsule(_ a: CapsuleShape, _ b: CapsuleShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(g.tb.c0.normalized) { return }
    if !s.testAxis(g.ta.c0.normalized) { return }
    var dirA = a.height * 0.5 - a.radius
    for _ in 0..<2 {
        let endpointA = g.ta.origin + g.ta.c1 * dirA
        var dirB = b.height * 0.5 - b.radius
        for _ in 0..<2 {
            let endpointB = g.tb.origin + g.tb.c1 * dirB
            if s.testPoint(endpointA, endpointB) { return }
            dirB *= -1
        }
        dirA *= -1
    }
    s.generateContacts()
}

private func capsuleConvex(_ a: CapsuleShape, _ b: ConvexPolygonShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    if !s.testAxis(g.ta.c0.normalized) { return }
    for i in b.points.indices {
        let cpoint = g.tb.xform(b.points[i])
        var dir = a.height * 0.5 - a.radius
        for _ in 0..<2 {
            let endpointA = g.ta.origin + g.ta.c1 * dir
            if s.testPoint(endpointA, cpoint) { return }
            dir *= -1
        }
        if !s.testAxis(b.xformedSegmentNormal(g.tb, i)) { return }
    }
    s.generateContacts()
}

private func convexConvex(_ a: ConvexPolygonShape, _ b: ConvexPolygonShape, _ g: SATArgs) {
    var s = g.separator(a, b)
    if !s.testPreviousAxis() || !s.testCast() { return }
    for i in a.points.indices where !s.testAxis(a.xformedSegmentNormal(g.ta, i)) { return }
    for i in b.points.indices where !s.testAxis(b.xformedSegmentNormal(g.tb, i)) { return }
    if g.withMargin {
        for i in a.points.indices {
            for j in b.points.indices where s.testPoint(g.ta.xform(a.points[i]), g.tb.xform(b.points[j])) { return }
        }
    }
    s.generateContacts()
}

/// `sat_2d_calculate_penetration`: A e B já são formas convexas (segmento, círculo, retângulo, cápsula, polígono).
public func sat2DCalculatePenetration(
    _ shapeA: Shape2D, _ transformA: Transform2D, _ motionA: Vec2,
    _ shapeB: Shape2D, _ transformB: Transform2D, _ motionB: Vec2,
    callback: ContactCallback?, swapResult: Bool = false, sepAxis: SepAxis? = nil, marginA: Float = 0, marginB: Float = 0
) -> Bool {
    let collector = Collector()
    collector.callback = callback
    collector.swap = swapResult
    collector.sepAxis = sepAxis

    var a = shapeA, b = shapeB
    var ta = transformA, tb = transformB
    var ma = motionA, mb = motionB
    var mgA = marginA, mgB = marginB
    if a.type > b.type {
        swap(&a, &b); swap(&ta, &tb); swap(&ma, &mb); swap(&mgA, &mgB)
        collector.swap.toggle()
    }

    let args = SATArgs(
        ta: ta, tb: tb, motionA: ma, motionB: mb, marginA: mgA, marginB: mgB,
        castA: !ma.isZero, castB: !mb.isZero, withMargin: marginA != 0 || marginB != 0, collector: collector)

    switch (a, b) {
    case let (a as SegmentShape, b as SegmentShape): segmentSegment(a, b, args)
    case let (a as SegmentShape, b as CircleShape): segmentCircle(a, b, args)
    case let (a as SegmentShape, b as RectangleShape): segmentRectangle(a, b, args)
    case let (a as SegmentShape, b as CapsuleShape): segmentCapsule(a, b, args)
    case let (a as SegmentShape, b as ConvexPolygonShape): segmentConvex(a, b, args)
    case let (a as CircleShape, b as CircleShape): circleCircle(a, b, args)
    case let (a as CircleShape, b as RectangleShape): circleRectangle(a, b, args)
    case let (a as CircleShape, b as CapsuleShape): circleCapsule(a, b, args)
    case let (a as CircleShape, b as ConvexPolygonShape): circleConvex(a, b, args)
    case let (a as RectangleShape, b as RectangleShape): rectangleRectangle(a, b, args)
    case let (a as RectangleShape, b as CapsuleShape): rectangleCapsule(a, b, args)
    case let (a as RectangleShape, b as ConvexPolygonShape): rectangleConvex(a, b, args)
    case let (a as CapsuleShape, b as CapsuleShape): capsuleCapsule(a, b, args)
    case let (a as CapsuleShape, b as ConvexPolygonShape): capsuleConvex(a, b, args)
    case let (a as ConvexPolygonShape, b as ConvexPolygonShape): convexConvex(a, b, args)
    default: preconditionFailure("par de formas inexistente na tabela do SAT: \(a.type) × \(b.type)")
    }
    return collector.collided
}
