// Copyright © 2026 Luan Aiezza.

import CoreGraphics
import CoreText
import Foundation

public struct ShapedGlyph {
    public var glyph: CGGlyph
    /// Posição da origem do glifo (X para a direita, Y para cima), em pixels.
    public var x: Double
    public var y: Double
    /// Índice (UTF-16) do primeiro caractere do cluster, para cursor e seleção.
    public var stringIndex: Int
    /// Fonte do trecho: pode ser diferente da pedida (fallback, p. ex. emoji).
    public var font: CTFont
}

public struct ShapedLine {
    public var glyphs: [ShapedGlyph]
    public var width: Double
    public var ascent: Double
    public var descent: Double
    public var leading: Double
}

public enum TextShaper {
    public static func shape(_ text: String, font: CTFont, kerning: Bool = true, ligatures: Bool = true) -> ShapedLine {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        if !kerning { attributes[kCTKernAttributeName] = 0 }
        attributes[kCTLigatureAttributeName] = ligatures ? 1 : 0
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes as [NSAttributedString.Key: Any]))
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        var result: [ShapedGlyph] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {   // swiftlint:disable:this force_cast
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            let attrs = CTRunGetAttributes(run) as NSDictionary
            let runFont = (attrs[kCTFontAttributeName] as! CTFont?) ?? font   // swiftlint:disable:this force_cast
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            var indices = [CFIndex](repeating: 0, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            CTRunGetStringIndices(run, CFRange(location: 0, length: 0), &indices)
            for i in 0..<count {
                result.append(ShapedGlyph(
                    glyph: glyphs[i], x: Double(positions[i].x), y: Double(positions[i].y), stringIndex: indices[i],
                    font: runFont))
            }
        }
        return ShapedLine(glyphs: result, width: width, ascent: ascent, descent: descent, leading: leading)
    }
}
