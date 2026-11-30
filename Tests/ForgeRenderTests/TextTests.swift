// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite struct TextLayoutTests {
    @Test func measuresBreaksAndAligns() throws {
        let one = TextLayout.make(text: "Hello world", fontName: "Helvetica", size: 20, maxWidth: 0, align: .left)
        #expect(one.lines.count == 1 && one.width > 80 && one.height >= 20 && one.lines[0].glyphs.count == 11)
        let wrapped = TextLayout.make(text: "Hello world again and again", fontName: "Helvetica", size: 20, maxWidth: 110, align: .left)
        #expect(wrapped.lines.count >= 3 && wrapped.lines.allSatisfy { $0.width <= 110.5 }, "nenhuma linha passa da largura")
        #expect(wrapped.height > one.height * 2.5)
        let hard = TextLayout.make(text: "a\n\nb", fontName: "Helvetica", size: 20, maxWidth: 0, align: .left)
        #expect(hard.lines.count == 3 && hard.lines[1].glyphs.isEmpty, "linha em branco existe")
        let centered = TextLayout.make(text: "ab", fontName: "Helvetica", size: 20, maxWidth: 200, align: .center)
        let right = TextLayout.make(text: "ab", fontName: "Helvetica", size: 20, maxWidth: 200, align: .right)
        let left = TextLayout.make(text: "ab", fontName: "Helvetica", size: 20, maxWidth: 200, align: .left)
        let w = left.lines[0].width
        #expect(abs(centered.lines[0].glyphs[0].x - (200 - w) / 2) < 1e-6 && abs(right.lines[0].glyphs[0].x - (200 - w)) < 1e-6 && left.lines[0].glyphs[0].x == 0)
        #expect(TextLayout.make(text: "", fontName: "", size: 16, maxWidth: 0, align: .left).lines.count == 1, "texto vazio = uma linha vazia")
        // tamanhos absurdos e fonte inexistente não quebram
        _ = TextLayout.make(text: "x", fontName: "FonteQueNaoExiste", size: 1e9, maxWidth: 0, align: .left)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct TextRenderTests {
    private func render(_ world: inout World, width: Int = 96, height: Int = 48) throws -> RGBAImage {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var w = world
        return try ctx.render(width: width, height: height) { _ = r.encode(world: &w, viewport: (width, height), into: $0) }.image!
    }

    private func bounds(_ img: RGBAImage) -> (minX: Int, maxX: Int, lit: Int)? {
        var minX = Int.max, maxX = -1, lit = 0
        for y in 0..<img.height { for x in 0..<img.width where img[x, y].r > 40 || img[x, y].g > 40 || img[x, y].b > 40 { minX = min(minX, x); maxX = max(maxX, x); lit += 1 } }
        return lit == 0 ? nil : (minX, maxX, lit)
    }

    private func text(_ s: String, size: Float = 24, color: SIMD4<Float> = .one, align: TextAlign = .left, maxWidth: Float = 0) -> Text {
        var t = Text(); t.text = s; t.size = size; t.color = color; t.align = align; t.maxWidth = maxWidth
        return t
    }

    @Test func drawsGlyphCoverageInTheTextColorOnly() throws {
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(4, 4)), text("HI", color: SIMD4(1, 0, 0, 1)))
        let img = try render(&w)
        let b = try #require(bounds(img))
        #expect(b.minX >= 4 && b.maxX < 40 && b.lit > 30, "texto perto da origem, com cobertura real")
        for y in 0..<img.height { for x in 0..<img.width { #expect(img[x, y].g == 0 && img[x, y].b == 0, "só vermelho") } }
        var empty = World()
        _ = empty.spawn(Transform(), text(""))
        #expect(bounds(try render(&empty)) == nil)
    }

    @Test func alignmentAndPositionMoveTheInk() throws {
        func inkLeft(_ t: Text, at x: Float) throws -> Int {
            var w = World(); _ = w.spawn(Transform(position: SIMD2(x, 4)), t)
            return try #require(bounds(try render(&w))).minX
        }
        let left = try inkLeft(text("HI", align: .left, maxWidth: 90), at: 2)
        let center = try inkLeft(text("HI", align: .center, maxWidth: 90), at: 2)
        let right = try inkLeft(text("HI", align: .right, maxWidth: 90), at: 2)
        #expect(left < center && center < right && right > 60, "esquerda < centro < direita (\(left), \(center), \(right))")
        #expect(try inkLeft(text("HI"), at: 20) - (try inkLeft(text("HI"), at: 2)) == 18, "mover a entidade move o texto, pixel a pixel")
    }

    @Test func glyphAtlasIsReusedAcrossFrames() throws {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var w = World()
        _ = w.spawn(Transform(position: SIMD2(2, 2)), text("Hello Hello"))
        var first = RGBAImage(width: 1, height: 1), second = RGBAImage(width: 1, height: 1)
        first = try ctx.render(width: 96, height: 48) { _ = r.encode(world: &w, viewport: (96, 48), into: $0) }.image!
        second = try ctx.render(width: 96, height: 48) { _ = r.encode(world: &w, viewport: (96, 48), into: $0) }.image!
        #expect(first == second, "segundo quadro idêntico: as páginas não foram corrompidas na reutilização")
    }
}
