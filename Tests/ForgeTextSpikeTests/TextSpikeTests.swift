// Copyright © 2026 Luan Aiezza.

import CoreText
import Foundation
import Testing
@testable import ForgeTextSpike

@Suite struct ShelfPackerTests {
    private struct Rect { var x: Int, y: Int, w: Int, h: Int }

    private func overlaps(_ a: Rect, _ b: Rect) -> Bool {
        a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
    }

    @Test func sameHeightFillsOneShelfLeftToRight() {
        var packer = ShelfPacker(width: 100, height: 100)
        let a = packer.pack(width: 30, height: 10), b = packer.pack(width: 40, height: 10)
        #expect(a?.x == 0 && a?.y == 0 && b?.x == 30 && b?.y == 0)
        #expect(packer.shelfCount == 1)
    }

    @Test func shorterRectPrefersTheShelfWithLeastWasteAndTallerOpensANewOne() {
        var packer = ShelfPacker(width: 100, height: 100)
        _ = packer.pack(width: 100, height: 20)    // prateleira 0 (h 20), cheia na largura
        _ = packer.pack(width: 10, height: 12)     // prateleira 1 (h 12, y 20)
        let p = packer.pack(width: 10, height: 11) // só a prateleira 1 tem largura livre; sobra 1 px de altura
        #expect(p?.y == 20)
        let q = packer.pack(width: 10, height: 30) // mais alto que as existentes: nova prateleira abaixo
        #expect(q?.y == 32)
    }

    @Test func rejectsWhatDoesNotFit() {
        var packer = ShelfPacker(width: 64, height: 64)
        #expect(packer.pack(width: 65, height: 1) == nil)
        #expect(packer.pack(width: 1, height: 65) == nil)
        #expect(packer.pack(width: 64, height: 64) != nil)
        #expect(packer.pack(width: 1, height: 1) == nil)
    }

    @Test(arguments: Array(1...40))
    func randomPackingNeverOverlapsAndStaysInBounds(seed: Int) {
        var state = UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1
        func next(_ n: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(n))
        }
        var packer = ShelfPacker(width: 256, height: 256)
        var placed: [Rect] = []
        for _ in 0..<400 {
            let w = 3 + next(40), h = 3 + next(40)
            guard let p = packer.pack(width: w, height: h) else { continue }
            let r = Rect(x: p.x, y: p.y, w: w, h: h)
            #expect(r.x >= 0 && r.y >= 0 && r.x + r.w <= 256 && r.y + r.h <= 256)
            #expect(!placed.contains { overlaps($0, r) })
            placed.append(r)
        }
        #expect(placed.count > 20)
    }
}

@Suite struct GlyphRasterTests {
    private func glyph(_ ch: Character, font: CTFont) -> CGGlyph {
        var glyphs = [CGGlyph](repeating: 0, count: 2)
        let chars = Array(String(ch).utf16)
        CTFontGetGlyphsForCharacters(font, chars, &glyphs, chars.count)
        return glyphs[0]
    }

    private func centroidX(_ b: GlyphBitmap) -> Double {
        var sum = 0.0, weight = 0.0
        for j in 0..<b.height {
            for i in 0..<b.width {
                let v = Double(b.pixels[j * b.width + i])
                sum += v * (Double(b.left + i) + 0.5)
                weight += v
            }
        }
        return sum / weight
    }

    @Test func letterHasInkAboveBaselineAndSpaceIsEmpty() {
        let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let a = GlyphRaster.rasterize(font: font, glyph: glyph("A", font: font))
        #expect(!a.isEmpty && a.pixels.contains { $0 > 200 } && a.top > 15 && a.top < 40 && a.advance > 15)
        let space = GlyphRaster.rasterize(font: font, glyph: glyph(" ", font: font))
        #expect(space.isEmpty && space.advance > 5)
    }

    @Test func subpixelOffsetMovesTheInkByThatFraction() {
        let font = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
        let g = glyph("l", font: font)
        let base = centroidX(GlyphRaster.rasterize(font: font, glyph: g, subpixelX: 0))
        for fraction in [0.25, 0.5, 0.75] {
            let shifted = centroidX(GlyphRaster.rasterize(font: font, glyph: g, subpixelX: fraction))
            #expect(abs((shifted - base) - fraction) < 0.08, "fração \(fraction): deslocou \(shifted - base)")
        }
    }

