// Copyright © 2026 Luan Aiezza.

import Foundation

/// Draw order: (layer, z, insertion order), never sorted by texture.
///
/// In Godot the canvas puts each item into one of 8193 per-z lists (`z_list[z - Z_MIN]`) and then
/// concatenates them in z order: a stable counting sort, O(N + 8193), no comparisons
/// (`servers/rendering/renderer_canvas_cull.cpp`, `z_range` in `renderer_canvas_cull.h`). Ties
/// by insertion order (the tree's DFS order) come for free from stability.
/// Each `CanvasLayer` is a separate canvas: z does not cross layers.
///
/// Here it is two stable passes (LSD radix): by z, then by layer. Never by texture:
/// reordering by texture would change the blend result between overlapping sprites.
public struct SpriteSorter {
    public static let zMin = -4096
    public static let zMax = 4096
    public static let zBuckets = zMax - zMin + 1   // 8193

    private var counts = [Int32](repeating: 0, count: SpriteSorter.zBuckets + 1)
    private var scratch: [Int32] = []

    public init() {}

    /// Returns the permutation (item indices in draw order). `z` outside `-4096...4096` is
    /// clamped, as Godot validates the range.
    public mutating func sortedOrder(layers: [Int32], z: [Int16]) -> [Int32] {
        precondition(layers.count == z.count, "layers and z must have the same size")
        let n = z.count
        var order = [Int32](repeating: 0, count: n)
        scratch.removeAll(keepingCapacity: true)
        scratch.append(contentsOf: repeatElement(0, count: n))

        // Pass 1: by z.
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

        // Pass 2: by layer (skipped when there is only one, the common case).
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

    /// Rank (0, 1, 2...) of each layer in ascending order. No per-item dictionary: with nearby
    /// layers it uses a direct table, the normal case (few layers with small values).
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

    /// Brute-force reference, only to validate and measure the cost of the counting sort.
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
