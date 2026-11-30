// Copyright © 2026 Luan Aiezza.

import CoreGraphics
import CoreText
import Foundation
import ForgeTextSpike

// S3: atlas de glifos com Core Text. Uso: TextSpike [a|b|c|d|e|f ...] (sem argumento roda tudo)

let selected = Set(CommandLine.arguments.dropFirst())
func wants(_ name: String) -> Bool { selected.isEmpty || selected.contains(name) }

func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
func mb(_ bytes: Int) -> String { String(format: "%.2f MB", Double(bytes) / 1_048_576) }
func glyphs(_ scalars: [UInt32], font: CTFont) -> [CGGlyph] {
    scalars.compactMap { scalar in
        let units = Array(String(UnicodeScalar(scalar)!).utf16)
        var out = [CGGlyph](repeating: 0, count: units.count)
        guard CTFontGetGlyphsForCharacters(font, units, &out, units.count), out[0] != 0 else { return nil }
        return out[0]
    }
}

// MARK: A — custo e memória do atlas

func experimentA() {
    print("\n== A. Custo e memória do atlas ==")
    let ascii = Array(0x20...0x7E as ClosedRange<UInt32>)
    print("ASCII (95 glifos), Helvetica, uma página de 512²:")
    for size in [12.0, 16, 24, 32, 48, 64] {
        let atlas = GlyphAtlas(pageSize: 512)
        let font = AtlasFont(name: "Helvetica", pixelSize: size)
        let t = now()
        for g in glyphs(ascii, font: font.font) { _ = atlas.entry(for: font, glyph: g) }
        let dt = now() - t
        print(String(format: "  %3.0f px: %3d glifos, %d páginas, %@ (uso %.0f%%), %.1f µs/glifo",
                     size, atlas.stats.glyphs, atlas.stats.pages, mb(atlas.stats.bytes), atlas.stats.utilization * 100,
                     dt / 95 * 1e6))
    }

    print("Zoom da câmera: o mesmo texto ASCII em 16 px × escala (um conjunto de glifos por escala):")
    let zoomAtlas = GlyphAtlas(pageSize: 512)
    var zoomFonts: [AtlasFont] = []
    for scale in [0.5, 1, 1.5, 2, 3, 4] {
        let font = AtlasFont(name: "Helvetica", pixelSize: 16 * scale)
        zoomFonts.append(font)
        for g in glyphs(ascii, font: font.font) { _ = zoomAtlas.entry(for: font, glyph: g) }
        print(String(format: "  até escala %.1f: %4d glifos, %d páginas, %@", scale, zoomAtlas.stats.glyphs,
                     zoomAtlas.stats.pages, mb(zoomAtlas.stats.bytes)))
    }

    print("CJK: 3.000 ideogramas (U+4E00…) em 32 px, PingFang SC, por tamanho de página:")
    let cjkFont = AtlasFont(name: "PingFang SC", pixelSize: 32)
    let cjk = glyphs(Array(0x4E00..<(0x4E00 + 3000)), font: cjkFont.font)
    for page in [256, 512, 1024, 2048] {
        let atlas = GlyphAtlas(pageSize: page)
        let t = now()
        var failed = 0
        for g in cjk where atlas.entry(for: cjkFont, glyph: g) == nil { failed += 1 }
        let dt = now() - t
        print(String(format: "  página %4d²: %4d glifos, %3d páginas, %@ (uso %.0f%%), %.1f µs/glifo, falhas %d",
                     page, atlas.stats.glyphs, atlas.stats.pages, mb(atlas.stats.bytes), atlas.stats.utilization * 100,
                     dt / Double(cjk.count) * 1e6, failed))
    }

    print("Emoji (U+1F300…1F64F, Apple Color Emoji, RGBA pré-multiplicado):")
    for size in [32.0, 64] {
        let font = AtlasFont(name: "Apple Color Emoji", pixelSize: size)
        let list = glyphs(Array(0x1F300...0x1F64F), font: font.font)
        let atlas = GlyphAtlas(pageSize: 1024)
        let t = now()
        for g in list { _ = atlas.entry(for: font, glyph: g) }
        print(String(format: "  %3.0f px: %3d emoji, %d páginas, %@ (uso %.0f%%), %.1f µs/glifo",
                     size, atlas.stats.glyphs, atlas.stats.pages, mb(atlas.stats.bytes), atlas.stats.utilization * 100,
                     (now() - t) / Double(max(1, list.count)) * 1e6))
    }

    print("Subpixel (16 px, ASCII): número de variantes por glifo:")
    for bins in [1, 2, 4, 8] {
        let atlas = GlyphAtlas(pageSize: 512)
        let font = AtlasFont(name: "Helvetica", pixelSize: 16)
        for g in glyphs(ascii, font: font.font) { for b in 0..<bins { _ = atlas.entry(for: font, glyph: g, subpixel: b, bins: bins) } }
        print(String(format: "  %d variantes: %4d glifos, %d páginas, %@", bins, atlas.stats.glyphs, atlas.stats.pages,
                     mb(atlas.stats.bytes)))
    }

    let atlas = GlyphAtlas(pageSize: 512)
    let font = AtlasFont(name: "Helvetica", pixelSize: 16)
    let list = glyphs(ascii, font: font.font)
    for g in list { _ = atlas.entry(for: font, glyph: g) }
    let n = 2_000_000
    let t = now()
    var sink = 0
    for i in 0..<n { sink &+= atlas.entry(for: font, glyph: list[i % list.count])?.x ?? 0 }
    print(String(format: "Consulta com acerto de cache (chave com String): %.0f ns/glifo (sink %d)", (now() - t) / Double(n) * 1e9, sink))
}

