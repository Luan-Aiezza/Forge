// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// `RemoteTransform2D`: pushes the entity's global transform to `target` (camera following the player, shadow, crosshairs).
@Component("remoteTransform")
public struct RemoteTransform: Equatable {
    /// Entity that receives the transform.
    public var target: Entity?
    public var updatePosition = true
    public var updateRotation = true
    public var updateScale = true
    public init() {}
}

public enum RemoteTransformSystem {
    /// Applies each `remoteTransform` (in the target's parent space). Call after `TransformSystem.propagate`; the target propagates next step.
    public static func update(_ world: inout World) {
        var work: [(Entity, RemoteTransform)] = []
        world.forEach(RemoteTransform.self) { e, r in work.append((e, r)) }
        for (e, r) in work {
            guard let target = r.target, target != e, world.isAlive(target), let g = world.get(GlobalTransform.self, for: e),
                  var t = world.get(Transform.self, for: target) else { continue }
            let parent = world.parent(of: target).flatMap { world.get(GlobalTransform.self, for: $0)?.matrix } ?? .identity
            let old = t
            if r.updatePosition { t.position = parent.affineInverse.xform(g.matrix.origin) }
            if r.updateRotation { t.rotation = g.matrix.rotation - parent.rotation }
            if r.updateScale {
                let ps = parent.scale
                t.scale = SIMD2(g.matrix.scale.x / (ps.x == 0 ? 1 : ps.x), g.matrix.scale.y / (ps.y == 0 ? 1 : ps.y))
            }
            if t != old { world.insert(t, to: target) }
        }
    }
}
