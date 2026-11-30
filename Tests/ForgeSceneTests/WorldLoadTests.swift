// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeJSON
import ForgeMath
@testable import ForgeScene

@Component("follow")
struct Follow { var target: Entity?; var speed: Float = 1 }

private func registry() throws -> ComponentRegistry {
    var r = ComponentRegistry.standard()
    try r.register(Follow.self)
    return r
}

private let text = """
{"kind":"scene","version":1,"entities":[
  {"id":"root","components":{"transform":{"position":[100,50]}}},
  {"id":"b","name":"B","parent":"root","components":{"sprite":{"tint":[1,0,0,0.5],"blend":"add","z":3},"transform":{"rotation":1.5}}},
  {"id":"a","name":"A","parent":"root","components":{"follow":{"target":"b","speed":2.5},"mystery":{"x":1}}},
  {"id":"c","parent":"a","components":{"follow":{"target":"nobody"}}}
]}
"""

@Suite struct WorldLoadTests {
    @Test func instantiatesComponentsHierarchyAndOrder() throws {
        let r = try registry()
        let scene = try SceneFile.read(Array(text.utf8))
        var w = World()
        let loaded = SceneInstantiator.instantiate(scene, registry: r, into: &w)
        let root = try #require(loaded.entityByID["root"]), b = try #require(loaded.entityByID["b"]), a = try #require(loaded.entityByID["a"])
        #expect(w.get(Transform.self, for: root)?.position == SIMD2(100, 50))
        let sprite = try #require(w.get(Sprite.self, for: b))
        #expect(sprite.tint == SIMD4(1, 0, 0, 0.5) && sprite.blend == .add && sprite.z == 3)
        #expect(w.get(Transform.self, for: b)?.rotation == 1.5 && w.get(Transform.self, for: b)?.scale == .one)
        #expect(w.parent(of: b) == root)
        #expect(w.children(of: root) == [b, a], "sibling order from the file")
        #expect(w.get(Follow.self, for: a)?.target == b && w.get(Follow.self, for: a)?.speed == 2.5)
        #expect(w.get(SceneIdentity.self, for: a) == SceneIdentity(id: "a", name: "A"))
        #expect(loaded.idByEntity[a] == "a")
        // Diagnostics: unknown component (warning) and missing reference (warning); nothing breaks
        #expect(loaded.diagnostics.contains { $0.path == "a/mystery" && $0.severity == .warning })
        let c = try #require(loaded.entityByID["c"])
        #expect(w.get(Follow.self, for: c)?.target == nil)
        #expect(loaded.diagnostics.contains { $0.path == "c/follow/target" && $0.message.contains("MissingRef") })
    }

