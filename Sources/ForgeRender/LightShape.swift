// Copyright © 2026 Luan Aiezza.

import Foundation

/// `Light2D` glow texture: white circle with alpha falling off smoothly from the center to the edge.
enum LightShape {
    static let size = 64

    /// RGBA8 (`size`^2). Alpha = `(1 - d)^2`, `d` = distance normalized to the center; 0 at `d >= 1`.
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