    @Test func rasterizationIsDeterministicAcrossCallsAndThreads() async {
        let font = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
        let g = glyph("g", font: font)
        let reference = GlyphRaster.rasterize(font: font, glyph: g, subpixelX: 0.25)
        let results = await withTaskGroup(of: GlyphBitmap.self) { group in
            for _ in 0..<8 {
                group.addTask {
                    let f = CTFontCreateWithName("Helvetica" as CFString, 28, nil)
                    var gl = CGGlyph(0)
                    var ch = UniChar(0x67)
                    CTFontGetGlyphsForCharacters(f, &ch, &gl, 1)
                    return GlyphRaster.rasterize(font: f, glyph: gl, subpixelX: 0.25)
                }
            }
            return await group.reduce(into: [GlyphBitmap]()) { $0.append($1) }
        }
        #expect(results.count == 8 && results.allSatisfy { $0 == reference })
    }

    @Test func emojiComesOutAsPremultipliedRGBAWithColor() {
        let base = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
        let line = TextShaper.shape("😀", font: base)
        guard let g = line.glyphs.first else { Issue.record("sem glifo"); return }
        let bitmap = GlyphRaster.rasterize(font: g.font, glyph: g.glyph)
        #expect(GlyphRaster.isColor(g.font) && bitmap.bytesPerPixel == 4 && !bitmap.isEmpty)
        var coloured = false
        for i in stride(from: 0, to: bitmap.pixels.count, by: 4) {
            let r = bitmap.pixels[i], g = bitmap.pixels[i + 1], b = bitmap.pixels[i + 2], a = bitmap.pixels[i + 3]
            #expect(r <= a && g <= a && b <= a)   // pré-multiplicado
            if a > 200 && (Int(r) - Int(b)).magnitude > 60 { coloured = true }
        }
        #expect(coloured)
    }
}

@Suite struct GlyphAtlasTests {
    private let font = AtlasFont(name: "Helvetica", pixelSize: 24)

    private func glyph(_ ch: UniChar, in font: AtlasFont) -> CGGlyph {
        var gl = CGGlyph(0)
        var c = ch
        CTFontGetGlyphsForCharacters(font.font, &c, &gl, 1)
        return gl
    }

    @Test func secondRequestIsACacheHitWithTheSameEntry() {
        let atlas = GlyphAtlas()
        let a = atlas.entry(for: font, glyph: glyph(0x41, in: font))
        let b = atlas.entry(for: font, glyph: glyph(0x41, in: font))
        #expect(a != nil && a == b)
        #expect(atlas.stats.hits == 1 && atlas.stats.misses == 1 && atlas.stats.glyphs == 1)
    }

    @Test func differentSubpixelBinsAreDifferentEntries() {
        let atlas = GlyphAtlas()
        let g = glyph(0x6C, in: font)
        let e0 = atlas.entry(for: font, glyph: g, subpixel: 0, bins: 4)
        let e1 = atlas.entry(for: font, glyph: g, subpixel: 1, bins: 4)
        #expect(e0 != e1 && atlas.stats.glyphs == 2)
    }

    @Test func atlasPixelsEqualTheRasterizedBitmapAndGuttersStayEmpty() {
        let atlas = GlyphAtlas(pageSize: 256, gutter: 1)
        let g = glyph(0x57, in: font)
        guard let e = atlas.entry(for: font, glyph: g) else { Issue.record("sem entrada"); return }
        let bitmap = GlyphRaster.rasterize(font: font.font, glyph: g)
        let page = atlas.pages[e.page]
        for j in 0..<e.height {
            let start = (e.y + j) * page.width + e.x
            #expect(Array(page.pixels[start..<(start + e.width)]) == Array(bitmap.pixels[(j * e.width)..<((j + 1) * e.width)]))
        }
        // gutter: linha acima e coluna à esquerda sem tinta
        #expect(page.pixels[((e.y - 1) * page.width + e.x)..<((e.y - 1) * page.width + e.x + e.width)].allSatisfy { $0 == 0 })
        #expect((0..<e.height).allSatisfy { page.pixels[(e.y + $0) * page.width + e.x - 1] == 0 })
    }

    @Test func manyGlyphsNeverOverlapInsideAPage() {
        let atlas = GlyphAtlas(pageSize: 256)
        var rects: [[(Int, Int, Int, Int)]] = []
        for scalar in 0x21..<0x7F {
            let g = glyph(UniChar(scalar), in: font)
            if let e = atlas.entry(for: font, glyph: g), e.page >= 0 {
                while rects.count <= e.page { rects.append([]) }
                for r in rects[e.page] {
                    #expect(!(e.x < r.0 + r.2 && r.0 < e.x + e.width && e.y < r.1 + r.3 && r.1 < e.y + e.height))
                }
                rects[e.page].append((e.x, e.y, e.width, e.height))
            }
        }
        #expect(atlas.stats.glyphs > 80)
    }

