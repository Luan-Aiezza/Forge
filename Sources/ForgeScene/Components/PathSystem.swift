// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

public enum PathSystem {
    /// Move cada `pathFollow`: avança `progress` por `speed × dt`, amostra o `path` apontado (no espaço de mundo do caminho) e
    /// posiciona a entidade; com `rotates`, gira para a direção do caminho. Chamar a cada passo fixo, depois de `TransformSystem.propagate`.
    public static func update(_ world: inout World, dt: Double) {
        var work: [(Entity, PathFollower)] = []
        world.forEach(PathFollower.self) { e, f in work.append((e, f)) }
        for (e, var f) in work {
            guard let pe = f.path, world.isAlive(pe), let path = world.get(GamePath.self, for: pe), let raw = PointList(text: path.points), raw.count >= 1,
                  var t = world.get(Transform.self, for: e) else { continue }
            let list = path.smooth ? raw.smoothed(closed: path.closed) : raw
            f.progress += f.speed * Float(dt)
            let total = list.length(closed: path.closed)
            if f.loop || path.closed {
                if total > 0 {
                    f.progress = f.progress.truncatingRemainder(dividingBy: total)
                    if f.progress < 0 { f.progress += total }
                }
            } else {
                f.progress = min(max(f.progress, 0), total)
            }
            guard let s = list.sample(at: f.progress, closed: path.closed, loop: f.loop) else { continue }
            let pathMatrix = world.get(GlobalTransform.self, for: pe)?.matrix ?? .identity
            let worldPos = pathMatrix.xform(s.point)
            let parent = world.parent(of: e).flatMap { world.get(GlobalTransform.self, for: $0)?.matrix } ?? .identity
            t.position = parent.affineInverse.xform(worldPos)
            if f.rotates { t.rotation = pathMatrix.basisXform(s.tangent).angle - parent.rotation }
            world.insert(t, to: e)
            world.insert(f, to: e)
        }
    }
}
