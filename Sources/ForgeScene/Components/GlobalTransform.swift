// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// World-space transform, derived from `Transform` + hierarchy.
public struct GlobalTransform: Component, Equatable {
    public var matrix: Transform2D
    public init(_ m: Transform2D = .identity) { matrix = m }
}

extension Transform {
    /// Local matrix: `T(position) · R(rotation) · S(scale)`, like Godot's `Transform2D(rot, scale, skew, pos)`.
    public var matrix: Transform2D { Transform2D(rotation: rotation, scale: scale, skew: 0, position: position) }
}

public enum TransformSystem {
    /// Recomputes `GlobalTransform` for every entity with a `Transform`, parents before children (pre-order).
    /// An entity **without** `Transform` between two that have one is transparent: the child inherits from the
    /// nearest ancestor that has a `Transform`. Returns how many entities were updated.
    @discardableResult
    public static func propagate(_ world: inout World) -> Int {
        var order = world.treeOrder()
        // `treeOrder` only lists entities in the hierarchy: loose entities go last (global = local)
        let listed = Set(order)
        world.forEachEntity { if !listed.contains($0) { order.append($0) } }
        var updated = 0
        var cache: [Entity: Transform2D] = [:]
        func nearestGlobal(of e: Entity, in w: World) -> Transform2D {
            var cur = w.parent(of: e)
            while let p = cur {
                if let g = cache[p] { return g }
                cur = w.parent(of: p)   // no Transform: transparent
            }
            return .identity
        }
        for e in order {
            guard let t = world.get(Transform.self, for: e) else { continue }
            let global = nearestGlobal(of: e, in: world) * t.matrix
            cache[e] = global
            if world.get(GlobalTransform.self, for: e)?.matrix != global {
                world.insert(GlobalTransform(global), to: e)
                updated += 1
            }
        }
        return updated
    }
}
