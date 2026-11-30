// Copyright © 2026 Luan Aiezza.

import CoreGraphics
import CoreText
import Foundation

/// Fonte já resolvida para um tamanho em **pixels** (tamanho lógico × escala da câmera/tela).
public final class AtlasFont: @unchecked Sendable {
    public let font: CTFont
    public let id: String
    public let pixelSize: Double
    public let isColor: Bool

    public init(_ font: CTFont) {
        self.font = font
        pixelSize = CTFontGetSize(font)
        id = "\(CTFontCopyPostScriptName(font)):\(Int((pixelSize * 64).rounded()))"
        isColor = GlyphRaster.isColor(font)
    }

    public convenience init(name: String, pixelSize: Double) {
        self.init(CTFontCreateWithName(name as CFString, pixelSize, nil))
    }
}

public struct GlyphKey: Hashable, Sendable {
    public var font: String
    public var glyph: UInt16
    /// Fração de pixel em X quantizada (0..<bins).
    public var subpixel: UInt8
}

public struct GlyphEntry: Equatable, Sendable {
    public var page: Int
    /// Retângulo do bitmap dentro da página, **sem** o gutter.
    public var x: Int, y: Int, width: Int, height: Int
    public var left: Int, top: Int
    public var advance: Double
    public var isColor: Bool
}

public struct AtlasStats: Sendable {
    public var glyphs = 0
    public var pages = 0
    public var bytes = 0
    public var usedBytes = 0
    public var rasterSeconds = 0.0
    public var hits = 0
    public var misses = 0
    public var utilization: Double { bytes == 0 ? 0 : Double(usedBytes) / Double(bytes) }
}

/// Atlas dinâmico de glifos: páginas alpha8 e RGBA separadas, empacotadas por prateleiras (como o Godot).
public final class GlyphAtlas {
    public struct Page {
        public var width: Int, height: Int
        public var bytesPerPixel: Int
        public var packer: ShelfPacker
        public var pixels: [UInt8]
        public var dirty = true
    }

    public let pageSize: Int
    public let gutter: Int
    public let maxPageSize: Int
    public private(set) var pages: [Page] = []
    public private(set) var stats = AtlasStats()
    private var entries: [GlyphKey: GlyphEntry] = [:]

    /// `pageSize` inicial como no Godot (`max(size/8, 256)` → potência de 2); `gutter` de 1 px (S1).
    public init(pageSize: Int = 512, gutter: Int = 1) {
        self.pageSize = pageSize
        self.gutter = gutter
        maxPageSize = pageSize
    }

    public func markClean(_ page: Int) { pages[page].dirty = false }

    public func entry(for font: AtlasFont, glyph: CGGlyph, subpixel: Int = 0, bins: Int = 1) -> GlyphEntry? {
        let key = GlyphKey(font: font.id, glyph: glyph, subpixel: UInt8(subpixel))
        if let hit = entries[key] { stats.hits += 1; return hit }
        stats.misses += 1
        let started = DispatchTime.now().uptimeNanoseconds
        let bitmap = GlyphRaster.rasterize(font: font.font, glyph: glyph, subpixelX: Double(subpixel) / Double(bins))
        stats.rasterSeconds += Double(DispatchTime.now().uptimeNanoseconds - started) / 1e9
        guard let entry = insert(bitmap) else { return nil }
        entries[key] = entry
        stats.glyphs += 1
        return entry
    }

    private func insert(_ bitmap: GlyphBitmap) -> GlyphEntry? {
        if bitmap.isEmpty {
            return GlyphEntry(
                page: -1, x: 0, y: 0, width: 0, height: 0, left: 0, top: 0, advance: bitmap.advance, isColor: false)
        }
        let w = bitmap.width + 2 * gutter, h = bitmap.height + 2 * gutter
        guard w <= pageSize, h <= pageSize else { return nil }
        var placement: (page: Int, x: Int, y: Int)?
        for i in pages.indices where pages[i].bytesPerPixel == bitmap.bytesPerPixel {
            if let p = pages[i].packer.pack(width: w, height: h) { placement = (i, p.x, p.y); break }
        }
        if placement == nil {
            var page = Page(
                width: pageSize, height: pageSize, bytesPerPixel: bitmap.bytesPerPixel,
                packer: ShelfPacker(width: pageSize, height: pageSize),
                pixels: [UInt8](repeating: 0, count: pageSize * pageSize * bitmap.bytesPerPixel))
            guard let p = page.packer.pack(width: w, height: h) else { return nil }
            pages.append(page)
            placement = (pages.count - 1, p.x, p.y)
            stats.pages += 1
            stats.bytes += pageSize * pageSize * bitmap.bytesPerPixel
        }
        guard let placement else { return nil }
        let bpp = bitmap.bytesPerPixel
        for row in 0..<bitmap.height {
            let src = row * bitmap.width * bpp
            let dst = ((placement.y + gutter + row) * pageSize + placement.x + gutter) * bpp
            pages[placement.page].pixels.replaceSubrange(
                dst..<(dst + bitmap.width * bpp), with: bitmap.pixels[src..<(src + bitmap.width * bpp)])
        }
        pages[placement.page].dirty = true
        stats.usedBytes += bitmap.width * bitmap.height * bpp
        return GlyphEntry(
            page: placement.page, x: placement.x + gutter, y: placement.y + gutter, width: bitmap.width,
            height: bitmap.height, left: bitmap.left, top: bitmap.top, advance: bitmap.advance,
            isColor: bpp == 4)
    }
}
