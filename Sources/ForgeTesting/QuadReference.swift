// Copyright © 2026 Luan Aiezza.

import Foundation

/// Rasterizador de referência em CPU para `Quad`s alinhados aos pixels: um oráculo independente da GPU.
///
/// Reproduz o estado de mistura do `QuadRenderer` (e do `BLEND_MODE_MIX` do Godot):
/// `cor = src.rgb · src.a + dst.rgb · (1 − src.a)` e `alfa = src.a + dst.a · (1 − src.a)`, no espaço
/// sRGB e sem pré-multiplicar a saída. O alvo é de 8 bits, então o destino é **quantizado depois de
/// cada quad**, como na GPU (cada draw lê o que o anterior gravou).
///
/// Só vale para retângulos cujas bordas caem em coordenadas inteiras (cobertura exata de pixels).
public enum QuadReference {
    public static func render(
        _ quads: [Quad], width: Int, height: Int,
        background: SIMD4<Float> = SIMD4(0, 0, 0, 1)
    ) -> RGBAImage {
        var dst = [SIMD4<Float>](repeating: quantize(background), count: width * height)
        for quad in quads {
            let x0 = Swift.max(0, Int(quad.x.rounded())), x1 = Swift.min(width, Int((quad.x + quad.width).rounded()))
            let y0 = Swift.max(0, Int(quad.y.rounded())), y1 = Swift.min(height, Int((quad.y + quad.height).rounded()))
            guard x0 < x1, y0 < y1 else { continue }
            let src = quad.color
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let d = dst[y * width + x]
                    let rgb = SIMD3(src.x, src.y, src.z) * src.w + SIMD3(d.x, d.y, d.z) * (1 - src.w)
                    let alpha = src.w + d.w * (1 - src.w)
                    dst[y * width + x] = quantize(SIMD4(rgb.x, rgb.y, rgb.z, alpha))
                }
            }
        }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for (i, c) in dst.enumerated() {
            bytes[i * 4] = UInt8((c.x * 255).rounded())
            bytes[i * 4 + 1] = UInt8((c.y * 255).rounded())
            bytes[i * 4 + 2] = UInt8((c.z * 255).rounded())
            bytes[i * 4 + 3] = UInt8((c.w * 255).rounded())
        }
        return RGBAImage(width: width, height: height, pixels: bytes)
    }

    /// Arredonda para o valor mais próximo representável em 8 bits (unorm8).
    private static func quantize(_ c: SIMD4<Float>) -> SIMD4<Float> {
        let clamped = c.clamped(lowerBound: SIMD4(repeating: 0), upperBound: SIMD4(repeating: 1))
        return (clamped * 255).rounded(.toNearestOrEven) / 255
    }
}
