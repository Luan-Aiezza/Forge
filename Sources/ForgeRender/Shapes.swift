// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeMath
import ForgeScene

/// Geometry of `line` and `polygon` as sprite instances: segments become rotated rectangles; polygons become
/// triangles (ear clipping) drawn with the shader's `FLAG_TRIANGLE` clip. Solid colors, no antialiasing.
final class ShapeBuilder {
    private var points: [String: PointList?] = [:]
    private var triangles: [String: [Int]?] = [:]

    func list(_ text: String) -> PointList? {
        if let hit = points[text] { return hit }
        if points.count > 256 { points.removeAll(); triangles.removeAll() }
        let l = PointList(text: text)
        points[text] = .some(l)
        return l
    }

    /// `line` segments. At inner joins each segment extends half the thickness to cover the gap (with a translucent color the join
    /// ends up slightly more opaque).
    func line(_ l: Line2D, matrix m: Transform2D) -> [SpriteInstance] {
        guard var pts = list(l.points)?.points, pts.count >= 2, l.width > 0 else { return [] }
        if l.smooth { pts = PointList(pts).smoothed(closed: l.closed).points }
        let n = l.closed ? pts.count : pts.count - 1
        var out: [SpriteInstance] = []
        out.reserveCapacity(n)
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            let d = b - a
            let len = d.length
            guard len > 0 else { continue }
            let dir = d / len
            let join = l.width / 2
            let startPad: Float = (l.closed || i > 0) ? join : 0, endPad: Float = (l.closed || i < n - 1) ? join : 0
            var inst = SpriteInstance()
            let ang = dir.angle
            let c = cosf(ang), s = sinf(ang)
            // segment axes in the entity's local space, then the entity's matrix
            let ex = m.basisXform(SIMD2(c, s)), ey = m.basisXform(SIMD2(-s, c))
            inst.worldX = ex; inst.worldY = ey; inst.worldOrigin = m.xform(a)
            inst.dstRect = SIMD4(-startPad, -l.width / 2, len + startPad + endPad, l.width)
            inst.modulation = l.color
            out.append(inst)
        }
        return out
    }

    /// `polygon` triangles; empty if the polygon is invalid (fewer than 3 points or not simple).
    func polygon(_ p: Polygon2D, matrix m: Transform2D) -> [SpriteInstance] {
        guard let pts = list(p.points)?.points, pts.count >= 3 else { return [] }
        let idx: [Int]
        if let hit = triangles[p.points] { guard let h = hit else { return [] }; idx = h } else {
            let t = Triangulate.triangulate(pts)
            triangles[p.points] = .some(t)
            guard let t else { return [] }
            idx = t
        }
        var out: [SpriteInstance] = []
        out.reserveCapacity(idx.count / 3)
        for k in stride(from: 0, to: idx.count - 2, by: 3) {
            let a = pts[idx[k]], b = pts[idx[k + 1]], c = pts[idx[k + 2]]
            var inst = SpriteInstance()
            inst.worldX = m.basisXform(b - a); inst.worldY = m.basisXform(c - a); inst.worldOrigin = m.xform(a)
            inst.dstRect = SIMD4(0, 0, 1, 1)
            inst.flags |= SpriteInstance.Flags.triangle
            inst.modulation = p.color
            out.append(inst)
        }
        return out
    }
}
