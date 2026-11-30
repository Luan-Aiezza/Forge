// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeTesting

/// Referência em CPU para sprites **alinhados aos eixos** com amostragem `nearest`: um oráculo
/// independente da GPU. Usa a mesma matemática do vertex shader (UV por `srcRect`, espelho por
/// tamanho negativo, matriz 2×3) e mistura `mix` em 8 bits, quantizando depois de cada sprite.
public enum SpriteReference {
    public static func render(
        instances: [SpriteInstance], order: [Int32], textures: [RGBAImage], textureOf: [Int],
        width: Int, height: Int, background: SIMD4<Float> = SIMD4(0, 0, 0, 1)
    ) -> RGBAImage {
        var out = RGBAImage(width: width, height: height, fill: pixel(background))
        for idx in order {
            let q = instances[Int(idx)]
            let tex = textures[textureOf[Int(idx)]]
            // Caixa de destino no mundo (só eixos alinhados: worldX = (sx, 0), worldY = (0, sy)).
            let w = abs(q.dstRect.z), h = abs(q.dstRect.w)
            let x0 = q.worldOrigin.x + q.dstRect.x * q.worldX.x
            let y0 = q.worldOrigin.y + q.dstRect.y * q.worldY.y
            let sw = w * q.worldX.x, sh = h * q.worldY.y
            for py in Int(y0.rounded())..<Int((y0 + sh).rounded()) where py >= 0 && py < height {
                for px in Int(x0.rounded())..<Int((x0 + sw).rounded()) where px >= 0 && px < width {
                    var u = (Float(px) + 0.5 - x0) / sw, v = (Float(py) + 0.5 - y0) / sh
                    if q.srcRect.z < 0 { u = 1 - u }
                    if q.srcRect.w < 0 { v = 1 - v }
                    let tu = q.srcRect.x + abs(q.srcRect.z) * u, tv = q.srcRect.y + abs(q.srcRect.w) * v
                    let tx = min(max(Int((tu * Float(tex.width)).rounded(.down)), 0), tex.width - 1)
                    let ty = min(max(Int((tv * Float(tex.height)).rounded(.down)), 0), tex.height - 1)
                    let t = tex[tx, ty]
                    let src = SIMD4(Float(t.r), Float(t.g), Float(t.b), Float(t.a)) / 255 * q.modulation
                    let d = out[px, py]
                    let dst = SIMD4(Float(d.r), Float(d.g), Float(d.b), Float(d.a)) / 255
                    let rgb = SIMD3(src.x, src.y, src.z) * src.w + SIMD3(dst.x, dst.y, dst.z) * (1 - src.w)
                    out[px, py] = pixel(SIMD4(rgb.x, rgb.y, rgb.z, src.w + dst.w * (1 - src.w)))
                }
            }
        }
        return out
    }

    private static func pixel(_ c: SIMD4<Float>) -> RGBAImage.Pixel {
        func q(_ v: Float) -> UInt8 { UInt8((min(max(v, 0), 1) * 255).rounded(.toNearestOrEven)) }
        return .init(r: q(c.x), g: q(c.y), b: q(c.z), a: q(c.w))
    }
}
