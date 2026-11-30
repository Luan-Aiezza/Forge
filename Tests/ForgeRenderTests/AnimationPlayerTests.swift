// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeJSON
import ForgeMath
import ForgeScene
@testable import ForgeRender

private let libText = """
{"kind":"resource","version":1,"type":"animationLibrary","data":{"animations":{
  "pulse":{"length":1,"loop":true,"tracks":[
    {"path":"transform.scale","keys":[{"t":0,"value":[1,1]},{"t":0.5,"value":[2,2]},{"t":1,"value":[1,1]}]},
    {"target":"Glow","path":"sprite.tint.a","keys":[{"t":0,"value":0},{"t":1,"value":1}]},
    {"target":"@target","path":"sprite.z","keys":[{"t":0,"value":1},{"t":0.5,"value":5}]},
    {"path":"sprite.flipX","keys":[{"t":0,"value":false},{"t":0.25,"value":true}]}]},
  "once":{"length":0.5,"loop":false,"tracks":[{"path":"transform.position","interpolation":"nearest","keys":[{"t":0.25,"value":[10,0]},{"t":0,"value":[0,0]}]}]}}}}
"""

@Suite struct AnimationLibraryTests {
    @Test func parsesSortsKeysAndRoundTrips() throws {
        let lib = try AnimationLibrary.read(Array(libText.utf8))
        #expect(lib.animations.map(\.name) == ["pulse", "once"] && lib.animation(named: "pulse")?.tracks.count == 4)
        #expect(lib.animation(named: "once")?.tracks[0].keys.map(\.time) == [0, 0.25], "out-of-order keys are sorted")
        #expect(lib.animation(named: "once")?.tracks[0].interpolation == .nearest && lib.animation(named: "pulse")?.loop == true)
        #expect(try AnimationLibrary.read(lib.write()) == lib)
    }

