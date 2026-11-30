// Copyright © 2026 Luan Aiezza.

import Foundation

/// Reamostragem em CPU para comparar estratégias de zoom. Coordenadas: origem do glifo, X para a direita,
/// Y para cima; o pixel `(i, j)` do bitmap cobre `x ∈ [left+i, left+i+1)`, `y ∈ [top-j-1, top-j)`.
public enum ScaledGlyph {
    /// Cobertura do bitmap alpha8 em `(x, y)` por interpolação bilinear entre centros de pixel.
    public static func bilinear(_ bitmap: GlyphBitmap, x: Double, y: Double) -> Double {
        let fx = x - Double(bitmap.left) - 0.5
        let fy = Double(bitmap.top) - y - 0.5
        let i0 = Int(floor(fx)), j0 = Int(floor(fy))
        let tx = fx - Double(i0), ty = fy - Double(j0)
        func at(_ i: Int, _ j: Int) -> Double {
            guard i >= 0, j >= 0, i < bitmap.width, j < bitmap.height else { return 0 }
            return Double(bitmap.pixels[j * bitmap.width + i]) / 255
        }
        let a = at(i0, j0) * (1 - tx) + at(i0 + 1, j0) * tx
        let b = at(i0, j0 + 1) * (1 - tx) + at(i0 + 1, j0 + 1) * tx
        return a * (1 - ty) + b * ty
    }

    /// Desenha `source` (cobertura) ampliado por `scale` na grade do `target` (uma imagem de referência).
    public static func scaled(_ source: GlyphBitmap, scale: Double, into target: GlyphBitmap) -> [Double] {
        var out = [Double](repeating: 0, count: target.width * target.height)
        for j in 0..<target.height {
            for i in 0..<target.width {
                let x = Double(target.left + i) + 0.5, y = Double(target.top - j) - 0.5
                out[j * target.width + i] = bilinear(source, x: x / scale, y: y / scale)
            }
        }
        return out
    }

    /// Mesma ideia para um campo de distância com sinal (`v = 0,5` na borda; `spread` px de cada lado).
    public static func scaledSDF(_ sdf: GlyphBitmap, spread: Double, scale: Double, into target: GlyphBitmap) -> [Double] {
        var out = [Double](repeating: 0, count: target.width * target.height)
        for j in 0..<target.height {
            for i in 0..<target.width {
                let x = Double(target.left + i) + 0.5, y = Double(target.top - j) - 0.5
                let v = bilinear(sdf, x: x / scale, y: y / scale)
                // Fora do bitmap a amostra é 0 (= "longe, por fora"), coerente com a margem de `spread`.
                let distanceInTargetPixels = (v - 0.5) * 2 * spread * scale
                out[j * target.width + i] = min(1, max(0, 0.5 + distanceInTargetPixels))
            }
        }
        return out
    }

    /// Campo de distância com sinal exato (EDT de Felzenszwalb) a partir da cobertura, limiar 0,5.
    public static func signedDistanceField(from bitmap: GlyphBitmap, spread: Double) -> GlyphBitmap {
        let w = bitmap.width, h = bitmap.height
        func edt(inside: Bool) -> [Double] {
            var f = [Double](repeating: 0, count: w * h)
            let inf = 1e20
            for i in 0..<(w * h) { f[i] = ((bitmap.pixels[i] >= 128) == inside) ? inf : 0 }
            func pass(_ line: inout [Double]) {
                let n = line.count
                guard n > 1 else { return }
                var v = [Int](repeating: 0, count: n), z = [Double](repeating: 0, count: n + 1)
                var k = 0
                z[0] = -inf; z[1] = inf
                func intersection(_ q: Int, _ p: Int) -> Double {
                    ((line[q] + Double(q * q)) - (line[p] + Double(p * p))) / Double(2 * q - 2 * p)
                }
                for q in 1..<n {
                    var s = intersection(q, v[k])
                    while s <= z[k] {
                        k -= 1
                        s = intersection(q, v[k])
                    }
                    k += 1
                    v[k] = q; z[k] = s; z[k + 1] = inf
                }
                let original = line
                k = 0
                for q in 0..<n {
                    while z[k + 1] < Double(q) { k += 1 }
                    let p = v[k]
                    line[q] = Double((q - p) * (q - p)) + original[p]
                }
            }
            for x in 0..<w {
                var col = (0..<h).map { f[$0 * w + x] }
                pass(&col)
                for y in 0..<h { f[y * w + x] = col[y] }
            }
            for y in 0..<h {
                var row = Array(f[(y * w)..<((y + 1) * w)])
                pass(&row)
                for x in 0..<w { f[y * w + x] = row[x] }
            }
            return f
        }
        // `edt(inside: X)`: distância² de cada pixel até o pixel mais próximo da classe oposta a X.
        let toOutside = edt(inside: true)    // vale para pixels de dentro: distância até o fora
        let toInside = edt(inside: false)    // vale para pixels de fora: distância até o dentro
        var out = bitmap
        for i in 0..<(w * h) {
            let inside = bitmap.pixels[i] >= 128
            let d = inside ? toOutside[i].squareRoot() - 0.5 : -(toInside[i].squareRoot() - 0.5)
            out.pixels[i] = UInt8(max(0, min(255, ((d / spread) * 0.5 + 0.5) * 255)).rounded())
        }
        return out
    }
}
