// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import ForgeRenderSpike
import ForgeTesting

// SpriteSpike — S1: sprites com textura, atlas, ordenação (camada, z, ordem) por counting sort,
// alpha reto × pré-multiplicado, filtro nearest × linear, instância de 128 bytes sem vertex buffer.
// Uso: swift run -c release SpriteSpike

let width = 1920, height = 1080

func ms(_ value: Double) -> String { String(format: "%8.3f ms", value) }

func scene(count: Int, textures: Int = 1, zRange: Int = 5, layers: Int = 1, rotated: Bool = false)
    -> (instances: [SpriteInstance], states: [SpriteState], layers: [Int32], z: [Int16]) {
    var state: UInt64 = 0xC0FFEE
    func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state >> 33
    }
    func unit() -> Float { Float(next() % 100_000) / 100_000 }
    var instances: [SpriteInstance] = [], states: [SpriteState] = []
    var layerValues: [Int32] = [], zValues: [Int16] = []
    // Atlas 512×512 com 8×8 tiles de 64 (só para os UVs; o conteúdo vem do spike).
    for _ in 0..<count {
        let tile = Int(next() % 64)
        let src = SIMD4<Float>(Float(tile % 8) / 8, Float(tile / 8) / 8, 1.0 / 8, 1.0 / 8)
        var s = SpriteInstance(
            position: SIMD2(unit() * Float(width - 16), unit() * Float(height - 16)), size: SIMD2(16, 16),
            src: src, modulation: SIMD4(unit(), unit(), unit(), 0.8))
        if rotated { s.dstRect = SIMD4(-8, -8, 16, 16); s.setTransform(position: SIMD2(unit() * 1900 + 8, unit() * 1060 + 8), rotation: unit() * 6.28) }
        instances.append(s)
        states.append(SpriteState(texture: Int(next() % UInt64(textures))))
        layerValues.append(Int32(next() % UInt64(layers)))
        zValues.append(Int16(Int(next() % UInt64(zRange)) - zRange / 2))
    }
    return (instances, states, layerValues, zValues)
}

func atlasImage() -> RGBAImage {
    var tiles: [RGBAImage] = []
    for i in 0..<64 {
        let a = RGBAImage.Pixel(r: UInt8(i * 4), g: UInt8(255 - i * 4), b: 128)
        let b = RGBAImage.Pixel(r: 20, g: 20, b: UInt8(i * 4))
        tiles.append(TestAtlas.checker(64, cell: 8, a, b))
    }
    return TestAtlas(tiles: tiles, tileSize: 64, columns: 8, padding: 0).image
}

// MARK: - CPU

print("== CPU: ordenar, preencher instâncias, agrupar em batches (mediana de 20 quadros) ==")
for count in [10_000, 100_000, 1_000_000] {
    for layers in [1, 4] {
        let data = scene(count: count, layers: layers)
        var sorter = SpriteSorter()
        var order: [Int32] = []
        let counting = Benchmark.measure("c", warmup: 2, iterations: 12) {
            order = sorter.sortedOrder(layers: data.layers, z: data.z)
        }
        let comparison = Benchmark.measure("s", warmup: 1, iterations: 5) {
            order = SpriteSorter.comparisonOrder(layers: data.layers, z: data.z)
        }
        let batches = Benchmark.measure("b", warmup: 2, iterations: 12) {
            _ = SpriteBatcher.batches(order: order, states: data.states)
        }
        print(String(format: "%9d sprites, %d camada(s): counting %@  comparação %@  (%.1f×)  batching %@",
                     count, layers, ms(counting.stats.median), ms(comparison.stats.median),
                     comparison.stats.median / counting.stats.median, ms(batches.stats.median)))
    }
}

// MARK: - GPU

guard let context = OffscreenContext() else {
    print("\nsem GPU Metal: parando.")
    exit(0)
}
print("\n== GPU \(context.device.name), \(width)×\(height) ==")

func measure(
    _ label: String, count: Int, textures: Int = 1, blend: SpriteBlend = .mix, filter: SpriteFilter = .nearest,
    topology: QuadTopology = .indexed, rotated: Bool = false, zRange: Int = 5, sortedByTexture: Bool = false,
    solid: Bool = false, textureTable: Bool = false
) {
    let options = SpriteRendererOptions(topology: topology, solidFragment: solid, textureTable: textureTable)
    guard let renderer = try? SpriteRenderer(context: context, options: options) else { return }
    let atlas = atlasImage()
    for _ in 0..<textures { _ = renderer.makeTexture(atlas) }
    let data = scene(count: count, textures: textures, zRange: zRange, rotated: rotated)
    var sorter = SpriteSorter()
    var order = sorter.sortedOrder(layers: data.layers, z: data.z)
    if sortedByTexture { order.sort { data.states[Int($0)].texture < data.states[Int($1)].texture } }   // PROIBIDO no Forge: só para medir
    let states = data.states.map { SpriteState(texture: $0.texture, blend: blend, filter: filter) }
    var drawCalls = 0
    var cpuSamples: [Double] = []
    let gpu = Benchmark.measureReported(label, warmup: 3, iterations: 25) {
        let start = DispatchTime.now().uptimeNanoseconds
        var gpuMs = 0.0
        if let frame = try? context.render(width: width, height: height, readback: false, encode: { encoder in
            drawCalls = renderer.encode(
                instances: data.instances, states: states, order: order, viewport: (width, height), into: encoder).drawCalls
        }) { gpuMs = frame.gpuMilliseconds }
        cpuSamples.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
        return gpuMs
    }
    let cpu = BenchmarkStats(samples: Array(cpuSamples.dropFirst(3)))
    print(String(format: "%-46@ GPU %@   quadro CPU+GPU %@   %d draw call(s)", label as NSString,
                 ms(gpu.stats.median), ms(cpu.median), drawCalls))
}