    @Test func rejectsInvalidFilesWithPaths() {
        func fail(_ anims: String, _ path: String) {
            let json = #"{"kind":"resource","version":1,"type":"animationLibrary","data":{"animations":\#(anims)}}"#
            do {
                _ = try AnimationLibrary.read(Array(json.utf8))
                Issue.record("accepted \(anims)")
            } catch let e as SceneError { #expect(e.path.contains(path), "\(anims) -> \(e.path)") } catch { Issue.record("\(error)") }
        }
        fail(#"{"a":{"length":0,"tracks":[]}}"#, "length")
        fail(#"{"a":{"length":99999,"tracks":[]}}"#, "length")
        fail(#"{"a":{"length":1,"tracks":[{"path":"nodot","keys":[{"t":0,"value":1}]}]}}"#, "path")
        fail(#"{"a":{"length":1,"tracks":[{"path":"x.y","interpolation":"cubic","keys":[{"t":0,"value":1}]}]}}"#, "interpolation")
        fail(#"{"a":{"length":1,"tracks":[{"path":"x.y","keys":[]}]}}"#, "keys")
        fail(#"{"a":{"length":1,"tracks":[{"path":"x.y","keys":[{"t":2,"value":1}]}]}}"#, "keys[0]")
        #expect(throws: SceneError.self) { try AnimationLibrary.read(Array(#"{"kind":"scene","version":1}"#.utf8)) }
    }
}

@Suite struct AnimationPlayerSystemTests {
    private func setup() throws -> (World, Entity, Entity, Entity, AnimationPlayerSystem, ComponentRegistry, [String: Entity]) {
        let registry = ComponentRegistry.standard()
        let scene = try SceneFile.read(Array("""
        {"kind":"scene","version":1,"entities":[
          {"id":"hero","name":"Hero","components":{"transform":{},"sprite":{"z":0}}},
          {"id":"b","name":"Glow","parent":"hero","components":{"sprite":{}}},
          {"id":"target","name":"Target","components":{"sprite":{}}}]}
        """.utf8))
        var w = World()
        let loaded = SceneInstantiator.instantiate(scene, registry: registry, into: &w)
        let hero = loaded.entityByID["hero"]!
        var p = AnimationPlayer(); p.library = AssetRef(path: "anims.forge.json"); p.animation = "pulse"
        w.insert(p, to: hero)
        let sys = AnimationPlayerSystem()
        sys.register("anims.forge.json", try AnimationLibrary.read(Array(libText.utf8)))
        return (w, hero, loaded.entityByID["b"]!, loaded.entityByID["target"]!, sys, registry, loaded.entityByID)
    }

    @Test func interpolatesFloatVec2AndStepsTheRest() throws {
        var (w, hero, glow, target, sys, reg, ids) = try setup()
        sys.update(&w, dt: 0.25, registry: reg, entityByID: ids)                 // t = 0.25
        #expect(w.get(Transform.self, for: hero)!.scale == SIMD2(1.5, 1.5), "vec2 linear")
        #expect(abs(w.get(Sprite.self, for: glow)!.tint.w - 0.25) < 1e-6, "sub-field `tint.a` of the child `Glow`")
        #expect(w.get(Sprite.self, for: target)!.z == 1 && w.get(Sprite.self, for: hero)!.flipX, "int and bool change at the keyframe (target by @id)")
        sys.update(&w, dt: 0.25, registry: reg, entityByID: ids)                 // t = 0.5
        #expect(w.get(Transform.self, for: hero)!.scale == SIMD2(2, 2) && w.get(Sprite.self, for: target)!.z == 5)
        sys.update(&w, dt: 0.6, registry: reg, entityByID: ids)                  // t = 1.1 -> loop at 0.1
        #expect(abs(w.get(AnimationPlayer.self, for: hero)!.time - 0.1) < 1e-5 && abs(w.get(Transform.self, for: hero)!.scale.x - 1.2) < 1e-4)
        #expect(sys.errors.isEmpty, "\(sys.errors)")
    }

    @Test func nonLoopingFinishesAppliesTheLastKeyAndNearestSteps() throws {
        var (w, hero, _, _, sys, reg, ids) = try setup()
        var p = w.get(AnimationPlayer.self, for: hero)!; p.animation = "once"; w.insert(p, to: hero)
        sys.update(&w, dt: 0.2, registry: reg, entityByID: ids)
        #expect(w.get(Transform.self, for: hero)!.position == SIMD2(0, 0), "nearest: stays on the previous key until the next one")
        sys.update(&w, dt: 0.1, registry: reg, entityByID: ids)
        #expect(w.get(Transform.self, for: hero)!.position == SIMD2(10, 0))
        sys.update(&w, dt: 5, registry: reg, entityByID: ids)
        let after = w.get(AnimationPlayer.self, for: hero)!
        #expect(after.finished && !after.playing && after.time == 0.5)
        sys.update(&w, dt: 5, registry: reg, entityByID: ids)
        #expect(w.get(AnimationPlayer.self, for: hero)!.time == 0.5, "a finished animation does not advance")
    }

    @Test func speedPausedAndBrokenTracksAreHandled() throws {
        var (w, hero, _, _, sys, reg, ids) = try setup()
        var p = w.get(AnimationPlayer.self, for: hero)!; p.speed = 2; w.insert(p, to: hero)
        sys.update(&w, dt: 0.125, registry: reg, entityByID: ids)
        #expect(w.get(Transform.self, for: hero)!.scale == SIMD2(1.5, 1.5), "double speed")
        p = w.get(AnimationPlayer.self, for: hero)!; p.playing = false; w.insert(p, to: hero)
        let t = p.time
        sys.update(&w, dt: 9, registry: reg, entityByID: ids)
        #expect(w.get(AnimationPlayer.self, for: hero)!.time == t)
        // missing target and a nonexistent path: errors are recorded once, the rest continues
        var (w2, hero2, _, _, sys2, reg2, _) = try setup()
        sys2.update(&w2, dt: 0.25, registry: reg2, entityByID: [:])            // without the id map: `@target` does not exist
        #expect(sys2.errors.count == 1 && sys2.errors.values.first?.contains("target") == true && w2.get(Transform.self, for: hero2)!.scale == SIMD2(1.5, 1.5))
        let bad = #"""
        {"kind":"resource","version":1,"type":"animationLibrary",
        "data":{"animations":{"a":{"length":1,"tracks":[{"path":"none.field","keys":[{"t":0,"value":1}]},{"path":"transform.position","keys":[{"t":0,"value":"text"}]}]}}}}
        """#
        sys2.register("bad.forge.json", try AnimationLibrary.read(Array(bad.utf8)))
        var q = AnimationPlayer(); q.library = AssetRef(path: "bad.forge.json"); w2.insert(q, to: hero2)
        sys2.update(&w2, dt: 0.1, registry: reg2, entityByID: [:])
        #expect(sys2.errors.count == 3 && w2.get(Transform.self, for: hero2)!.position == .zero)
        var absent = AnimationPlayer(); absent.library = AssetRef(path: "absent.forge.json")
        let x = w2.spawn(absent)
        sys2.update(&w2, dt: 0.1, registry: reg2, entityByID: [:])
        #expect(sys2.missing == ["absent.forge.json"] && w2.isAlive(x))
    }
}
