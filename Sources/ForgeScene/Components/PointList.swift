// Copyright © 2026 Luan Aiezza.

import ForgeMath

/// Lista de pontos como texto (um `x y` por linha, ou `x,y` separados por `;`), para componentes de linha, polígono e caminho:
/// o registro não tem campo de lista, e texto dá diff legível no git. Linhas vazias são ignoradas; até `maxPoints` pontos.
public struct PointList: Equatable, Sendable {
    public static let maxPoints = 100_000
    public private(set) var points: [SIMD2<Float>]

    public init(_ points: [SIMD2<Float>] = []) { self.points = points }

    /// `nil` se algum ponto for inválido (não numérico, infinito) ou houver pontos demais.
    public init?(text: String) {
        var out: [SIMD2<Float>] = []
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == ";" }) {
            let parts = raw.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" || $0 == "\r" }).map(String.init)
            if parts.isEmpty { continue }
            guard parts.count == 2, let x = Float(parts[0]), let y = Float(parts[1]), x.isFinite, y.isFinite else { return nil }
            out.append(SIMD2(x, y))
            if out.count > Self.maxPoints { return nil }
        }
        points = out
    }

    /// Texto canônico: um ponto por linha.
    public var text: String { points.map { "\(Self.fmt($0.x)) \(Self.fmt($0.y))" }.joined(separator: "\n") }

    private static func fmt(_ f: Float) -> String { f == f.rounded() && abs(f) < 1e9 ? String(Int(f)) : String(f) }

    public var count: Int { points.count }

    /// Curva suave (Catmull-Rom) pelos pontos, amostrada em `subdivisions` trechos por segmento; passa por todos os pontos originais.
    /// Com `closed`, a curva fecha sobre si mesma. Menos de 3 pontos: devolve a lista como está.
    public func smoothed(subdivisions: Int = 12, closed: Bool = false) -> PointList {
        let n = points.count
        guard n >= 3, subdivisions >= 1 else { return self }
        func p(_ i: Int) -> SIMD2<Float> { closed ? points[((i % n) + n) % n] : points[min(max(i, 0), n - 1)] }
        var out: [SIMD2<Float>] = []
        for i in 0..<(closed ? n : n - 1) {
            let p0 = p(i - 1), p1 = p(i), p2 = p(i + 1), p3 = p(i + 2)
            for s in 0..<subdivisions {
                let t = Float(s) / Float(subdivisions), t2 = t * t, t3 = t2 * t
                let a = p1 * 2, b = (p2 - p0) * t, c = (p0 * 2 - p1 * 5 + p2 * 4 - p3) * t2, d = (p1 * 3 - p0 - p2 * 3 + p3) * t3
                out.append((a + b + c + d) * 0.5)
            }
        }
        if !closed { out.append(points[n - 1]) }
        return PointList(out)
    }

    /// Comprimento total (com `closed`, inclui o fecho).
    public func length(closed: Bool = false) -> Float {
        guard points.count > 1 else { return 0 }
        var l: Float = 0
        for i in 1..<points.count { l += (points[i] - points[i - 1]).length }
        if closed { l += (points[0] - points[points.count - 1]).length }
        return l
    }

    /// Ponto, tangente (unitária) e índice do segmento à distância `d` do início, ao longo do caminho.
    /// Com `loop`, `d` dá a volta; sem `loop`, é limitado às pontas.
    public func sample(at d: Float, closed: Bool = false, loop: Bool = false) -> (point: SIMD2<Float>, tangent: SIMD2<Float>, segment: Int)? {
        guard points.count >= 2 else { return points.first.map { ($0, SIMD2(1, 0), 0) } }
        let total = length(closed: closed)
        guard total > 0 else { return (points[0], SIMD2(1, 0), 0) }
        var dist = d
        if loop || closed { dist = dist.truncatingRemainder(dividingBy: total); if dist < 0 { dist += total } } else { dist = min(max(dist, 0), total) }
        let n = closed ? points.count : points.count - 1
        for i in 0..<n {
            let a = points[i], b = points[(i + 1) % points.count]
            let seg = (b - a).length
            if dist <= seg || i == n - 1 {
                let t = seg > 0 ? min(dist / seg, 1) : 0
                return (a + (b - a) * t, seg > 0 ? (b - a) / seg : SIMD2(1, 0), i)
            }
            dist -= seg
        }
        return nil
    }
}
