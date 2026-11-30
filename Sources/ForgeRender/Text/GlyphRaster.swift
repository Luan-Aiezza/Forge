// Copyright © 2026 Luan Aiezza.

import CoreGraphics
import CoreText
import Foundation

/// Bitmap de um glifo. `alpha8`: cobertura (1 byte). `rgba`: cor pré-multiplicada (emoji).
public struct GlyphBitmap: Equatable, Sendable {
    public var width: Int
    public var height: Int
    /// Pixels do canto esquerdo da origem do glifo até o primeiro pixel (pode ser negativo).
    public var left: Int
    /// Pixels da linha de base até o topo do bitmap (Y para cima).
    public var top: Int
    public var advance: Double
    public var bytesPerPixel: Int
    public var pixels: [UInt8]
    public var isEmpty: Bool { width == 0 || height == 0 }
}

public enum GlyphRaster {
    public static func isColor(_ font: CTFont) -> Bool { CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs) }

    /// Rasteriza `glyph` na escala do próprio `font` (o tamanho do `CTFont` já é em **pixels**).
    /// `subpixelX` em 0..<1 desloca o glifo para a direita. Suavização de fonte (LCD/engrossamento) desligada,
    /// para o atlas depender só da cobertura (equivalente ao FreeType sem LCD do Godot).
    public static func rasterize(font: CTFont, glyph: CGGlyph, subpixelX: Double = 0, margin: Int = 1) -> GlyphBitmap {
        var g = glyph
        var advanceSize = CGSize.zero
        let advance = CTFontGetAdvancesForGlyphs(font, .horizontal, &g, &advanceSize, 1)
        var rect = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(font, .horizontal, &g, &rect, 1)
        guard !rect.isNull, rect.width > 0, rect.height > 0 else {
            return GlyphBitmap(width: 0, height: 0, left: 0, top: 0, advance: advance, bytesPerPixel: 1, pixels: [])
        }
        let color = isColor(font)
        let x0 = Int(floor(rect.minX)) - margin
        let x1 = Int(ceil(rect.maxX + subpixelX)) + margin
        let y0 = Int(floor(rect.minY)) - margin
        let y1 = Int(ceil(rect.maxY)) + margin
        let w = x1 - x0, h = y1 - y0
        let bpp = color ? 4 : 1
        var pixels = [UInt8](repeating: 0, count: w * h * bpp)
        pixels.withUnsafeMutableBytes { buffer in
            let context: CGContext?
            if color {
                context = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            } else {
                context = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            }
            guard let context else { return }
            context.setShouldAntialias(true)
            context.setShouldSmoothFonts(false)
            context.setAllowsFontSmoothing(false)
            context.setAllowsFontSubpixelPositioning(true)
            context.setShouldSubpixelPositionFonts(true)
            context.setAllowsFontSubpixelQuantization(false)
            context.setShouldSubpixelQuantizeFonts(false)
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            var position = CGPoint(x: Double(-x0) + subpixelX, y: Double(-y0))
            CTFontDrawGlyphs(font, &g, &position, 1, context)
        }
        return GlyphBitmap(width: w, height: h, left: x0, top: y1, advance: advance, bytesPerPixel: bpp, pixels: pixels)
    }
}
