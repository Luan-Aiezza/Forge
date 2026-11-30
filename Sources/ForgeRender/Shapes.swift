// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeMath
import ForgeScene

/// Geometria de `line` e `polygon` como instâncias de sprite (3.5): segmentos viram retângulos girados; polígonos viram
/// triângulos (ear clipping) desenhados com o recorte `FLAG_TRIANGLE` do shader. Cores sólidas, sem antialiasing.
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

    /// Segmentos de `line`. Nas junções internas cada segmento avança meia espessura para tapar a fresta (com cor translúcida a junção
    /// fica um pouco mais opaca).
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
            // eixos do segmento no espaço local da entidade, depois a matriz da entidade
            let ex = m.basisXform(SIMD2(c, s)), ey = m.basisXform(SIMD2(-s, c))
            inst.worldX = ex; inst.worldY = ey; inst.worldOrigin = m.xform(a)
            inst.dstRect = SIMD4(-startPad, -l.width / 2, len + startPad + endPad, l.width)
            inst.modulation = l.color
            out.append(inst)
        }
        return out
    }

    /// Triângulos de `polygon`; vazio se o polígono for inválido (menos de 3 pontos ou não simples).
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
