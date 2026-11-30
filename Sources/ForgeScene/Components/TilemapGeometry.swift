// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeMath

/// Posição de cada célula conforme a forma do tile (3.8). Tudo em coordenadas locais do mapa, Y para baixo; o "centro"
/// é o centro da caixa do tile de `tileSize`.
public enum TilemapGeometry {
    public static func center(x: Int, y: Int, shape: TileShape, tileSize t: SIMD2<Float>) -> SIMD2<Float> {
        let fx = Float(x), fy = Float(y)
        switch shape {
        case .square: return SIMD2((fx + 0.5) * t.x, (fy + 0.5) * t.y)
        case .isometric: return SIMD2((fx - fy) * t.x / 2, (fx + fy + 1) * t.y / 2)
        case .hexagonalPointy: return SIMD2((fx + 0.5 + (y & 1 == 1 ? 0.5 : 0)) * t.x, fy * t.y * 0.75 + t.y / 2)
        case .hexagonalFlat: return SIMD2(fx * t.x * 0.75 + t.x / 2, (fy + 0.5 + (x & 1 == 1 ? 0.5 : 0)) * t.y)
        }
    }

    /// Canto superior esquerdo da caixa do tile.
    public static func origin(x: Int, y: Int, shape: TileShape, tileSize t: SIMD2<Float>) -> SIMD2<Float> {
        center(x: x, y: y, shape: shape, tileSize: t) - t / 2
    }

    /// Célula que contém o ponto local `p` (pode estar fora da grade). Quadrada e isométrica são exatas; hexagonal
    /// escolhe o centro mais próximo entre os candidatos vizinhos (a distância ao centro é o critério do hexágono regular).
    public static func cell(at p: SIMD2<Float>, shape: TileShape, tileSize t: SIMD2<Float>) -> (x: Int, y: Int) {
        switch shape {
        case .square: return (Int((p.x / t.x).rounded(.down)), Int((p.y / t.y).rounded(.down)))
        case .isometric:
            let a = p.x / (t.x / 2), b = p.y / (t.y / 2)   // a = x − y, b = x + y + 1 (no centro); no losango, a faixa de x+y é [b−1, b+1)
            return (Int(((a + b) / 2).rounded(.down)), Int(((b - a) / 2).rounded(.down)))
        case .hexagonalPointy, .hexagonalFlat:
            let guess = shape == .hexagonalPointy
                ? (x: Int((p.x / t.x).rounded(.down)), y: Int((p.y / (t.y * 0.75)).rounded(.down)))
                : (x: Int((p.x / (t.x * 0.75)).rounded(.down)), y: Int((p.y / t.y).rounded(.down)))
            var best = guess
            var bestD = Float.infinity
            for dy in -1...1 {
                for dx in -1...1 {
                    let c = center(x: guess.x + dx, y: guess.y + dy, shape: shape, tileSize: t)
                    // distância normalizada pela caixa para o hexágono não ser achatado
                    let d = ((c.x - p.x) / t.x) * ((c.x - p.x) / t.x) + ((c.y - p.y) / t.y) * ((c.y - p.y) / t.y)
                    if d < bestD { bestD = d; best = (guess.x + dx, guess.y + dy) }
                }
            }
            return best
        }
    }

    /// Faixa de células (inclusive, já limitada à grade) que pode tocar o retângulo local; conservadora para formas não quadradas.
    public static func visibleRange(in rect: Rect2, columns: Int, rows: Int, shape: TileShape, tileSize t: SIMD2<Float>) -> (x0: Int, x1: Int, y0: Int, y1: Int)? {
        guard columns > 0, rows > 0 else { return nil }
        let (minX, minY, maxX, maxY) = (rect.position.x, rect.position.y, rect.end.x, rect.end.y)
        let corners = [SIMD2(minX, minY), SIMD2(maxX, minY), SIMD2(minX, maxY), SIMD2(maxX, maxY)].map { cell(at: $0, shape: shape, tileSize: t) }
        var x0 = corners.map(\.x).min()!, x1 = corners.map(\.x).max()!, y0 = corners.map(\.y).min()!, y1 = corners.map(\.y).max()!
        switch shape {
        case .square: break
        case .isometric:
            // o losango estica a faixa em diagonal: x e y variam juntos; cobre a caixa pela soma e pela diferença
            let sums = corners.map { $0.x + $0.y }, diffs = corners.map { $0.x - $0.y }
            let lo = sums.min()! - 2, hi = sums.max()! + 2, dlo = diffs.min()! - 2, dhi = diffs.max()! + 2
            x0 = (lo + dlo) / 2 - 1; x1 = (hi + dhi) / 2 + 1; y0 = (lo - dhi) / 2 - 1; y1 = (hi - dlo) / 2 + 1
        default: x0 -= 1; x1 += 1; y0 -= 1; y1 += 1
        }
        x0 = max(0, x0); y0 = max(0, y0); x1 = min(columns - 1, x1); y1 = min(rows - 1, y1)
        return x0 <= x1 && y0 <= y1 ? (x0, x1, y0, y1) : nil
    }
}
