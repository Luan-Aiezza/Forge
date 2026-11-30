// Copyright © 2026 Luan Aiezza.

import Foundation

/// Ordenação de desenho: **(camada, z, ordem de inserção)**, sem ordenar por textura.
///
/// No Godot o canvas coloca cada item numa de **8193 listas por z** (`z_list[z - Z_MIN]`) e depois
/// as concatena em ordem de z: é um counting sort estável, O(N + 8193), sem comparações
/// (`servers/rendering/renderer_canvas_cull.cpp`, `z_range` em `renderer_canvas_cull.h:216`). O
/// desempate pela ordem de inserção (a ordem DFS da árvore) vem de graça pela estabilidade.
/// Cada `CanvasLayer` é um canvas separado: o Z **não cruza camadas**.
///
/// Aqui são duas passadas estáveis (LSD radix): por z e depois por camada. Nunca por textura:
/// reordenar por textura mudaria o resultado da mistura entre sprites que se sobrepõem.
public struct SpriteSorter {
    public static let zMin = -4096
    public static let zMax = 4096
    public static let zBuckets = zMax - zMin + 1   // 8193

    private var counts = [Int32](repeating: 0, count: SpriteSorter.zBuckets + 1)
    private var scratch: [Int32] = []

    public init() {}

    /// Devolve a permutação (índices dos itens na ordem de desenho). `z` fora de `-4096...4096` é
    /// limitado, como o Godot valida o intervalo.
    public mutating func sortedOrder(layers: [Int32], z: [Int16]) -> [Int32] {
        precondition(layers.count == z.count, "layers e z devem ter o mesmo tamanho")
        let n = z.count
        var order = [Int32](repeating: 0, count: n)
        scratch.removeAll(keepingCapacity: true)
        scratch.append(contentsOf: repeatElement(0, count: n))

        // Passada 1: por z.
        for i in counts.indices { counts[i] = 0 }
        z.withUnsafeBufferPointer { zs in
            for i in 0..<n { counts[Self.bucket(zs[i]) + 1] += 1 }
        }
        for b in 1..<counts.count { counts[b] += counts[b - 1] }
        z.withUnsafeBufferPointer { zs in
            for i in 0..<n {
                let b = Self.bucket(zs[i])
                order[Int(counts[b])] = Int32(i)
                counts[b] += 1
            }
        }

        // Passada 2: por camada (pula quando só há uma, o caso comum).
        guard let first = layers.first, layers.contains(where: { $0 != first }) else { return order }
        let ranks = Self.layerRanks(layers)
        let rankCount = Int(ranks.max() ?? 0) + 1

        var layerCounts = [Int32](repeating: 0, count: rankCount + 1)
        for r in ranks { layerCounts[Int(r) + 1] += 1 }
        for r in 1..<layerCounts.count { layerCounts[r] += layerCounts[r - 1] }
        for idx in order {
            let r = Int(ranks[Int(idx)])
            scratch[Int(layerCounts[r])] = idx
            layerCounts[r] += 1
        }
        return scratch
    }

    /// Posto (0, 1, 2…) de cada camada na ordem crescente. Sem dicionário por item: com camadas
    /// próximas usa uma tabela direta, o caso normal (poucas camadas, com valores pequenos).
    private static func layerRanks(_ layers: [Int32]) -> [Int32] {
        let lo = layers.min()!, hi = layers.max()!
        let span = Int(hi) - Int(lo)
        if span < 1 << 16 {
            var present = [Bool](repeating: false, count: span + 1)
            for l in layers { present[Int(l) - Int(lo)] = true }
            var table = [Int32](repeating: 0, count: span + 1)
            var next: Int32 = 0
            for i in 0...span where present[i] {
                table[i] = next
                next += 1
            }
            return layers.map { table[Int($0) - Int(lo)] }
        }
        let distinct = Array(Set(layers)).sorted()
        var rank: [Int32: Int32] = [:]
        for (r, layer) in distinct.enumerated() { rank[layer] = Int32(r) }
        return layers.map { rank[$0]! }
    }

    /// Referência por comparação, só para validar e medir o custo do counting sort.
    public static func comparisonOrder(layers: [Int32], z: [Int16]) -> [Int32] {
        var order = (0..<z.count).map(Int32.init)
        order.sort { a, b in
            let (la, lb) = (layers[Int(a)], layers[Int(b)])
            if la != lb { return la < lb }
            let (za, zb) = (clamp(z[Int(a)]), clamp(z[Int(b)]))
            if za != zb { return za < zb }
            return a < b
        }
        return order
    }

    @inline(__always)
    private static func bucket(_ z: Int16) -> Int { clamp(z) - zMin }

    @inline(__always)
    private static func clamp(_ z: Int16) -> Int { min(max(Int(z), zMin), zMax) }
}
