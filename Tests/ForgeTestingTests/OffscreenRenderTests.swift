// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import Testing
@testable import ForgeTesting

/// Testes de render offscreen. Sem GPU Metal (por exemplo, runner de CI virtualizado) são ignorados.
@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct OffscreenRenderTests {
    private let white = SIMD4<Float>(1, 1, 1, 1)

    private func renderer() throws -> QuadRenderer {
        try QuadRenderer(context: try #require(OffscreenContext()))
    }

    private func isWhite(_ p: RGBAImage.Pixel) -> Bool { p == .init(r: 255, g: 255, b: 255, a: 255) }
    private func isBlack(_ p: RGBAImage.Pixel) -> Bool { p == .init(r: 0, g: 0, b: 0, a: 255) }

    @Test func originIsTheTopLeftCornerAndYGrowsDownward() throws {
        // ADR 0014: Y para baixo, origem no canto superior esquerdo.
        let image = try renderer().render([Quad(x: 0, y: 0, width: 8, height: 8, color: white)], width: 32, height: 32)
        #expect(isWhite(image[0, 0]) && isWhite(image[7, 7]))
        #expect(isBlack(image[8, 8]) && isBlack(image[31, 31]))
        #expect(isBlack(image[31, 0]) && isBlack(image[0, 31]))
    }

    @Test func nonSquareViewportKeepsAxesApart() throws {
        let image = try renderer().render([Quad(x: 40, y: 24, width: 8, height: 8, color: white)], width: 48, height: 32)
        #expect(isWhite(image[47, 31]) && isWhite(image[40, 24]))
        #expect(isBlack(image[39, 24]) && isBlack(image[40, 23]) && isBlack(image[0, 0]))
    }

    @Test func quadCoversExactlyTheIntegerPixelRectangle() throws {
        let image = try renderer().render([Quad(x: 10, y: 5, width: 4, height: 3, color: white)], width: 32, height: 16)
        var covered = 0
        for y in 0..<16 {
            for x in 0..<32 where isWhite(image[x, y]) {
                covered += 1
                #expect((10..<14).contains(x) && (5..<8).contains(y), "pixel branco fora do retângulo: \(x), \(y)")
            }
        }
        #expect(covered == 12)
    }

    @Test func alphaBlendingIsDoneInSRGBSpaceWithSourceAlpha() throws {
        // vermelho com alfa 0,5 sobre azul opaco → (0,5; 0; 0,5), sem linearizar (ADR 0013).
        let blue = MTLClearColor(red: 0, green: 0, blue: 1, alpha: 1)
        func draw(alpha: Float) throws -> RGBAImage {
            try renderer().render(
                [Quad(x: 0, y: 0, width: 4, height: 4, color: SIMD4(1, 0, 0, alpha))], width: 8, height: 8, background: blue)
        }
        let half = try draw(alpha: 0.5)
        let p = half[1, 1]
        #expect(abs(Int(p.r) - 128) <= 1 && p.g == 0 && abs(Int(p.b) - 128) <= 1 && p.a == 255, "veio \(p)")
        let untouched = try draw(alpha: 0)
        #expect(untouched[1, 1] == .init(r: 0, g: 0, b: 255, a: 255))
        let opaque = try draw(alpha: 1)
        #expect(opaque[1, 1] == .init(r: 255, g: 0, b: 0, a: 255))
    }

    @Test func alphaChannelUsesOneAndOneMinusSourceAlpha() throws {
        // Sobre fundo transparente a mistura do Godot grava cor·alfa e alfa (não divide):
        // vermelho com alfa 0,5 → (128, 0, 0, 128).
        let clear = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        let quad = Quad(x: 0, y: 0, width: 4, height: 4, color: SIMD4(1, 0, 0, 0.5))
        let image = try renderer().render([quad], width: 8, height: 8, background: clear)
        let p = image[1, 1]
        #expect(abs(Int(p.r) - 128) <= 1 && p.g == 0 && p.b == 0 && abs(Int(p.a) - 128) <= 1, "veio \(p)")
    }

    @Test func laterQuadsDrawOnTop() throws {
        let quads = [
            Quad(x: 0, y: 0, width: 8, height: 8, color: SIMD4(1, 0, 0, 1)),
            Quad(x: 4, y: 4, width: 8, height: 8, color: SIMD4(0, 1, 0, 1)),
        ]
        let image = try renderer().render(quads, width: 16, height: 16)
        #expect(image[2, 2] == .init(r: 255, g: 0, b: 0, a: 255))
        #expect(image[6, 6] == .init(r: 0, g: 255, b: 0, a: 255))   // sobreposição: o último vence
        #expect(image[10, 10] == .init(r: 0, g: 255, b: 0, a: 255))
    }

    @Test func gpuMatchesTheCPUReferenceForTheTranslucentScene() throws {
        let quads = QuadScenes.overlappingTranslucent()
        let gpu = try renderer().render(quads, width: 128, height: 96, background: MTLClearColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        let cpu = QuadReference.render(quads, width: 128, height: 96, background: SIMD4(0.1, 0.1, 0.1, 1))
        let diff = ImageComparison.compare(gpu, cpu, tolerance: .init(maxChannelDelta: 1, maxDifferingPixelFraction: 0))
        #expect(diff.passes, "\(diff)")
    }

    @Test func gpuMatchesTheCPUReferenceForTheOpaqueGrid() throws {
        let quads = QuadScenes.opaqueGrid()
        let gpu = try renderer().render(quads, width: 64, height: 64)
        let cpu = QuadReference.render(quads, width: 64, height: 64)
        #expect(ImageComparison.compare(gpu, cpu, tolerance: .init(maxChannelDelta: 1, maxDifferingPixelFraction: 0)).passes)
    }

    @Test func renderingTheSameSceneTwiceIsBitIdentical() throws {
        let r = try renderer()
        let quads = QuadScenes.scatter(count: 500, width: 128, height: 128, size: 12)
        #expect(try r.render(quads, width: 128, height: 128) == r.render(quads, width: 128, height: 128))
    }

    @Test func readbackCanBeSkippedAndReportsGPUTime() throws {
        let context = try #require(OffscreenContext())
        let r = try QuadRenderer(context: context)
        let quads = QuadScenes.scatter(count: 2000, width: 256, height: 256)
        let frame = try context.render(width: 256, height: 256, readback: false) { r.encode(quads, viewport: (256, 256), into: $0) }
        #expect(frame.image == nil)
        #expect(frame.gpuMilliseconds > 0)
    }

    @Test func invalidSizesThrow() throws {
        let context = try #require(OffscreenContext())
        #expect(throws: OffscreenError.self) { _ = try context.render(width: 0, height: 10) { _ in } }
        #expect(throws: OffscreenError.self) { _ = try context.render(width: 20_000, height: 10) { _ in } }
    }

    // MARK: - Imagens de referência (golden)

    @Test func opaqueGridMatchesItsGolden() throws {
        let image = try renderer().render(QuadScenes.opaqueGrid(), width: 64, height: 64)
        let outcome = try GoldenStore.besideTestFile().verify(image, named: "opaque-grid")
        #expect(outcome.isSuccess, "\(outcome)")
    }

    @Test func overlappingTranslucentMatchesItsGolden() throws {
        let image = try renderer().render(
            QuadScenes.overlappingTranslucent(), width: 128, height: 96,
            background: MTLClearColor(red: 0.1, green: 0.1, blue: 0.1, alpha: 1))
        let outcome = try GoldenStore.besideTestFile().verify(image, named: "overlapping-translucent")
        #expect(outcome.isSuccess, "\(outcome)")
    }
}
