// Copyright © 2026 Luan Aiezza.

import Foundation

/// Funções escalares, portadas de `core/math/math_funcs.h` do Godot 4.8-dev (comportamento idêntico,
/// inclusive as tolerâncias relativas de `is_equal_approx`).
public enum FMath {
    public static let epsilon: Float = 0.00001      // CMP_EPSILON
    public static let pi = Float.pi
    public static let tau = Float.pi * 2

    public static func isEqualApprox(_ a: Float, _ b: Float) -> Bool {
        if a == b { return true }                       // infinitos
        let tolerance = max(epsilon * abs(a), epsilon)  // relativa, com piso
        return abs(a - b) < tolerance
    }
    public static func isEqualApprox(_ a: Float, _ b: Float, tolerance: Float) -> Bool { a == b || abs(a - b) < tolerance }
    public static func isZeroApprox(_ v: Float) -> Bool { abs(v) < epsilon }

    public static func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
    public static func inverseLerp(_ from: Float, _ to: Float, _ v: Float) -> Float { (v - from) / (to - from) }
    public static func remap(_ v: Float, _ iStart: Float, _ iStop: Float, _ oStart: Float, _ oStop: Float) -> Float {
        lerp(oStart, oStop, inverseLerp(iStart, iStop, v))
    }

    /// Diferença mais curta entre ângulos, em (-π, π].
    public static func angleDifference(_ from: Float, _ to: Float) -> Float {
        let d = fmodf(to - from, tau)
        return fmodf(2 * d, tau) - d
    }
    public static func lerpAngle(_ from: Float, _ to: Float, _ t: Float) -> Float { from + angleDifference(from, to) * t }

    public static func smoothstep(_ from: Float, _ to: Float, _ s: Float) -> Float {
        if isEqualApprox(from, to) {
            return from <= to ? (s <= from ? 0 : 1) : (s <= to ? 1 : 0)
        }
        let x = min(max((s - from) / (to - from), 0), 1)
        return x * x * (3 - 2 * x)
    }

    public static func moveToward(_ from: Float, _ to: Float, _ delta: Float) -> Float {
        abs(to - from) <= delta ? to : from + (to - from).signum * delta
    }

    public static func rotateToward(_ from: Float, _ to: Float, _ delta: Float) -> Float {
        let d = angleDifference(from, to)
        let a = abs(d)
        return from + min(max(delta, a - pi), a) * (d >= 0 ? 1 : -1)
    }

    /// `wrapf`: valor em [min, max).
    public static func wrap(_ v: Float, _ lo: Float, _ hi: Float) -> Float {
        let range = hi - lo
        if isZeroApprox(range) { return lo }
        let r = v - range * floorf((v - lo) / range)
        return isEqualApprox(r, hi) ? lo : r
    }

    public static func wrap(_ v: Int, _ lo: Int, _ hi: Int) -> Int {
        let range = hi - lo
        if range == 0 { return lo }
        var r = (v - lo) % range
        if r < 0 { r += range }
        return lo + r
    }

    public static func snapped(_ v: Float, step: Float) -> Float { step != 0 ? floorf(v / step + 0.5) * step : v }

    public static func cubicInterpolate(_ from: Float, _ to: Float, _ pre: Float, _ post: Float, _ w: Float) -> Float {
        0.5 * ((from * 2) + (-pre + to) * w + (2 * pre - 5 * from + 4 * to - post) * (w * w) + (-pre + 3 * from - 3 * to + post) * (w * w * w))
    }

    public static func linearToDb(_ l: Float) -> Float { logf(l) * 8.685889638065037 }
    public static func dbToLinear(_ db: Float) -> Float { expf(db * 0.11512925464970228) }
    public static func degToRad(_ d: Float) -> Float { d * pi / 180 }
    public static func radToDeg(_ r: Float) -> Float { r * 180 / pi }
}

extension Float {
    /// Sinal como no Godot (`SIGN`): 0 → 0.
    var signum: Float { self > 0 ? 1 : (self < 0 ? -1 : 0) }
}
