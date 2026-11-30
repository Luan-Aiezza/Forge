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
  "pulsar":{"length":1,"loop":true,"tracks":[
    {"path":"transform.scale","keys":[{"t":0,"value":[1,1]},{"t":0.5,"value":[2,2]},{"t":1,"value":[1,1]}]},
    {"target":"Brilho","path":"sprite.tint.a","keys":[{"t":0,"value":0},{"t":1,"value":1}]},
    {"target":"@alvo","path":"sprite.z","keys":[{"t":0,"value":1},{"t":0.5,"value":5}]},
    {"path":"sprite.flipX","keys":[{"t":0,"value":false},{"t":0.25,"value":true}]}]},
  "uma_vez":{"length":0.5,"loop":false,"tracks":[{"path":"transform.position","interpolation":"nearest","keys":[{"t":0.25,"value":[10,0]},{"t":0,"value":[0,0]}]}]}}}}
"""

@Suite struct AnimationLibraryTests {
    @Test func parsesSortsKeysAndRoundTrips() throws {
        let lib = try AnimationLibrary.read(Array(libText.utf8))
        #expect(lib.animations.map(\.name) == ["pulsar", "uma_vez"] && lib.animation(named: "pulsar")?.tracks.count == 4)
        #expect(lib.animation(named: "uma_vez")?.tracks[0].keys.map(\.time) == [0, 0.25], "chaves fora de ordem são ordenadas")
        #expect(lib.animation(named: "uma_vez")?.tracks[0].interpolation == .nearest && lib.animation(named: "pulsar")?.loop == true)
        #expect(try AnimationLibrary.read(lib.write()) == lib)
    }

    @Test func rejectsInvalidFilesWithPaths() {
        func fail(_ anims: String, _ path: String) {
            let json = #"{"kind":"resource","version":1,"type":"animationLibrary","data":{"animations":\#(anims)}}"#
            do {
                _ = try AnimationLibrary.read(Array(json.utf8))
                Issue.record("aceitou \(anims)")
            } catch let e as SceneError { #expect(e.path.contains(path), "\(anims) → \(e.path)") } catch { Issue.record("\(error)") }
        }
        fail(#"{"a":{"length":0,"tracks":[]}}"#, "length")
        fail(#"{"a":{"length":99999,"tracks":[]}}"#, "length")
        fail(#"{"a":{"length":1,"tracks":[{"path":"semponto","keys":[{"t":0,"value":1}]}]}}"#, "path")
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
          {"id":"b","name":"Brilho","parent":"hero","components":{"sprite":{}}},
          {"id":"alvo","name":"Alvo","components":{"sprite":{}}}]}
        """.utf8))
        var w = World()
        let loaded = SceneInstantiator.instantiate(scene, registry: registry, into: &w)
        let hero = loaded.entityByID["hero"]!
        var p = AnimationPlayer(); p.library = AssetRef(path: "anims.forge.json"); p.animation = "pulsar"
        w.insert(p, to: hero)
        let sys = AnimationPlayerSystem()
        sys.register("anims.forge.json", try AnimationLibrary.read(Array(libText.utf8)))
        return (w, hero, loaded.entityByID["b"]!, loaded.entityByID["alvo"]!, sys, registry, loaded.entityByID)
    }

    @Test func interpolatesFloatVec2AndStepsTheRest() throws {
        var (w, hero, brilho, alvo, sys, reg, ids) = try setup()
        sys.update(&w, dt: 0.25, registry: reg, entityByID: ids)                 // t = 0,25
        #expect(w.get(Transform.self, for: hero)!.scale == SIMD2(1.5, 1.5), "vec2 linear")
        #expect(abs(w.get(Sprite.self, for: brilho)!.tint.w - 0.25) < 1e-6, "subcampo `tint.a` do filho `Brilho`")
        #expect(w.get(Sprite.self, for: alvo)!.z == 1 && w.get(Sprite.self, for: hero)!.flipX, "int e bool mudam no quadro-chave (alvo por @id)")
        sys.update(&w, dt: 0.25, registry: reg, entityByID: ids)                 // t = 0,5
        #expect(w.get(Transform.self, for: hero)!.scale == SIMD2(2, 2) && w.get(Sprite.self, for: alvo)!.z == 5)
        sys.update(&w, dt: 0.6, registry: reg, entityByID: ids)                  // t = 1,1 → laço em 0,1
        #expect(abs(w.get(AnimationPlayer.self, for: hero)!.time - 0.1) < 1e-5 && abs(w.get(Transform.self, for: hero)!.scale.x - 1.2) < 1e-4)
        #expect(sys.errors.isEmpty, "\(sys.errors)")
    }

    @Test func nonLoopingFinishesAppliesTheLastKeyAndNearestSteps() throws {
        var (w, hero, _, _, sys, reg, ids) = try setup()
        var p = w.get(AnimationPlayer.self, for: hero)!; p.animation = "uma_vez"; w.insert(p, to: hero)
        sys.update(&w, dt: 0.2, registry: reg, entityByID: ids)
        #expect(w.get(Transform.self, for: hero)!.position == SIMD2(0, 0), "nearest: continua na chave anterior até a próxima")
        sys.update(&w, dt: 0.1, registry: reg, entityByID: ids)
        #expect(w.get(Transform.self, for: hero)!.position == SIMD2(10, 0))
        sys.update(&w, dt: 5, registry: reg, entityByID: ids)
        let after = w.get(AnimationPlayer.self, for: hero)!
        #expect(after.finished && !after.playing && after.time == 0.5)
        sys.update(&w, dt: 5, registry: reg, entityByID: ids)
        #expect(w.get(AnimationPlayer.self, for: hero)!.time == 0.5, "terminada não anda")
    }

    @Test func speedPausedAndBrokenTracksAreHandled() throws {
        var (w, hero, _, _, sys, reg, ids) = try setup()
        var p = w.get(AnimationPlayer.self, for: hero)!; p.speed = 2; w.insert(p, to: hero)
        sys.update(&w, dt: 0.125, registry: reg, entityByID: ids)
        #expect(w.get(Transform.self, for: hero)!.scale == SIMD2(1.5, 1.5), "dobro da velocidade")
        p = w.get(AnimationPlayer.self, for: hero)!; p.playing = false; w.insert(p, to: hero)
        let t = p.time
        sys.update(&w, dt: 9, registry: reg, entityByID: ids)
        #expect(w.get(AnimationPlayer.self, for: hero)!.time == t)
        // alvo ausente e caminho que não existe: erros registrados uma vez, o resto segue
        var (w2, hero2, _, _, sys2, reg2, _) = try setup()
        sys2.update(&w2, dt: 0.25, registry: reg2, entityByID: [:])            // sem o mapa de ids: `@alvo` não existe
        #expect(sys2.errors.count == 1 && sys2.errors.values.first?.contains("alvo") == true && w2.get(Transform.self, for: hero2)!.scale == SIMD2(1.5, 1.5))
        let bad = #"""
        {"kind":"resource","version":1,"type":"animationLibrary",
        "data":{"animations":{"a":{"length":1,"tracks":[{"path":"nada.campo","keys":[{"t":0,"value":1}]},{"path":"transform.position","keys":[{"t":0,"value":"texto"}]}]}}}}
        """#
        sys2.register("ruim.forge.json", try AnimationLibrary.read(Array(bad.utf8)))
        var q = AnimationPlayer(); q.library = AssetRef(path: "ruim.forge.json"); w2.insert(q, to: hero2)
        sys2.update(&w2, dt: 0.1, registry: reg2, entityByID: [:])
        #expect(sys2.errors.count == 3 && w2.get(Transform.self, for: hero2)!.position == .zero)
        var absent = AnimationPlayer(); absent.library = AssetRef(path: "ausente.forge.json")
        let x = w2.spawn(absent)
        sys2.update(&w2, dt: 0.1, registry: reg2, entityByID: [:])
        #expect(sys2.missing == ["ausente.forge.json"] && w2.isAlive(x))
    }
}
