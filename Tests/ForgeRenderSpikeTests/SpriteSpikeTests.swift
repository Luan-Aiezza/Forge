// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import Testing
import ForgeTesting
@testable import ForgeRenderSpike

@Suite struct SpriteInstanceLayout {
    @Test func isExactly128BytesWithTheGodotFieldOffsets() {
        // Mesmo layout do InstanceData do Godot (renderer_canvas_render_rd.h:359), com static_assert == 128.
        #expect(MemoryLayout<SpriteInstance>.size == 128)
        #expect(MemoryLayout<SpriteInstance>.stride == 128)
        #expect(MemoryLayout<SpriteInstance>.alignment == 16)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.worldX) == 0)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.worldY) == 8)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.worldOrigin) == 16)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.ninepatchPixelSize) == 24)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.modulation) == 32)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.ninepatchMargins) == 48)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.dstRect) == 64)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.srcRect) == 80)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.padding) == 96)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.flags) == 104)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.instanceUniformsOffset) == 108)
        #expect(MemoryLayout<SpriteInstance>.offset(of: \.lights) == 112)
    }

    @Test func rotationIsPositiveFromXToYAndClockwiseOnScreen() {
        // ADR 0014: +90° leva +X para +Y (Y para baixo = sentido horário na tela).
        var s = SpriteInstance()
        s.setTransform(position: .zero, rotation: .pi / 2)
        let rotatedX = s.worldX
        #expect(abs(rotatedX.x) < 1e-6 && abs(rotatedX.y - 1) < 1e-6)
    }
}

@Suite struct SpriteSortingTests {
    private func randomCase(_ seed: UInt64, count: Int) -> (layers: [Int32], z: [Int16]) {
        var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
        func next(_ n: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(n))
        }
        let layerChoices: [Int32] = [-5, 0, 0, 0, 1, 1024]
        let zChoices: [Int16] = [-4096, -1, 0, 0, 3, 4096]
        let layers = (0..<count).map { _ in layerChoices[next(layerChoices.count)] }
        let z = (0..<count).map { _ in next(3) == 0 ? zChoices[next(zChoices.count)] : Int16(next(9) - 4) }
        return (layers, z)
    }

    @Test(arguments: Array(1...60))
    func countingSortEqualsTheStableComparisonSort(seed: Int) {
        var sorter = SpriteSorter()
        let (layers, z) = randomCase(UInt64(seed), count: 1 + seed * 13)
        #expect(sorter.sortedOrder(layers: layers, z: z) == SpriteSorter.comparisonOrder(layers: layers, z: z))
    }

    @Test func equalKeysKeepInsertionOrder() {
        var sorter = SpriteSorter()
        let order = sorter.sortedOrder(layers: [0, 0, 0, 0], z: [5, 5, 5, 5])
        #expect(order == [0, 1, 2, 3])
    }

    @Test func zOrdersWithinALayerAndLayersDoNotMix() {
        var sorter = SpriteSorter()
        // z maior fica por cima; camada maior fica por cima de qualquer z da camada menor.
        let order = sorter.sortedOrder(layers: [1, 0, 1, 0], z: [-4000, 4000, 7, -1])
        #expect(order == [3, 1, 0, 2])
    }

    @Test func outOfRangeZIsClampedAndEmptyInputWorks() {
        var sorter = SpriteSorter()
        #expect(sorter.sortedOrder(layers: [], z: []).isEmpty)
        #expect(sorter.sortedOrder(layers: [0, 0], z: [Int16.max, Int16.min]) == [1, 0])
        #expect(sorter.sortedOrder(layers: [0, 0, 0], z: [Int16.max, 4096, 4095]) == [2, 0, 1])   // 4096 e o limitado empatam
    }

    @Test func farApartLayersUseTheSparsePathAndStillSortCorrectly() {
        var sorter = SpriteSorter()
        let layers: [Int32] = [Int32.max, Int32.min, 0, Int32.max, 7, Int32.min]
        let z: [Int16] = [0, 0, 5, -3, 1, 2]
        #expect(sorter.sortedOrder(layers: layers, z: z) == SpriteSorter.comparisonOrder(layers: layers, z: z))
    }

    @Test func sorterIsReusableAcrossFramesWithDifferentSizes() {
        var sorter = SpriteSorter()
        for count in [1000, 10, 5000, 0, 300] {
            let (layers, z) = randomCase(UInt64(count), count: count)
            #expect(sorter.sortedOrder(layers: layers, z: z) == SpriteSorter.comparisonOrder(layers: layers, z: z))
        }
    }
}

