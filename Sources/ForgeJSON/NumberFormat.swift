// Copyright © 2026 Luan Aiezza.

import Foundation

/// Canonical number format: **the shortest decimal representation that round-trips exactly** (Swift's
/// `description` is exact and minimal), rewritten without `.0`, without `+` and without leading zeros in the
/// exponent, `-0` as `0`. Fixed notation for `1e-4 <= |v| < 1e15` and scientific outside it (thresholds of Godot's `grisu2`).
public enum NumberFormat {
    public static let maxFixedExponent = 15      // double's `digits10`, as in Godot
    public static let minFixedExponent = -4

    public static func canonical(_ value: Double) -> String { format(value.isFinite, value == 0, value.sign == .minus, "\(value.magnitude)") }
    public static func canonical(_ value: Float) -> String { format(value.isFinite, value == 0, value.sign == .minus, "\(value.magnitude)") }

    /// Splits a `description` into (digits without leading/trailing zeros, decimal point position `n`): value = 0.DIGITS x 10^n.
    static func decompose(_ description: String) -> (digits: String, point: Int) {
        var mantissa = Substring(description)
        var exponent = 0
        if let e = description.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            mantissa = description[..<e]
            exponent = Int(description[description.index(after: e)...].replacingOccurrences(of: "+", with: "")) ?? 0
        }
        let integerPart = mantissa.prefix { $0 != "." }
        var digits = String(mantissa.filter { $0 != "." })
        var point = integerPart.count + exponent
        while digits.hasPrefix("0") { digits.removeFirst(); point -= 1 }
        while digits.hasSuffix("0") { digits.removeLast() }
        return (digits, point)
    }

    private static func format(_ finite: Bool, _ zero: Bool, _ negative: Bool, _ description: String) -> String {
        precondition(finite, "NaN and infinity are not allowed in files")
        if zero { return "0" }                       // `-0` becomes `0`
        let (digits, n) = decompose(description)
        return layout(digits: digits, point: n, negative: negative)
    }

    static func layout(digits: String, point n: Int, negative: Bool) -> String {
        let k = digits.count
        var out = negative ? "-" : ""
        if n > minFixedExponent && n <= maxFixedExponent {
            if n <= 0 {
                out += "0." + String(repeating: "0", count: -n) + digits
            } else if k <= n {
                out += digits + String(repeating: "0", count: n - k)
            } else {
                out += digits.prefix(n) + "." + digits.dropFirst(n)
            }
        } else {
            out += k == 1 ? digits : "\(digits.prefix(1)).\(digits.dropFirst())"
            out += "e\(n - 1)"
        }
        return out
    }

    /// Rewrites the text of a number read in canonical format (`1.0` -> `1`, `-0` -> `0`, `1E+2` -> `100`).
    public static func canonical(text: String) -> String {
        if !text.contains(where: { ".eE".contains($0) }), let i = Int64(text) { return String(i) }
        // Fast path: up to 15 significant digits the text **already is** the shortest representation of the nearest
        // double (two distinct decimals of <= 15 digits never land on the same double), so just reformat.
        let negative = text.hasPrefix("-")
        let (digits, point) = decompose(negative ? String(text.dropFirst()) : text)
        if digits.isEmpty { return "0" }
        if digits.count <= 15 { return layout(digits: digits, point: point, negative: negative) }
        guard let d = Double(text), d.isFinite else { return text }
        return canonical(d)
    }

    /// Independent oracle: the smallest digit count `p` such that `%.{p-1}e` round-trips, and those digits.
    public static func shortestByBruteForce(_ value: Double) -> (digits: String, point: Int) {
        for p in 1...17 {
            let s = String(format: "%.\(p - 1)e", value.magnitude)
            if Double(s) == value.magnitude { return decompose(s) }
        }
        return decompose(String(format: "%.16e", value.magnitude))
    }

    public static func shortestByBruteForce(_ value: Float) -> (digits: String, point: Int) {
        for p in 1...9 {
            let s = String(format: "%.\(p - 1)e", Double(value.magnitude))
            if Float(s) == value.magnitude { return decompose(s) }
        }
        return decompose(String(format: "%.8e", Double(value.magnitude)))
    }
}
