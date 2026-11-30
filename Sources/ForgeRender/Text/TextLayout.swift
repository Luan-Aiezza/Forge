// Copyright © 2026 Luan Aiezza.

import CoreGraphics
import CoreText
import Foundation
import ForgeScene

/// Layout de texto (3.9): quebra por `\n` e por largura máxima (guloso, por palavras), alinhamento e métricas.
/// Coordenadas em pixels, Y para baixo, origem no canto superior esquerdo do bloco.
public struct TextLayout {
    public struct Glyph {
        public var glyph: CGGlyph
        public var font: CTFont
        /// Origem do glifo (na linha de base), relativa ao bloco.
        public var x: Double
        public var y: Double
    }

    public struct Line { public var glyphs: [Glyph]; public var width: Double; public var baseline: Double }

    public var lines: [Line]
    public var width: Double
    public var height: Double

    /// `fontName`: nome PostScript/família; vazio = fonte do sistema. `maxWidth` 0 = sem quebra automática.
    public static func make(text: String, fontName: String, size: Double, maxWidth: Double, align: TextAlign) -> TextLayout {
        let size = min(max(size, 1), 1024)
        let font = fontName.isEmpty ? CTFontCreateUIFontForLanguage(.system, size, nil)! : CTFontCreateWithName(fontName as CFString, size, nil)
        var rawLines: [String] = []
        for paragraph in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if maxWidth <= 0 { rawLines.append(String(paragraph)); continue }
            var current = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: false) {
                let candidate = current.isEmpty ? String(word) : current + " " + word
                if current.isEmpty || TextShaper.shape(candidate, font: font).width <= maxWidth {
                    current = candidate
                } else {
                    rawLines.append(current)
                    current = String(word)
                }
            }
            rawLines.append(current)
        }
        var lines: [Line] = []
        var y = 0.0
        let shaped = rawLines.map { TextShaper.shape($0, font: font) }
        let blockWidth = maxWidth > 0 ? maxWidth : (shaped.map(\.width).max() ?? 0)
        for s in shaped {
            let lineHeight = (s.ascent + s.descent + s.leading).rounded(.up)
            let baseline = y + s.ascent.rounded(.up)
            let dx: Double
            switch align {
            case .left: dx = 0
            case .center: dx = (blockWidth - s.width) / 2
            case .right: dx = blockWidth - s.width
            }
            lines.append(Line(glyphs: s.glyphs.map { Glyph(glyph: $0.glyph, font: $0.font, x: dx + $0.x, y: baseline) }, width: s.width, baseline: baseline))
            y += lineHeight
        }
        return TextLayout(lines: lines, width: blockWidth, height: y)
    }
}
