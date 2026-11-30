// Copyright © 2026 Luan Aiezza.

import Foundation

/// Textura do brilho da `Light2D`: círculo branco com alfa em queda suave do centro até a borda.
enum LightShape {
    static let size = 64

    /// RGBA8 (`size`²). Alfa = `(1 − d)²`, `d` = distância normalizada ao centro; 0 em `d ≥ 1`.
    static func glowPixels() -> [UInt8] {
        var out = [UInt8](repeating: 255, count: size * size * 4)
        let c = Float(size - 1) / 2
        for y in 0..<size {
            for x in 0..<size {
                let d = (((Float(x) - c) * (Float(x) - c) + (Float(y) - c) * (Float(y) - c)).squareRoot()) / (Float(size) / 2)
                let a = d >= 1 ? 0 : (1 - d) * (1 - d)
                out[(y * size + x) * 4 + 3] = UInt8((a * 255).rounded())
            }
        }
        return out
    }
}
