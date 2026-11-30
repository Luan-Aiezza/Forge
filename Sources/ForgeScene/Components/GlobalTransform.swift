// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// Transformação no espaço do mundo, derivada de `Transform` + hierarquia (3.1).
public struct GlobalTransform: Component, Equatable {
    public var matrix: Transform2D
    public init(_ m: Transform2D = .identity) { matrix = m }
}

extension Transform {
    /// Matriz local: `T(posição) · R(rotação) · S(escala)`, como o `Transform2D(rot, scale, skew, pos)` do Godot.
    public var matrix: Transform2D { Transform2D(rotation: rotation, scale: scale, skew: 0, position: position) }
}

public enum TransformSystem {
    /// Recalcula `GlobalTransform` de toda entidade com `Transform`, pais antes dos filhos (pré-ordem).
    /// Uma entidade **sem** `Transform` entre duas que têm é transparente: o filho herda do ancestral mais
    /// próximo que tem `Transform`. Devolve quantas entidades foram atualizadas.
    @discardableResult
    public static func propagate(_ world: inout World) -> Int {
        var order = world.treeOrder()
        // `treeOrder` só lista quem participa da hierarquia: entidades soltas entram no fim (global = local)
        let listed = Set(order)
        world.forEachEntity { if !listed.contains($0) { order.append($0) } }
        var updated = 0
        var cache: [Entity: Transform2D] = [:]
        func nearestGlobal(of e: Entity, in w: World) -> Transform2D {
            var cur = w.parent(of: e)
            while let p = cur {
                if let g = cache[p] { return g }
                cur = w.parent(of: p)   // sem Transform: transparente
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
