// Copyright © 2026 Luan Aiezza.

import Foundation

/// Parsers for `NSKeyedArchiver` textual values: `"{x, y}"`, `"{{x, y}, {w, h}}"`, colors as 4 floats.
public enum SKSValue {
    /// Extracts the numbers from text like `{{0, 0}, {1024, 768}}`. `nil` if anything other than numbers,
    /// braces, commas and whitespace appears, or if a number is not finite.
    public static func numbers(_ text: String) -> [Double]? {
        var out: [Double] = []
        var cur = ""
        func flush() -> Bool {
            if cur.isEmpty { return true }
            defer { cur = "" }
            guard let d = Double(cur), d.isFinite else { return false }
            out.append(d); return true
        }
        for ch in text {
            switch ch {
            case "{", "}", ",", " ", "\t", "\n": guard flush() else { return nil }
            case "0"..."9", ".", "-", "+", "e", "E": cur.append(ch)
            default: return nil
            }
        }
        guard flush() else { return nil }
        return out
    }

    public static func point(_ text: String) -> SIMD2<Double>? {
        guard let n = numbers(text), n.count == 2 else { return nil }
        return SIMD2(n[0], n[1])
    }

    public static func size(_ text: String) -> SIMD2<Double>? { point(text) }

    public static func rect(_ text: String) -> (origin: SIMD2<Double>, size: SIMD2<Double>)? {
        guard let n = numbers(text), n.count == 4 else { return nil }
        return (SIMD2(n[0], n[1]), SIMD2(n[2], n[3]))
    }

    /// `Double` with precision noise (`0.1000000014901161`) to the exact `Float` (`0.1`).
    public static func float(_ d: Double) -> Float { Float(d) }
}

extension ArchiveObject {
    func double(_ key: String) -> Double? { self[key]?.double }
    func point(_ key: String) -> SIMD2<Double>? {
        if case .value(_, let t)? = self[key] { return SKSValue.point(t) }
        return nil
    }
    func rect(_ key: String) -> (origin: SIMD2<Double>, size: SIMD2<Double>)? {
        if case .value(_, let t)? = self[key] { return SKSValue.rect(t) }
        return nil
    }
    /// Color from `<prefix>R/G/B/A` (`_fontColorR`...). `nil` if any channel is missing.
    func color(_ prefix: String) -> SIMD4<Float>? {
        guard let r = double(prefix + "R"), let g = double(prefix + "G"), let b = double(prefix + "B"), let a = double(prefix + "A") else { return nil }
        return SIMD4(Float(r), Float(g), Float(b), Float(a))
    }
}