print("-- referência: o MetalSpike (cor sólida, sem textura) media 0,35 ms (10k) e 1,9 ms (100k) no M4 --")
for count in [10_000, 100_000] {
    measure("\(count / 1000)k nearest, mix, indexado", count: count)
    measure("\(count / 1000)k nearest, mix, 6 vértices", count: count, topology: .sixVertices)
    measure("\(count / 1000)k linear, mix", count: count, filter: .linear)
    measure("\(count / 1000)k nearest, premultiplicado", count: count, blend: .premultiplied)
    measure("\(count / 1000)k nearest, rotacionados", count: count, rotated: true)
}

print("\n-- isolando a causa da diferença para o MetalSpike (100k) --")
let atlas = atlasImage()
measure("100k instância 128B, fragment SÓLIDO (sem textura)", count: 100_000, solid: true)
measure("100k instância 128B, textura nearest", count: 100_000)
if let compact = CompactExperiment.gpuMilliseconds(context: context, count: 100_000, atlas: atlas, width: width, height: height) {
    print(String(format: "%-46@ GPU %@   (instância 48B, sem matriz, textura nearest)", "100k instância COMPACTA" as NSString, ms(compact)))
}
measure("10k instância 128B, fragment sólido", count: 10_000, solid: true)

print("\n-- tabela de texturas (a textura sai da chave do batch; índice na instância) --")
measure("10k, 4 texturas, por estado (quebra batch)", count: 10_000, textures: 4)
measure("10k, 4 texturas, TABELA de texturas", count: 10_000, textures: 4, textureTable: true)
measure("100k, 4 texturas, por estado (quebra batch)", count: 100_000, textures: 4)
measure("100k, 4 texturas, TABELA de texturas", count: 100_000, textures: 4, textureTable: true)

print("\n-- custo de quebrar batches: 10k sprites, 1 atlas × 4 texturas intercaladas por z (não pode reordenar) --")
measure("10k, 1 textura (1 batch)", count: 10_000, textures: 1)
measure("10k, 4 texturas, ordem de desenho real", count: 10_000, textures: 4)
measure("10k, 4 texturas, ordenado por textura (PROIBIDO)", count: 10_000, textures: 4, sortedByTexture: true)

// MARK: - Decisões de formato (ADR 0013)

print("\n== Borda de alfa: disco vermelho sobre transparente com RGB preto, 3,7× linear, fundo branco ==")
func minRed(_ texture: RGBAImage, blend: SpriteBlend) -> Int {
    guard let renderer = try? SpriteRenderer(context: context) else { return -1 }
    _ = renderer.makeTexture(texture)
    let s = [SpriteInstance(position: SIMD2(2, 2), size: SIMD2(59.2, 59.2))]
    let states = [SpriteState(texture: 0, blend: blend, filter: .linear)]
    guard let image = try? context.render(width: 64, height: 64, clear: MTLClearColor(red: 1, green: 1, blue: 1, alpha: 1), encode: { e in
        renderer.encode(instances: s, states: states, order: [0], viewport: (64, 64), into: e)
    }).image else { return -1 }
    var minimum = 255
    for y in 0..<64 { for x in 0..<64 { minimum = min(minimum, Int(image[x, y].r)) } }
    return minimum
}
let disk = TestAtlas.disk(16, radius: 6, .init(r: 255, g: 0, b: 0))
print("R mínimo (255 = sem contorno escuro)")
print("  alfa reto, sem correção          : \(minRed(disk, blend: .mix))")
print("  alfa reto + fix_alpha_border     : \(minRed(AlphaBorder.fixed(disk), blend: .mix))")
print("  pré-multiplicado                 : \(minRed(AlphaBorder.premultiplied(disk), blend: .premultiplied))")

print("\n== Vazamento entre tiles do atlas: tile vermelho 8×8 ao lado de um azul, ampliado 3× com filtro linear ==")
for padding in [0, 1] {
    let atlas = TestAtlas(tiles: [TestAtlas.solid(8, .init(r: 255, g: 0, b: 0)), TestAtlas.solid(8, .init(r: 0, g: 0, b: 255))],
                          tileSize: 8, columns: 2, padding: padding)
    guard let renderer = try? SpriteRenderer(context: context) else { continue }
    _ = renderer.makeTexture(atlas.image)
    let s = [SpriteInstance(position: SIMD2(2, 2), size: SIMD2(24, 24), src: atlas.srcRect(0))]
    let states = [SpriteState(texture: 0, filter: .linear)]
    if let image = try? context.render(width: 32, height: 32, encode: { e in
        renderer.encode(instances: s, states: states, order: [0], viewport: (32, 32), into: e)
    }).image {
        print("  gutter de \(padding) px: azul na última coluna do sprite vermelho = \(image[2 + 23, 14].b) (de 255)")
    }
}