// MARK: B — zoom: bitmap reamostrado × SDF × rasterização direta

struct ErrorStats { var mae = 0.0; var edge = 0.0 }

func compare(_ candidate: [Double], oracle: GlyphBitmap) -> ErrorStats {
    var total = 0.0, edgeTotal = 0.0, edgeCount = 0
    for i in 0..<candidate.count {
        let o = Double(oracle.pixels[i]) / 255
        total += abs(candidate[i] - o)
        if o > 0.02 && o < 0.98 { edgeTotal += abs(candidate[i] - o); edgeCount += 1 }
    }
    return ErrorStats(mae: total / Double(candidate.count) * 255, edge: edgeCount == 0 ? 0 : edgeTotal / Double(edgeCount) * 255)
}

func experimentB() {
    print("\n== B. Zoom: erro (0–255) contra a rasterização direta no tamanho final ==")
    print("Base 32 px. 'bitmap' = bilinear a partir do bitmap de 32 px; 'sdf48'/'sdf96' = campo de distância gerado de 48/96 px (spread 6/10).")
    print("erro = média por pixel do quadro do glifo (MAE) | média só nos pixels de borda")
    let chars: [UInt32] = [0x61, 0x67, 0x57, 0x40, 0x65, 0x38]   // a g W @ e 8
    let base = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
    let sdfSources: [(name: String, size: Double, spread: Int)] = [("sdf48", 48, 6), ("sdf96", 96, 10)]
    print("escala  |  bitmap            |  sdf48             |  sdf96")
    for scale in [0.5, 0.75, 1.0, 1.25, 1.5, 2, 3, 4, 6] {
        let target = CTFontCreateWithName("Helvetica" as CFString, 32 * scale, nil)
        var bitmap = ErrorStats(), sdf = [ErrorStats](repeating: ErrorStats(), count: 2)
        for scalar in chars {
            let g = glyphs([scalar], font: base)[0]
            let gt = glyphs([scalar], font: target)[0]
            let oracle = GlyphRaster.rasterize(font: target, glyph: gt, margin: 2)
            let src = GlyphRaster.rasterize(font: base, glyph: g, margin: 2)
            let b = compare(ScaledGlyph.scaled(src, scale: scale, into: oracle), oracle: oracle)
            bitmap.mae += b.mae / Double(chars.count); bitmap.edge += b.edge / Double(chars.count)
            for (k, source) in sdfSources.enumerated() {
                let f = CTFontCreateWithName("Helvetica" as CFString, source.size, nil)
                let hi = GlyphRaster.rasterize(font: f, glyph: glyphs([scalar], font: f)[0], margin: source.spread)
                let field = ScaledGlyph.signedDistanceField(from: hi, spread: Double(source.spread))
                // O SDF vive no espaço do tamanho de origem; a escala relativa a ele é `32*scale/source.size`.
                let s = ScaledGlyph.scaledSDF(field, spread: Double(source.spread), scale: 32 * scale / source.size, into: oracle)
                let e = compare(s, oracle: oracle)
                sdf[k].mae += e.mae / Double(chars.count); sdf[k].edge += e.edge / Double(chars.count)
            }
        }
        print(String(format: "%5.2fx   | %5.2f | %5.1f     | %5.2f | %5.1f     | %5.2f | %5.1f", scale, bitmap.mae, bitmap.edge,
                     sdf[0].mae, sdf[0].edge, sdf[1].mae, sdf[1].edge))
    }
    print("(o SDF dá a mesma textura para todas as escalas: memória de 1 conjunto; o bitmap exige 1 conjunto por escala para ficar nítido)")
}

