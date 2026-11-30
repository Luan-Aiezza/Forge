// Copyright © 2026 Luan Aiezza.

import ForgeMath

/// Trecho de texto com estilo: `RichText` vira uma lista deles (`BBCode.parse`).
public struct TextRun: Equatable, Sendable {
    public var text: String
    public var color: SIMD4<Float>?
    public var underline: Bool
    public var bold = false
    public var italic = false
    /// Começa numa linha nova (`[br]` ou `\n` antes dele).
    public var newLine: Bool
}

public enum BBCode {
    static let names: [String: SIMD4<Float>] = [
        "red": SIMD4(1, 0.2, 0.2, 1), "green": SIMD4(0.3, 0.9, 0.3, 1), "blue": SIMD4(0.3, 0.5, 1, 1), "yellow": SIMD4(1, 0.9, 0.2, 1),
        "white": .one, "black": SIMD4(0, 0, 0, 1), "gray": SIMD4(0.6, 0.6, 0.6, 1), "orange": SIMD4(1, 0.6, 0.1, 1),
        "cyan": SIMD4(0.2, 0.9, 0.9, 1), "magenta": SIMD4(0.9, 0.3, 0.9, 1),
    ]

    /// `#rgb`, `#rrggbb`, `#rrggbbaa` ou um nome conhecido.
    public static func color(_ s: String) -> SIMD4<Float>? {
        let t = s.trimmingCharacters(in: .whitespaces).lowercased()
        if let c = names[t] { return c }
        guard t.hasPrefix("#") else { return nil }
        var hex = String(t.dropFirst())
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6 || hex.count == 8, let v = UInt32(hex, radix: 16) else { return nil }
        let r, g, b, a: UInt32
        if hex.count == 6 { (r, g, b, a) = ((v >> 16) & 255, (v >> 8) & 255, v & 255, 255) } else { (r, g, b, a) = ((v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255) }
        return SIMD4(Float(r), Float(g), Float(b), Float(a)) / 255
    }

    /// Tags desconhecidas ou mal fechadas viram texto comum; `[/color]` sem abertura é ignorada.
    public static func parse(_ source: String) -> [TextRun] {
        var runs: [TextRun] = []
        var colors: [SIMD4<Float>] = []
        var underline = 0, bold = 0, italic = 0
        var buffer = ""
        var pendingNewLine = false
        func flush() {
            guard !buffer.isEmpty else { return }
            runs.append(TextRun(text: buffer, color: colors.last, underline: underline > 0, bold: bold > 0, italic: italic > 0, newLine: pendingNewLine))
            buffer = ""; pendingNewLine = false
        }
        let chars = Array(source)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if ch == "\n" { flush(); pendingNewLine = true; i += 1; continue }
            if ch == "[", let close = chars[i...].firstIndex(of: "]"), close - i <= 40 {
                let tag = String(chars[(i + 1)..<close])
                var handled = true
                switch tag {
                case "br": flush(); pendingNewLine = true
                case "u": flush(); underline += 1
                case "/u": flush(); underline = max(0, underline - 1)
                case "b": flush(); bold += 1
                case "/b": flush(); bold = max(0, bold - 1)
                case "i": flush(); italic += 1
                case "/i": flush(); italic = max(0, italic - 1)
                case "/color": flush(); if !colors.isEmpty { colors.removeLast() }
                default:
                    if tag.hasPrefix("color="), let c = color(String(tag.dropFirst(6))) { flush(); colors.append(c) } else { handled = false }
                }
                if handled { i = close + 1; continue }
            }
            buffer.append(ch); i += 1
        }
        flush()
        return runs
    }
}
