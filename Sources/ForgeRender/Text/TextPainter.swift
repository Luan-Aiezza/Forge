// Copyright © 2026 Luan Aiezza.

import CoreText
import Foundation
import ForgeMath
import ForgeScene
import Metal

/// Converte `Text` em instâncias de sprite usando o atlas de glifos (S3): páginas `r8Unorm` com swizzle
/// `(1,1,1,r)` para usar o **mesmo shader** do sprite (cor sólida × cobertura), e RGBA pré-multiplicado para emoji.
final class TextPainter {
    private struct LayoutKey: Hashable { var text: String; var font: String; var size: Float; var maxWidth: Float; var align: String }
    private let device: MTLDevice
    private let atlas = GlyphAtlas(pageSize: 1024)
    private var layouts: [LayoutKey: TextLayout] = [:]
    private var fonts: [String: AtlasFont] = [:]
    private var pageBase: [Int: MTLTexture] = [:]
    private var pageID: [Int: Int] = [:]

    init(device: MTLDevice) { self.device = device }

    private func atlasFont(_ font: CTFont) -> AtlasFont {
        let key = "\(CTFontCopyPostScriptName(font)):\(CTFontGetSize(font))"
        if let f = fonts[key] { return f }
        let f = AtlasFont(font)
        fonts[key] = f
        return f
    }

    func layout(_ t: Text) -> TextLayout {
        let name = URL(fileURLWithPath: t.font.path).deletingPathExtension().lastPathComponent
        let key = LayoutKey(text: t.text, font: t.font.isNone ? "" : name, size: t.size, maxWidth: t.maxWidth, align: t.align.rawValue)
        if let l = layouts[key] { return l }
        if layouts.count > 512 { layouts.removeAll() }   // limite simples do cache
        let l = TextLayout.make(text: t.text, fontName: key.font, size: Double(t.size), maxWidth: Double(t.maxWidth), align: t.align)
        layouts[key] = l
        return l
    }

    /// Garante a textura da página e devolve seu id no `SpriteRenderer`.
    private func texture(forPage index: Int, sprites: SpriteRenderer) -> Int {
        let page = atlas.pages[index]
        if pageBase[index] == nil {
            let color = page.bytesPerPixel == 4
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: color ? .rgba8Unorm : .r8Unorm, width: page.width, height: page.height, mipmapped: false)
            d.usage = .shaderRead
            #if os(macOS)
            d.storageMode = .managed
            #else
            d.storageMode = .shared
            #endif
            let base = device.makeTexture(descriptor: d)!
            pageBase[index] = base
            let view = color ? base : base.makeTextureView(pixelFormat: .r8Unorm, textureType: .type2D, levels: 0..<1, slices: 0..<1,
                                                           swizzle: MTLTextureSwizzleChannels(red: .one, green: .one, blue: .one, alpha: .red))!
            pageID[index] = sprites.addTexture(view)
        }
        return pageID[index]!
    }

    /// Instâncias do texto na ordem de desenho; o `transform` leva o canto superior esquerdo do bloco ao mundo.
    func emit(_ t: Text, _ m: Transform2D, sprites: SpriteRenderer, into emit: (SpriteInstance, SpriteState) -> Void) {
        guard !t.text.isEmpty else { return }
        let l = layout(t)
        var batch: [(SpriteInstance, Int, Bool)] = []
        for line in l.lines {
            for g in line.glyphs {
                guard let e = atlas.entry(for: atlasFont(g.font), glyph: g.glyph), e.page >= 0, e.width > 0 else { continue }
                var inst = SpriteInstance()
                inst.worldX = m.x; inst.worldY = m.y; inst.worldOrigin = m.origin
                inst.dstRect = SIMD4(Float((g.x + Double(e.left)).rounded()), Float((g.y - Double(e.top)).rounded()), Float(e.width), Float(e.height))
                let page = atlas.pages[e.page]
                let pw = Float(page.width), ph = Float(page.height)
                inst.srcRect = SIMD4(Float(e.x) / pw, Float(e.y) / ph, Float(e.width) / pw, Float(e.height) / ph)
                inst.modulation = e.isColor ? SIMD4(t.color.w, t.color.w, t.color.w, t.color.w) : t.color
                batch.append((inst, e.page, e.isColor))
            }
        }
        // sobe as páginas alteradas antes de desenhar
        for i in atlas.pages.indices where atlas.pages[i].dirty {
            _ = texture(forPage: i, sprites: sprites)
            let p = atlas.pages[i]
            p.pixels.withUnsafeBytes {
                pageBase[i]!.replace(region: MTLRegionMake2D(0, 0, p.width, p.height), mipmapLevel: 0, withBytes: $0.baseAddress!,
                                     bytesPerRow: p.width * p.bytesPerPixel)
            }
            atlas.markClean(i)
        }
        for (inst, page, color) in batch {
            emit(inst, SpriteState(texture: pageID[page]!, blend: color ? .premultiplied : .mix, filter: .nearest))
        }
    }
}