// MARK: C — posição subpixel: variantes por glifo × fidelidade

func renderLineViaCoreText(_ text: String, font: CTFont, width: Int, height: Int, baseline: Double, x0: Double) -> [Double] {
    var pixels = [UInt8](repeating: 0, count: width * height)
    pixels.withUnsafeMutableBytes { buffer in
        let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)!
        ctx.setShouldAntialias(true); ctx.setShouldSmoothFonts(false); ctx.setAllowsFontSmoothing(false)
        ctx.setAllowsFontSubpixelPositioning(true); ctx.setShouldSubpixelPositionFonts(true)
        ctx.setAllowsFontSubpixelQuantization(false); ctx.setShouldSubpixelQuantizeFonts(false)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        let line = CTLineCreateWithAttributedString(NSAttributedString(
            string: text, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font, NSAttributedString.Key(kCTLigatureAttributeName as String): 0]))
        ctx.textPosition = CGPoint(x: x0, y: Double(height) - baseline)
        CTLineDraw(line, ctx)
    }
    return pixels.map { Double($0) / 255 }
}

func renderLineViaAtlas(_ text: String, font: AtlasFont, atlas: GlyphAtlas, bins: Int, width: Int, height: Int,
                        baseline: Double, x0: Double) -> [Double] {
    var canvas = [Double](repeating: 0, count: width * height)
    let line = TextShaper.shape(text, font: font.font, kerning: true, ligatures: false)
    for glyph in line.glyphs {
        let px = x0 + glyph.x
        var ix = Int(floor(px))
        var bin = bins == 1 ? 0 : Int(((px - Double(ix)) * Double(bins)).rounded())
        if bin == bins { ix += 1; bin = 0 }
        guard let e = atlas.entry(for: font, glyph: glyph.glyph, subpixel: bin, bins: bins), e.page >= 0 else { continue }
        let page = atlas.pages[e.page]
        for j in 0..<e.height {
            let y = Int(baseline) - e.top + j
            guard y >= 0, y < height else { continue }
            for i in 0..<e.width {
                let x = ix + e.left + i
                guard x >= 0, x < width else { continue }
                let a = Double(page.pixels[(e.y + j) * page.width + e.x + i]) / 255
                let old = canvas[y * width + x]
                canvas[y * width + x] = 1 - (1 - old) * (1 - a)
            }
        }
    }
    return canvas
}

func experimentC() {
    print("\n== C. Posição subpixel: composição via atlas × CTLineDraw (oráculo) ==")
    let text = "The quick brown fox jumps over the lazy dog. AVATAR Wolf 0123456789"
    for size in [12.0, 16, 24] {
        let width = 900, height = 48
        let font = AtlasFont(name: "Helvetica", pixelSize: size)
        let oracle = renderLineViaCoreText(text, font: font.font, width: width, height: height, baseline: 32, x0: 4.3)
        print(String(format: "%.0f px:", size))
        for bins in [1, 2, 4, 8, 16, 64] {
            let atlas = GlyphAtlas(pageSize: 512)
            let image = renderLineViaAtlas(text, font: font, atlas: atlas, bins: bins, width: width, height: height, baseline: 32, x0: 4.3)
            var total = 0.0, ink = 0
            for i in 0..<image.count { total += abs(image[i] - oracle[i]); if oracle[i] > 0.02 { ink += 1 } }
            print(String(format: "   %d variantes: erro médio %.3f/255 no quadro, %.1f/255 por pixel com tinta, glifos no atlas %d",
                         bins, total / Double(image.count) * 255, total / Double(max(1, ink)) * 255, atlas.stats.glyphs))
        }
    }
    print("(o erro residual cai com mais variantes: é quantização da posição, não diferença de avanço/kerning)")
}

// MARK: D — determinismo

func fnv1a(_ bytes: [UInt8], into hash: inout UInt64) {
    for b in bytes { hash = (hash ^ UInt64(b)) &* 0x100_0000_01b3 }
}

func glyphSetHash(fontName: String, size: Double) -> String {
    let font = fontName == "system" ? CTFontCreateUIFontForLanguage(.system, size, nil)! : CTFontCreateWithName(fontName as CFString, size, nil)
    var hash: UInt64 = 0xcbf2_9ce4_8422_2325
    for g in glyphs(Array(0x20...0x7E as ClosedRange<UInt32>), font: font) {
        for sub in [0.0, 0.25, 0.5] { fnv1a(GlyphRaster.rasterize(font: font, glyph: g, subpixelX: sub).pixels, into: &hash) }
    }
    return String(format: "%016llx", hash)
}

