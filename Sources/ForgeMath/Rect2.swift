// Copyright © 2026 Luan Aiezza.

/// Axis-aligned rectangle (port of `Rect2`). A negative size is "flipped": use `absolute`.
public struct Rect2: Equatable, Sendable {
    public var position: Vector2
    public var size: Vector2
    public init(position: Vector2 = .zero, size: Vector2 = .zero) { self.position = position; self.size = size }
    public init(x: Float, y: Float, width: Float, height: Float) { self.init(position: Vector2(x, y), size: Vector2(width, height)) }

    public var end: Vector2 { position + size }
    public var center: Vector2 { position + size * 0.5 }
    public var area: Float { size.x * size.y }
    public var hasArea: Bool { size.x > 0 && size.y > 0 }

    public func contains(_ p: Vector2) -> Bool {
        p.x >= position.x && p.y >= position.y && p.x < position.x + size.x && p.y < position.y + size.y   // end is exclusive, like Godot
    }
    public func intersects(_ r: Rect2, includeBorders: Bool = false) -> Bool {
        if includeBorders {
            if position.x > r.position.x + r.size.x || position.x + size.x < r.position.x { return false }
            if position.y > r.position.y + r.size.y || position.y + size.y < r.position.y { return false }
        } else {
            if position.x >= r.position.x + r.size.x || position.x + size.x <= r.position.x { return false }
            if position.y >= r.position.y + r.size.y || position.y + size.y <= r.position.y { return false }
        }
        return true
    }
    public func encloses(_ r: Rect2) -> Bool {
        r.position.x >= position.x && r.position.y >= position.y && r.position.x + r.size.x <= position.x + size.x && r.position.y + r.size.y <= position.y + size.y
    }
    /// Intersection; empty (zero size) if the rectangles do not touch.
    public func intersection(_ r: Rect2) -> Rect2 {
        guard intersects(r) else { return Rect2() }
        let p = Vector2(max(position.x, r.position.x), max(position.y, r.position.y))
        let e = Vector2(min(end.x, r.end.x), min(end.y, r.end.y))
        return Rect2(position: p, size: e - p)
    }
    public func merged(_ r: Rect2) -> Rect2 {
        let p = Vector2(min(position.x, r.position.x), min(position.y, r.position.y))
        let e = Vector2(max(end.x, r.end.x), max(end.y, r.end.y))
        return Rect2(position: p, size: e - p)
    }
    public func expanded(by m: Float) -> Rect2 { Rect2(position: position - Vector2(m, m), size: size + Vector2(m, m) * 2) }
    public func expanded(toInclude v: Vector2) -> Rect2 {
        let b = Vector2(min(position.x, v.x), min(position.y, v.y))
        let e = Vector2(max(end.x, v.x), max(end.y, v.y))
        return Rect2(position: b, size: e - b)
    }
    public var absolute: Rect2 {
        Rect2(position: Vector2(min(position.x, end.x), min(position.y, end.y)), size: Vector2(abs(size.x), abs(size.y)))
    }
}
