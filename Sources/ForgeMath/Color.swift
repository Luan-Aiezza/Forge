// Copyright © 2026 Luan Aiezza.

import Foundation

/// Cor RGBA em `Float`, **não pré-multiplicada** (ADR 0013). Porta de `core/math/color.cpp`.
public struct Color: Equatable, Sendable {
    public var r, g, b, a: Float
    public init(r: Float, g: Float, b: Float, a: Float = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    public init(_ v: SIMD4<Float>) { self.init(r: v.x, g: v.y, b: v.z, a: v.w) }
    public var simd: SIMD4<Float> { SIMD4(r, g, b, a) }

    public static let white = Color(r: 1, g: 1, b: 1), black = Color(r: 0, g: 0, b: 0), clear = Color(r: 0, g: 0, b: 0, a: 0)

    // MARK: HSV (h, s, v em 0…1)

    public init(h: Float, s: Float, v: Float, a: Float = 1) {
        if s == 0 { self.init(r: v, g: v, b: v, a: a); return }
        var hh = h * 6
        hh = fmodf(hh, 6)
        let i = floorf(hh), f = hh - i
        let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
        switch Int(i) {
        case 0: self.init(r: v, g: t, b: p, a: a)
        case 1: self.init(r: q, g: v, b: p, a: a)
        case 2: self.init(r: p, g: v, b: t, a: a)
        case 3: self.init(r: p, g: q, b: v, a: a)
        case 4: self.init(r: t, g: p, b: v, a: a)
        default: self.init(r: v, g: p, b: q, a: a)
        }
    }

    public var h: Float {
        let mn = min(r, min(g, b)), mx = max(r, max(g, b)), d = mx - mn
        if d == 0 { return 0 }
        var h: Float
        if r == mx { h = (g - b) / d } else if g == mx { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
        h /= 6
        if h < 0 { h += 1 }
        return h
    }
    public var s: Float { let mx = max(r, max(g, b)), mn = min(r, min(g, b)); return mx != 0 ? 1 - mn / mx : 0 }
    public var v: Float { max(r, max(g, b)) }

    // MARK: sRGB ⇄ linear

    public var srgbToLinear: Color { Color(r: Self.toLinear(r), g: Self.toLinear(g), b: Self.toLinear(b), a: a) }
    public var linearToSRGB: Color { Color(r: Self.toSRGB(r), g: Self.toSRGB(g), b: Self.toSRGB(b), a: a) }
    static func toLinear(_ c: Float) -> Float { c < 0.04045 ? c * (1 / 12.92) : powf((c + 0.055) * (1 / 1.055), 2.4) }
    static func toSRGB(_ c: Float) -> Float { c < 0.0031308 ? 12.92 * c : (1 + 0.055) * powf(c, 1 / 2.4) - 0.055 }

    public func lerp(to o: Color, _ t: Float) -> Color {
        Color(r: FMath.lerp(r, o.r, t), g: FMath.lerp(g, o.g, t), b: FMath.lerp(b, o.b, t), a: FMath.lerp(a, o.a, t))
    }
    public func isEqualApprox(_ o: Color) -> Bool {
        FMath.isEqualApprox(r, o.r) && FMath.isEqualApprox(g, o.g) && FMath.isEqualApprox(b, o.b) && FMath.isEqualApprox(a, o.a)
    }

    // MARK: hexadecimal

    /// `#rgb`, `#rgba`, `#rrggbb`, `#rrggbbaa` (o `#` é opcional). `nil` se inválido.
    public init?(hex: String) {
        var t = Substring(hex)
        if t.hasPrefix("#") { t = t.dropFirst() }
        guard [3, 4, 6, 8].contains(t.count), t.allSatisfy(\.isHexDigit) else { return nil }
        let chars = Array(t)
        func byte(_ i: Int, _ digits: Int) -> Float {
            let s = digits == 1 ? String([chars[i], chars[i]]) : String(chars[i..<i + 2])
            return Float(Int(s, radix: 16)!) / 255
        }
        switch chars.count {
        case 3: self.init(r: byte(0, 1), g: byte(1, 1), b: byte(2, 1))
        case 4: self.init(r: byte(0, 1), g: byte(1, 1), b: byte(2, 1), a: byte(3, 1))
        case 6: self.init(r: byte(0, 2), g: byte(2, 2), b: byte(4, 2))
        default: self.init(r: byte(0, 2), g: byte(2, 2), b: byte(4, 2), a: byte(6, 2))
        }
    }

    /// `rrggbbaa` em minúsculas (ou `rrggbb` sem alfa), arredondando cada canal para 8 bits.
    public func toHex(includeAlpha: Bool = true) -> String {
        func hex2(_ f: Float) -> String { let v = Int((min(max(f, 0), 1) * 255).rounded()); return (v < 16 ? "0" : "") + String(v, radix: 16) }
        return hex2(r) + hex2(g) + hex2(b) + (includeAlpha ? hex2(a) : "")
    }
}