    @Test func colorGlyphsGoToTheirOwnRGBAPage() {
        let atlas = GlyphAtlas(pageSize: 256)
        _ = atlas.entry(for: font, glyph: glyph(0x41, in: font))
        let line = TextShaper.shape("😀", font: font.font)
        let emojiFont = AtlasFont(line.glyphs[0].font)
        let e = atlas.entry(for: emojiFont, glyph: line.glyphs[0].glyph)
        #expect(e?.isColor == true && atlas.pages.count == 2 && Set(atlas.pages.map(\.bytesPerPixel)) == [1, 4])
    }

    @Test func glyphLargerThanThePageIsRejected() {
        let atlas = GlyphAtlas(pageSize: 32)
        let big = AtlasFont(name: "Helvetica", pixelSize: 200)
        #expect(atlas.entry(for: big, glyph: glyph(0x57, in: big)) == nil)
    }
}

@Suite struct TextShaperTests {
    @Test func kerningNarrowsAVAndCanBeDisabled() {
        let font = CTFontCreateWithName("Helvetica" as CFString, 64, nil)
        let on = TextShaper.shape("AV", font: font, kerning: true)
        let off = TextShaper.shape("AV", font: font, kerning: false)
        #expect(on.width < off.width - 1, "com kerning \(on.width), sem \(off.width)")
    }

    @Test func stringIndicesAreMonotonicAndGlyphXIncreasesForLatin() {
        let line = TextShaper.shape("Hello, mundo!", font: CTFontCreateWithName("Helvetica" as CFString, 20, nil))
        #expect(line.glyphs.count == 13)
        #expect(zip(line.glyphs, line.glyphs.dropFirst()).allSatisfy { $0.x < $1.x && $0.stringIndex < $1.stringIndex })
    }

    @Test func arabicIsShapedRightToLeftWithClusterIndices() {
        let line = TextShaper.shape("مرحبا", font: CTFontCreateWithName("Helvetica" as CFString, 24, nil))
        #expect(line.glyphs.count >= 3 && line.width > 20)
        // Em RTL o primeiro glifo desenhado (menor X) pertence ao último caractere.
        let sorted = line.glyphs.sorted { $0.x < $1.x }
        #expect(sorted.first!.stringIndex > sorted.last!.stringIndex)
    }

    @Test func missingGlyphsFallBackToAnotherFont() {
        let base = CTFontCreateWithName("Helvetica" as CFString, 24, nil)
        let line = TextShaper.shape("a日b", font: base)
        let names = Set(line.glyphs.map { CTFontCopyPostScriptName($0.font) as String })
        #expect(names.count >= 2, "esperava fonte de reserva para CJK: \(names)")
    }
}

@Suite struct SDFTests {
    private func disc(radius: Double, size: Int) -> GlyphBitmap {
        var pixels = [UInt8](repeating: 0, count: size * size)
        let c = Double(size) / 2
        for j in 0..<size {
            for i in 0..<size {
                let d = ((Double(i) + 0.5 - c) * (Double(i) + 0.5 - c) + (Double(j) + 0.5 - c) * (Double(j) + 0.5 - c)).squareRoot()
                pixels[j * size + i] = d <= radius ? 255 : 0
            }
        }
        return GlyphBitmap(width: size, height: size, left: -size / 2, top: size / 2, advance: 0, bytesPerPixel: 1, pixels: pixels)
    }

    @Test func distanceIsSignedAndMatchesTheGeometry() {
        let spread = 8.0
        let sdf = ScaledGlyph.signedDistanceField(from: disc(radius: 16, size: 64), spread: spread)
        func v(_ i: Int, _ j: Int) -> UInt8 { sdf.pixels[j * 64 + i] }
        #expect(v(32, 32) == 255)                      // centro: muito dentro (saturado)
        #expect(v(1, 1) == 0)                          // canto: muito fora (saturado)
        // Centro do pixel i=52 está a 20,5 do centro: 4,5 px fora da borda (raio 16) → d = -4,5 → v ≈ 56.
        #expect(abs(Int(v(32 + 20, 32)) - 56) <= 3)
        // i=44: 12,5 do centro → 3,5 px dentro → d = +3,5 → v ≈ 183.
        #expect(abs(Int(v(32 + 12, 32)) - 183) <= 3)
    }

    @Test func scaleOneReproducesTheCoverageOfTheSourceAndSDFReconstructsIt() {
        let source = disc(radius: 12, size: 48)
        let id = ScaledGlyph.scaled(source, scale: 1, into: source)
        #expect(zip(id, source.pixels).allSatisfy { abs($0 - Double($1) / 255) < 1e-9 })
        let spread = 6.0
        let sdf = ScaledGlyph.signedDistanceField(from: disc(radius: 12, size: 48), spread: spread)
        let rebuilt = ScaledGlyph.scaledSDF(sdf, spread: spread, scale: 1, into: source)
        let wrong = zip(rebuilt, source.pixels).filter { abs($0 - Double($1) / 255) > 0.55 }.count
        #expect(wrong == 0)
    }
}
