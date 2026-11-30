// Copyright © 2026 Luan Aiezza.

/// Port of Godot's `ShelfPackTexture::pack_rect`: fixed-height shelves,
/// the first with matching height wins; otherwise the one with least waste; otherwise opens a new shelf.
public struct ShelfPacker {
    private struct Shelf { var x = 0, y = 0, w = 0, h = 0 }

    public let width: Int
    public let height: Int
    private var shelves: [Shelf] = []

    public init(width: Int, height: Int) { self.width = width; self.height = height }

    public var usedArea: Int { shelves.reduce(0) { $0 + $1.x * $1.h } }
    public var shelfCount: Int { shelves.count }

    /// Returns the origin of the `w × h` rectangle, or `nil` if it does not fit.
    public mutating func pack(width w: Int, height h: Int) -> (x: Int, y: Int)? {
        var y = 0
        var bestIndex: Int?
        var bestWaste = Int.max
        for i in shelves.indices {
            let shelf = shelves[i]
            y += shelf.h
            if w > shelf.w { continue }
            if h == shelf.h { return alloc(i, w) }
            if h > shelf.h { continue }
            let waste = (shelf.h - h) * w
            if waste < bestWaste { bestWaste = waste; bestIndex = i }
        }
        if let bestIndex { return alloc(bestIndex, w) }
        if h <= height - y, w <= width {
            shelves.append(Shelf(x: 0, y: y, w: width, h: h))
            return alloc(shelves.count - 1, w)
        }
        return nil
    }

    private mutating func alloc(_ index: Int, _ w: Int) -> (x: Int, y: Int)? {
        guard w <= shelves[index].w else { return nil }
        let origin = (x: shelves[index].x, y: shelves[index].y)
        shelves[index].x += w
        shelves[index].w -= w
        return origin
    }
}
