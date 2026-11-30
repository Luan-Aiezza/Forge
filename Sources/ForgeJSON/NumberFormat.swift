// Copyright © 2026 Luan Aiezza.

import Foundation

/// Formato canônico de números: **a menor representação decimal que faz ida e volta exata** (a de
/// `description` do Swift é exata e mínima), reescrita sem `.0`, sem `+` e sem zeros à esquerda no expoente,
/// `-0` como `0`. Notação fixa para `10⁻⁴ ≤ |v| < 10¹⁵` e científica fora disso (limiares do `grisu2` do Godot).
public enum NumberFormat {
    public static let maxFixedExponent = 15      // `digits10` de double, como no Godot
    public static let minFixedExponent = -4

    public static func canonical(_ value: Double) -> String { format(value.isFinite, value == 0, value.sign == .minus, "\(value.magnitude)") }
    public static func canonical(_ value: Float) -> String { format(value.isFinite, value == 0, value.sign == .minus, "\(value.magnitude)") }

    /// Nome de `description` → (dígitos sem zeros nas pontas, posição da vírgula decimal `n`): valor = 0,DIGITOS × 10ⁿ.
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
        precondition(finite, "NaN e infinito não são permitidos em arquivos (ADR 0002)")
        if zero { return "0" }                       // `-0` vira `0`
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

    /// Reescreve o texto de um número lido no formato canônico (`1.0` → `1`, `-0` → `0`, `1E+2` → `100`).
    public static func canonical(text: String) -> String {
        if !text.contains(where: { ".eE".contains($0) }), let i = Int64(text) { return String(i) }
        // Caminho rápido: até 15 dígitos significativos o texto **já é** a menor representação do double mais
        // próximo (dois decimais distintos de ≤ 15 dígitos nunca caem no mesmo double), então basta reformatar.
        let negative = text.hasPrefix("-")
        let (digits, point) = decompose(negative ? String(text.dropFirst()) : text)
        if digits.isEmpty { return "0" }
        if digits.count <= 15 { return layout(digits: digits, point: point, negative: negative) }
        guard let d = Double(text), d.isFinite else { return text }
        return canonical(d)
    }

    /// Oráculo independente: o menor número de dígitos `p` tal que `%.{p-1}e` faz ida e volta, e esses dígitos.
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
