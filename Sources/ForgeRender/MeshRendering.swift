// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath
import ForgeScene

extension SceneRenderer {
    /// `mesh2d` and `multiSprite`; `nil` if `e` has neither.
    func emitMesh(_ world: World, _ e: Entity, _ m: Transform2D, stats: inout Stats) -> [(SpriteInstance, SpriteState, Int32, Int16)]? {
        var out: [(SpriteInstance, SpriteState, Int32, Int16)] = []
        if let mesh = world.get(Mesh2D.self, for: e) {
            guard mesh.tint.w >= 0.007, let tris = meshTriangles(mesh) else { return [] }
            let solid = mesh.texture.isNone
            let tex = solid ? textureID(AssetRef(path: "builtin:white"), &stats) : textureID(mesh.texture, &stats)
            for t in tris {
                var inst = SpriteInstance()
                inst.worldX = m.basisXform(t[1].position - t[0].position); inst.worldY = m.basisXform(t[2].position - t[0].position)
                inst.worldOrigin = m.xform(t[0].position)
                inst.dstRect = SIMD4(0, 0, 1, 1)
                inst.srcRect = SIMD4(t[0].uv.x, t[0].uv.y, 1, 1)
                inst.ninepatchMargins = SIMD4(t[1].uv.x - t[0].uv.x, t[1].uv.y - t[0].uv.y, 0, 0)
                inst.ninepatchPixelSize = t[2].uv - t[0].uv
                inst.modulation = mesh.tint
                inst.flags |= SpriteInstance.Flags.triangle | SpriteInstance.Flags.meshUV
                out.append((inst, SpriteState(texture: tex, blend: .mix, filter: .linear), Int32(clamping: mesh.layer), Int16(clamping: mesh.z)))
            }
            return out
        }
        if let multi = world.get(MultiSprite.self, for: e) {
            guard let copies = MeshData.copies(multi.instances) else { return [] }
            let tex = multi.texture.isNone ? textureID(AssetRef(path: "builtin:white"), &stats) : textureID(multi.texture, &stats)
            for c in copies where c.color.w >= 0.007 {
                let local = Transform2D(rotation: c.rotation, scale: c.scale, skew: 0, position: c.position)
                let gm = m * local
                var inst = SpriteInstance()
                inst.worldX = gm.x; inst.worldY = gm.y; inst.worldOrigin = gm.origin
                inst.dstRect = SIMD4(-multi.size.x / 2, -multi.size.y / 2, multi.size.x, multi.size.y)
                inst.srcRect = SIMD4(0, 0, 1, 1)
                inst.modulation = c.color
                out.append((inst, SpriteState(texture: tex, blend: .mix, filter: .nearest), Int32(clamping: multi.layer), Int16(clamping: multi.z)))
            }
            return out
        }
        return nil
    }

    private func meshTriangles(_ mesh: Mesh2D) -> [[MeshData.Vertex]]? {
        let key = mesh.vertices + "\u{1}" + mesh.indices
        if let hit = meshCache[key] { return hit }
        if meshCache.count > 64 { meshCache.removeAll() }
        let parsed = MeshData.triangles(vertices: mesh.vertices, indices: mesh.indices)
        meshCache[key] = .some(parsed)
        return parsed
    }
}
