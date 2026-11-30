// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath
import ForgeScene
import Metal

/// Offscreen rendering for `subViewport` and `canvasGroup`: each group's descendants are drawn into their own texture by a nested
/// `encode`, and the group entity is then drawn as a textured quad in its parent pass.
extension SceneRenderer {
    private struct GroupInfo {
        var size: SIMD2<Float>
        var clear: SIMD4<Float>
        var opacity: Float
        var layer: Int
        var z: Int
    }

    private func groupInfo(_ e: Entity, _ world: World) -> GroupInfo? {
        if let s = world.get(SubViewport.self, for: e) { return GroupInfo(size: s.size, clear: s.clearColor, opacity: 1, layer: s.layer, z: s.z) }
        if let c = world.get(CanvasGroup.self, for: e) { return GroupInfo(size: c.size, clear: .zero, opacity: c.opacity, layer: c.layer, z: c.z) }
        return nil
    }

    /// The nearest group strictly above `e` and below `scopeRoot`; `nil` if `e` belongs directly to the current pass.
    private func groupOwner(of e: Entity, world: World, scopeRoot: Entity?) -> Entity? {
        var cur = world.parent(of: e), n = 0
        while let p = cur, n < 256 {
            if p == scopeRoot { return nil }
            if groupInfo(p, world) != nil { return p }
            cur = world.parent(of: p); n += 1
        }
        return nil
    }

    /// Renders the groups that belong to this pass and removes the entities they own from `entities`.
    func prepareGroups(_ world: inout World, entities: inout [Entity], scopeRoot: Entity?, stats: inout Stats) {
        var groups: [Entity] = []
        var owned: [Entity: Set<Entity>] = [:]
        var direct: [Entity] = []
        for e in entities {
            if let owner = groupOwner(of: e, world: world, scopeRoot: scopeRoot) { owned[owner, default: []].insert(e) } else { direct.append(e) }
            if groupInfo(e, world) != nil, groupOwner(of: e, world: world, scopeRoot: scopeRoot) == nil { groups.append(e) }
        }
        guard !groups.isEmpty else { return }
        entities = direct
        for g in groups {
            guard let info = groupInfo(g, world), !UISystem.isHidden(g, world) else { continue }
            let w = min(max(Int(info.size.x.rounded()), 1), 4096), h = min(max(Int(info.size.y.rounded()), 1), 4096)
            // descendants with transforms relative to the group (its center is the texture center)
            var sub = world
            let inverse = (world.get(GlobalTransform.self, for: g)?.matrix ?? .identity).affineInverse
            let toTexture = Transform2D().translated(SIMD2(Float(w), Float(h)) / 2) * inverse
            var scope = Set<Entity>()
            var stack = world.children(of: g)
            while let d = stack.popLast() {
                scope.insert(d)
                stack.append(contentsOf: world.children(of: d))
                if let gt = world.get(GlobalTransform.self, for: d) { sub.insert(GlobalTransform(toTexture * gt.matrix), to: d) }
            }
            let texture = groupTexture(for: g, width: w, height: h)
            let queue = groupQueue()
            guard let cb = queue.makeCommandBuffer() else { continue }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            // clear color as premultiplied alpha, like the blend used to composite the result
            pass.colorAttachments[0].clearColor = MTLClearColor(red: Double(info.clear.x * info.clear.w), green: Double(info.clear.y * info.clear.w),
                                                               blue: Double(info.clear.z * info.clear.w), alpha: Double(info.clear.w))
            guard let enc = cb.makeRenderCommandEncoder(descriptor: pass) else { continue }
            let inner = encode(world: &sub, viewport: (w, h), stretch: nil, into: enc, scope: scope, scopeRoot: g)
            enc.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
            stats.sprites += inner.sprites; stats.drawCalls += inner.drawCalls; stats.missingTextures += inner.missingTextures
        }
    }

    /// The group as a quad (premultiplied alpha, since the texture holds premultiplied colors); `nil` if `e` is not a group.
    func emitGroup(_ world: World, _ e: Entity, _ m: Transform2D) -> [(SpriteInstance, SpriteState, Int32, Int16)]? {
        guard let info = groupInfo(e, world), let id = groupTextureIDs[e] else { return nil }
        var inst = SpriteInstance()
        inst.worldX = m.x; inst.worldY = m.y; inst.worldOrigin = m.origin
        inst.dstRect = SIMD4(-info.size.x / 2, -info.size.y / 2, info.size.x, info.size.y)
        inst.srcRect = SIMD4(0, 0, 1, 1)
        inst.modulation = SIMD4(info.opacity, info.opacity, info.opacity, info.opacity)
        return [(inst, SpriteState(texture: id, blend: .premultiplied, filter: .linear), Int32(clamping: info.layer), Int16(clamping: info.z))]
    }

    private func groupQueue() -> MTLCommandQueue {
        if let q = groupCommandQueue { return q }
        let q = sprites.device.makeCommandQueue()!
        groupCommandQueue = q
        return q
    }

    private func groupTexture(for e: Entity, width: Int, height: Int) -> MTLTexture {
        if let t = groupTextures[e], t.width == width, t.height == height { return t }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        let t = sprites.device.makeTexture(descriptor: d)!
        groupTextures[e] = t
        if let id = groupTextureIDs[e] { sprites.replaceTexture(id, with: t) } else { groupTextureIDs[e] = sprites.addTexture(t) }
        return t
    }
}
