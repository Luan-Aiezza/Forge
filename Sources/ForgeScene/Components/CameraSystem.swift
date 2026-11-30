// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeMath

public enum CameraSystem {
    /// Suaviza as câmeras com `smoothing > 0`: `smoothed` persegue a posição global com `1 − e^(−velocidade · dt)` por passo.
    /// Chamar a cada passo fixo, depois de `TransformSystem.propagate`.
    public static func update(_ world: inout World, dt: Double) {
        var work: [(Entity, Camera)] = []
        world.forEach(Camera.self) { e, c in if c.current { work.append((e, c)) } }
        for (e, var c) in work {
            let target = world.get(GlobalTransform.self, for: e)?.matrix.origin ?? .zero
            let before = c
            if c.smoothing > 0 {
                if !c.smoothedValid { c.smoothed = target; c.smoothedValid = true } else {
                    let k = Float(1 - exp(-Double(c.smoothing) * dt))
                    c.smoothed += (target - c.smoothed) * k
                }
            } else { c.smoothedValid = false }
            if c != before { world.insert(c, to: e) }
        }
    }

    /// Centro efetivo da vista: posição (suavizada) + `offset`, presa aos limites quando `limitEnabled`.
    public static func center(of c: Camera, position: SIMD2<Float>, viewport: SIMD2<Float>) -> SIMD2<Float> {
        var center = (c.smoothing > 0 && c.smoothedValid ? c.smoothed : position) + c.offset
        guard c.limitEnabled else { return center }
        let half = viewport / (2 * SIMD2(max(c.zoom, 0.0001), max(c.zoom, 0.0001)))
        func clamp(_ v: Float, _ lo: Float, _ hi: Float, _ h: Float) -> Float { hi - lo < 2 * h ? (lo + hi) / 2 : min(max(v, lo + h), hi - h) }
        center.x = clamp(center.x, c.limitLeft, c.limitRight, half.x)
        center.y = clamp(center.y, c.limitTop, c.limitBottom, half.y)
        return center
    }
}