    @Test func invalidValuesFallBackToDefaultsWithDiagnostics() throws {
        let r = try registry()
        let s = try SceneFile.read(Array(#"{"kind":"scene","version":1,"entities":[{"id":"a","components":{"sprite":{"z":"x","bogus":1,"blend":"nope"}}},{"id":"a"}]}"#.utf8))
        var w = World()
        let l = SceneInstantiator.instantiate(s, registry: r, into: &w)
        #expect(w.get(Sprite.self, for: l.entityByID["a"]!) == Sprite())
        #expect(l.diagnostics.count == 4)   // z, bogus, blend, duplicate id
        #expect(w.entityCount == 1)
    }

    @Test func snapshotOfAGameWorldRoundTripsThroughTheFile() throws {
        let r = try registry()
        let scene = try SceneFile.read(Array(text.utf8))
        var w = World()
        _ = SceneInstantiator.instantiate(scene, registry: r, into: &w)
        let snap = SceneSnapshot.capture(w, registry: r)
        // The snapshot loses only the unknown component ("mystery") and the missing reference
        #expect(snap.entities.map(\.id) == ["root", "b", "a", "c"])
        #expect(snap.entity("a")?.components["mystery"] == nil)
        let bytes = snap.write(registry: r)
        let again = try SceneFile.read(bytes)
        var w2 = World()
        let l2 = SceneInstantiator.instantiate(again, registry: r, into: &w2)
        #expect(l2.diagnostics.isEmpty)
        #expect(SceneSnapshot.capture(w2, registry: r).write(registry: r) == bytes, "snapshot is a fixed point")
        #expect(w2.get(Follow.self, for: l2.entityByID["a"]!)?.target == l2.entityByID["b"])
    }

    @Test func snapshotOfWorldWithoutIdentitiesGeneratesStableIDs() throws {
        let r = try registry()
        var w = World()
        let p = w.spawn(Transform())
        let c = w.spawn(Transform(position: SIMD2(1, 2)))
        w.setParent(c, to: p)
        let s1 = SceneSnapshot.capture(w, registry: r), s2 = SceneSnapshot.capture(w, registry: r)
        #expect(s1.write(registry: r) == s2.write(registry: r))
        #expect(s1.entities.count == 2 && s1.entities[1].parent == s1.entities[0].id)
        #expect(Set(s1.entities.map(\.id)).count == 2)
    }
}

@Suite struct GlobalTransformTests {
    @Test func childrenInheritParentsAndTransparentGapsAreSkipped() throws {
        var w = World()
        let root = w.spawn(Transform(position: SIMD2(100, 0), rotation: .pi / 2, scale: SIMD2(2, 2)))
        let gap = w.spawn()                                  // no Transform: transparent
        let leaf = w.spawn(Transform(position: SIMD2(10, 0)))
        w.setParent(gap, to: root); w.setParent(leaf, to: gap)
        #expect(TransformSystem.propagate(&w) == 2)
        // Leaf: rotates 90° and scales 2, so (10,0) becomes (0,20), plus the parent origin (100,0)
        let g = try #require(w.get(GlobalTransform.self, for: leaf)).matrix
        #expect(g.origin.isEqualApprox(SIMD2(100, 20)), "\(g.origin)")
        #expect(w.get(GlobalTransform.self, for: gap) == nil)
        #expect(TransformSystem.propagate(&w) == 0, "nothing changed: nothing is rewritten")
        w.insert(Transform(position: SIMD2(0, 0)), to: root)   // replaces the component: rotation and scale go back to defaults
        #expect(TransformSystem.propagate(&w) == 2, "changing the parent updates both")
        #expect(try #require(w.get(GlobalTransform.self, for: leaf)).matrix.origin.isEqualApprox(SIMD2(10, 0)))
    }

    @Test func isolatedEntitiesGetTheirLocalTransformAsGlobal() throws {
        var w = World()
        let e = w.spawn(Transform(position: SIMD2(7, 8)))
        _ = w.spawn()
        TransformSystem.propagate(&w)
        #expect(w.get(GlobalTransform.self, for: e)?.matrix.origin == SIMD2(7, 8))
    }

    @Test func matchesTheLoadedSceneAndComposesOverDeepChains() throws {
        let r = ComponentRegistry.standard()
        let text = """
        {"kind":"scene","version":1,"entities":[
          {"id":"a","components":{"transform":{"position":[10,0]}}},
          {"id":"b","parent":"a","components":{"transform":{"position":[0,10]}}},
          {"id":"c","parent":"b","components":{"transform":{"position":[5,5],"scale":[2,1]}}}
        ]}
        """
        let s = try SceneFile.read(Array(text.utf8))
        var w = World()
        let l = SceneInstantiator.instantiate(s, registry: r, into: &w)
        TransformSystem.propagate(&w)
        let g = try #require(w.get(GlobalTransform.self, for: l.entityByID["c"]!)).matrix
        #expect(g.origin == SIMD2(15, 15) && g.x == SIMD2(2, 0) && g.y == SIMD2(0, 1))
        #expect(g.xform(SIMD2(1, 1)).isEqualApprox(SIMD2(17, 16)))
    }
}
