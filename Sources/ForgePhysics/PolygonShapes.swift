// Copyright © 2026 Luan Aiezza.

import ForgeMath
import ForgeScene

/// Triângulos (convexos, no sentido horário da tela — o que o SAT espera) do polígono `points`, já com a escala. Vazio se o polígono é inválido.
func polygonTriangles(_ text: String, scale: SIMD2<Float>) -> [[Vec2]] {
    guard let list = PointList(text: text), list.points.count >= 3 else { return [] }
    let pts = list.points.map { $0 * SIMD2(abs(scale.x), abs(scale.y)) }
    guard let idx = Triangulate.triangulate(pts) else { return [] }
    var out: [[Vec2]] = []
    for k in stride(from: 0, to: idx.count - 2, by: 3) {
        var tri = [pts[idx[k]], pts[idx[k + 1]], pts[idx[k + 2]]]
        let e1: Vec2 = tri[1] - tri[0], e2: Vec2 = tri[2] - tri[0]
        let area: Float = e1.x * e2.y - e2.x * e1.y
        if abs(area) < 1e-6 { continue }
        if area < 0 { tri.reverse() }
        out.append(tri)
    }
    return out
}
