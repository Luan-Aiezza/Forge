// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

public enum SkeletonSystem {
    /// Ossos (`bone2d`) descendentes do esqueleto, em pré-ordem.
    public static func bones(of skeleton: Entity, in world: inout World) -> [Entity] {
        var out: [Entity] = []
        func walk(_ e: Entity, _ depth: Int) {
            guard depth < 256 else { return }
            for k in world.children(of: e) {
                if world.get(Bone2D.self, for: k) != nil { out.append(k) }
                walk(k, depth + 1)
            }
        }
        walk(skeleton, 0)
        return out
    }

    /// Guarda as rotações atuais dos ossos como a pose de repouso.
    public static func recordRestPose(_ world: inout World, skeleton: Entity) {
        guard var s = world.get(Skeleton2D.self, for: skeleton) else { return }
        var angles: [String] = []
        for bone in bones(of: skeleton, in: &world) {
            let t: Transform? = world.get(Transform.self, for: bone)
            angles.append(String(t?.rotation ?? 0))
        }
        s.restPose = angles.joined(separator: " ")
        world.insert(s, to: skeleton)
    }

    /// Volta os ossos à pose de repouso (ossos além da lista guardada ficam como estão).
    public static func resetPose(_ world: inout World, skeleton: Entity) {
        guard let s = world.get(Skeleton2D.self, for: skeleton) else { return }
        let angles = s.restPose.split(separator: " ").compactMap { Float($0) }
        for (bone, angle) in zip(bones(of: skeleton, in: &world), angles) {
            guard var t = world.get(Transform.self, for: bone), t.rotation != angle else { continue }
            t.rotation = angle
            world.insert(t, to: bone)
        }
    }
}