func experimentD() {
    print("\n== D. Determinismo dos bitmaps de glifo (para golden images) ==")
    let version = ProcessInfo.processInfo.operatingSystemVersionString
    print("macOS \(version). Hash FNV-1a de ASCII × 3 subpixels:")
    for (name, size) in [("Helvetica", 16.0), ("Helvetica", 48), ("Menlo-Regular", 16), ("Times New Roman", 24), ("system", 16)] {
        let a = glyphSetHash(fontName: name, size: size), b = glyphSetHash(fontName: name, size: size)
        var viaThreads = Set<String>()
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: 8) { _ in
            let h = glyphSetHash(fontName: name, size: size)
            lock.lock(); viaThreads.insert(h); lock.unlock()
        }
        let real = name == "system" ? "system UI font" : CTFontCopyPostScriptName(CTFontCreateWithName(name as CFString, size, nil)) as String
        print("  \(real.padding(toLength: 22, withPad: " ", startingAt: 0)) \(String(format: "%4.0f", size)) px  \(a)  repetível: \(a == b)  8 threads iguais: \(viaThreads == [a])")
    }
    print("(`.SFNS-Regular` não é acessível por nome (cai em Times); a fonte do sistema deve vir de `CTFontCreateUIFontForLanguage` e muda entre versões do macOS: golden images devem usar fonte empacotada com o teste)")
}

// MARK: E — modelagem de texto

func experimentE() {
    print("\n== E. Modelagem de texto (CTLine) ==")
    func describe(_ title: String, _ text: String, fontName: String, size: Double = 32) {
        let font = CTFontCreateWithName(fontName as CFString, size, nil)
        let line = TextShaper.shape(text, font: font)
        let fonts = Array(Set(line.glyphs.map { CTFontCopyPostScriptName($0.font) as String })).sorted()
        print(String(format: "  %-26@ chars %2d  glifos %2d  largura %7.2f  fontes %@", title as NSString,
                     text.utf16.count, line.glyphs.count, line.width, fonts.joined(separator: ",")))
    }
    describe("latino", "Hello World", fontName: "Helvetica")
    describe("kerning AV (com)", "AVAVAV", fontName: "Helvetica")
    let font = CTFontCreateWithName("Helvetica" as CFString, 32, nil)
    print(String(format: "     sem kerning: %.2f  com: %.2f", TextShaper.shape("AVAVAV", font: font, kerning: false).width,
                 TextShaper.shape("AVAVAV", font: font, kerning: true).width))
    for name in ["Baskerville", "Zapfino", "Hoefler Text"] {
        let f = CTFontCreateWithName(name as CFString, 32, nil)
        let on = TextShaper.shape("office fi ffl", font: f, ligatures: true), off = TextShaper.shape("office fi ffl", font: f, ligatures: false)
        print("  ligaduras \(name): glifos com \(on.glyphs.count) × sem \(off.glyphs.count)")
    }
    describe("árabe (RTL)", "مرحبا بالعالم", fontName: "Helvetica", size: 28)
    describe("hebraico (RTL)", "שלום עולם", fontName: "Helvetica", size: 28)
    describe("japonês (fallback)", "こんにちは世界", fontName: "Helvetica")
    describe("hindi (conjuntos)", "नमस्ते दुनिया", fontName: "Helvetica")
    describe("tailandês", "สวัสดีชาวโล��", fontName: "Helvetica")
    describe("emoji + ZWJ família", "👨‍👩‍👧‍👦", fontName: "Helvetica")
    describe("emoji bandeira", "🇧🇷", fontName: "Helvetica")
    describe("e + acento combinante", "e\u{0301}a\u{0308}", fontName: "Helvetica")
    let rtl = TextShaper.shape("abc مرحبا def", font: CTFontCreateWithName("Helvetica" as CFString, 24, nil))
    print("  bidi 'abc مرحبا def': stringIndex por glifo = \(rtl.glyphs.map(\.stringIndex))")
    let zwj = TextShaper.shape("👨‍👩‍👧‍👦", font: font)
    print("  ZWJ: 11 unidades UTF-16 → \(zwj.glyphs.count) glifo(s), stringIndex \(zwj.glyphs.map(\.stringIndex))")
}

// MARK: F — presente no GPU não faz parte deste spike (ver SPIKES.md)

if wants("a") { experimentA() }
if wants("b") { experimentB() }
if wants("c") { experimentC() }
if wants("d") { experimentD() }
if wants("e") { experimentE() }
