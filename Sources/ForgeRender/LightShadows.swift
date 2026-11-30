// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeMath

/// Polígono de visibilidade 2D: o que a luz em `center` enxerga até `radius`, dados os segmentos (em mundo) dos oclusores.
enum LightShadows {
    struct Segment { var a: SIMD2<Float>; var b: SIMD2<Float> }

    static let maxSegments = 1024

    /// Interseção do raio `origin + t·dir` (t > 0) com o segmento; `nil` se paralelo ou fora.
    static func hit(_ origin: SIMD2<Float>, _ dir: SIMD2<Float>, _ s: Segment) -> Float? {
        let e = s.b - s.a
        let denom = dir.x * e.y - dir.y * e.x
        guard abs(denom) > 1e-9 else { return nil }
        let d = s.a - origin
        let t = (d.x * e.y - d.y * e.x) / denom
        let u = (d.x * dir.y - d.y * dir.x) / denom
        return t > 1e-4 && u >= -1e-5 && u <= 1 + 1e-5 ? t : nil
    }

    /// Vértices do polígono, em ordem angular (os triângulos são `center`, `v[i]`, `v[i+1]`, fechando no primeiro). Sem oclusores, um
    /// polígono regular que contém o círculo. Segmentos a mais de `radius` da luz são ignorados.
    static func visibility(center: SIMD2<Float>, radius: Float, segments all: [Segment]) -> [SIMD2<Float>] {
        let far = radius * 1.5
        let near = all.filter { s in
            // descarta os que ficam todos fora da caixa da luz
            max(s.a.x, s.b.x) >= center.x - far && min(s.a.x, s.b.x) <= center.x + far
                && max(s.a.y, s.b.y) >= center.y - far && min(s.a.y, s.b.y) <= center.y + far
        }.prefix(maxSegments)
        // moldura distante: todo raio acerta algo
        let f = far * 1.5
        let frame = [SIMD2(center.x - f, center.y - f), SIMD2(center.x + f, center.y - f), SIMD2(center.x + f, center.y + f), SIMD2(center.x - f, center.y + f)]
        var walls = Array(near)
        for i in 0..<4 { walls.append(Segment(a: frame[i], b: frame[(i + 1) % 4])) }
        // ângulos: pontas dos segmentos (± pequeno desvio) e uma amostragem regular para os triângulos nunca passarem de 45°
        var angles: [Float] = (0..<8).map { Float($0) * .pi / 4 }
        for s in near {
            for p in [s.a, s.b] {
                let d = p - center
                guard d.lengthSquared > 1e-8 else { continue }
                let a = atan2(d.y, d.x)
                angles.append(contentsOf: [a - 1e-4, a, a + 1e-4])
            }
        }
        angles.sort()
        var out: [SIMD2<Float>] = []
        out.reserveCapacity(angles.count)
        for a in angles {
            let dir = SIMD2(cos(a), sin(a))
            var best = Float.infinity
            for w in walls { if let t = hit(center, dir, w), t < best { best = t } }
            if best.isFinite { out.append(center + dir * best) }
        }
        return out
    }
}