@Suite struct SpriteBatchingTests {
    private func state(_ t: Int, _ b: SpriteBlend = .mix) -> SpriteState { SpriteState(texture: t, blend: b) }

    @Test func consecutiveItemsWithTheSameStateShareABatch() {
        let states = [state(0), state(0), state(1), state(0), state(0)]
        let batches = SpriteBatcher.batches(order: [0, 1, 2, 3, 4], states: states)
        #expect(batches.map(\.range) == [0..<2, 2..<3, 3..<5])
    }

    @Test func batchingNeverReordersSoAnInterleavedTextureBreaksTheBatch() {
        let states = [state(0), state(1), state(0), state(1)]
        #expect(SpriteBatcher.batches(order: [0, 1, 2, 3], states: states).count == 4)
        // Se a ordem de desenho agrupasse por textura, seriam 2: mas isso mudaria a mistura entre sobrepostos.
        #expect(SpriteBatcher.batches(order: [0, 2, 1, 3], states: states).count == 2)
    }

    @Test func blendModeBreaksABatchAndEmptyInputHasNoBatches() {
        let states = [state(0), state(0, .premultiplied)]
        #expect(SpriteBatcher.batches(order: [0, 1], states: states).count == 2)
        #expect(SpriteBatcher.batches(order: [], states: []).isEmpty)
    }
}

@Suite struct AlphaBorderTests {
    private func image(_ pixels: [(Int, Int, RGBAImage.Pixel)], width: Int = 12, height: Int = 12) -> RGBAImage {
        var img = RGBAImage(width: width, height: height, fill: .init(r: 0, g: 0, b: 0, a: 0))
        for (x, y, p) in pixels { img[x, y] = p }
        return img
    }

    @Test func transparentPixelsNextToOpaqueOnesTakeTheirRGBAndKeepTheirAlpha() {
        let fixed = AlphaBorder.fixed(image([(5, 5, .init(r: 200, g: 100, b: 50, a: 255))]))
        #expect(fixed[6, 5] == .init(r: 200, g: 100, b: 50, a: 0))
        #expect(fixed[5, 4] == .init(r: 200, g: 100, b: 50, a: 0))
        #expect(fixed[5, 5] == .init(r: 200, g: 100, b: 50, a: 255))   // opaco não muda
    }

    @Test func radiusIsFour() {
        let fixed = AlphaBorder.fixed(image([(1, 1, .init(r: 9, g: 9, b: 9, a: 255))], width: 16, height: 16))
        #expect(fixed[5, 1].r == 9)    // distância 4: alcança
        #expect(fixed[6, 1].r == 0)    // distância 5: não alcança
        #expect(fixed[4, 4].r == 9)    // (3,3): dist² = 18 > 16, mas dentro do quadrado: por dist² real
    }

    @Test func thresholdIsTwenty() {
        let weak = image([(5, 5, .init(r: 9, g: 9, b: 9, a: 19))])
        #expect(AlphaBorder.fixed(weak)[6, 5].r == 0)             // alfa 19 não conta como opaco
        let strong = image([(5, 5, .init(r: 9, g: 9, b: 9, a: 20))])
        #expect(AlphaBorder.fixed(strong)[6, 5].r == 9)           // alfa 20 conta
        #expect(AlphaBorder.fixed(weak)[5, 5].a == 19)            // e o próprio pixel fraco (alfa < 20) é tratado como transparente
    }

    @Test func nearestOpaquePixelWins() {
        let img = image([(3, 5, .init(r: 255, g: 0, b: 0, a: 255)), (8, 5, .init(r: 0, g: 0, b: 255, a: 255))])
        let fixed = AlphaBorder.fixed(img)
        #expect(fixed[4, 5].r == 255 && fixed[4, 5].b == 0)   // mais perto do vermelho
        #expect(fixed[7, 5].b == 255 && fixed[7, 5].r == 0)   // mais perto do azul
    }

    @Test func premultiplyScalesRGBByAlpha() {
        let img = image([(0, 0, .init(r: 200, g: 100, b: 50, a: 128))], width: 2, height: 1)
        #expect(AlphaBorder.premultiplied(img)[0, 0] == .init(r: 100, g: 50, b: 25, a: 128))
    }
}
