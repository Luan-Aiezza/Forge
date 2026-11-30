// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeJSON
@testable import ForgeScene

private let slimeText = """
{"kind":"scene","version":1,"name":"Slime","entities":[
  {"id":"root","name":"Slime","components":{"transform":{"position":[0,0]},"collider":{"radius":8}}},
  {"id":"body","name":"Body","parent":"root","components":{"sprite":{"tint":[1,1,1,1],"z":1}}},
  {"id":"weapon","name":"Weapon","parent":"root","components":{"sprite":{"z":2},"follow":{"target":"body"}}},
  {"id":"shield","parent":"root"}
]}
"""

private func ref(_ p: String) -> JSONValue { AssetRef(uid: nil, path: p).json }

private func resolver(_ files: [String: String], strict: Bool = false) throws -> PrefabResolver {
    var r = ComponentRegistry.standard()
    try r.register(Follow.self)
    let parsed = try files.mapValues { try SceneFile.read(Array($0.utf8)) }
    return PrefabResolver(registry: r, strict: strict) { a in
        guard let s = parsed[a.path] else { throw SceneError(path: a.path, message: "does not exist") }
        return s
    }
}

private func scene(_ text: String) throws -> SceneFile { try SceneFile.read(Array(text.utf8)) }

@Suite struct PrefabTests {
    @Test func instanceTakesRootIDChildrenGetInstanceSlashLocalAndOverridesApply() throws {
        let r = try resolver(["slime.forge.json": slimeText])
        let s = try scene("""
        {"kind":"scene","version":1,"entities":[
          {"id":"level"},
          {"id":"enemy1","parent":"level","prefab":{"path":"slime.forge.json"},"components":{"transform":{"position":[50,60]}},
           "overrides":[
             {"op":"set","target":{"entity":"body"},"path":"sprite.tint","value":[1,0.4,0.4,1]},
             {"op":"set","target":{"entity":"body"},"path":"sprite.tint.a","value":0.5},
             {"op":"addComponent","target":{"entity":"body"},"component":"camera","value":{"zoom":2}},
             {"op":"removeComponent","target":{"entity":"weapon"},"component":"follow"},
             {"op":"addEntity","parent":{"entity":"body"},"entity":{"id":"hat","components":{"sprite":{"z":9}}}},
             {"op":"removeEntity","target":{"entity":"shield"}},
             {"op":"reorder","target":{"entity":"weapon"},"index":0},
             {"op":"setTags","target":{"entity":"body"},"tags":["enemy"]}
           ]},
          {"id":"enemy2","parent":"level","prefab":{"path":"slime.forge.json"}}
        ]}
        """)
        let res = r.flatten(s)
        #expect(res.diagnostics.isEmpty, "\(res.diagnostics)")
        let f = res.scene
        #expect(f.entities.map(\.id) == ["level", "enemy1", "enemy1/weapon", "enemy1/body", "enemy1/hat", "enemy2", "enemy2/body", "enemy2/weapon", "enemy2/shield"])
        #expect(f.entity("enemy1")?.parent == "level" && f.entity("enemy1/body")?.parent == "enemy1" && f.entity("enemy1/hat")?.parent == "enemy1/body")
        #expect(f.entity("enemy1")?.name == "Slime")
        // The root merges: instance position, prefab radius
        #expect(f.entity("enemy1")?.components["transform"] == .object(JSONObject([("position", .array([.int(50), .int(60)]))])))
        #expect(f.entity("enemy1")?.components["collider"] != nil)
        #expect(f.entity("enemy1/body")?.components["sprite"] == .object(JSONObject([("tint", .array([.int(1), .float(0.4), .float(0.4), .float(0.5)])), ("z", .int(1))])))
        #expect(f.entity("enemy1/body")?.components["camera"] != nil && f.entity("enemy1/weapon")?.components["follow"] == nil)
        #expect(f.entity("enemy1/body")?.extra["tags"] == .array([.string("enemy")]))
        // The second instance gets nothing from the first; the internal reference follows the instance
        #expect(f.entity("enemy2/body")?.components["camera"] == nil)
        #expect(f.entity("enemy2/weapon")?.components["follow"] == .object(JSONObject([("target", .string("enemy2/body"))])))
        #expect(f.entity("enemy1/shield") == nil)
        // The output is a valid document
        #expect(SceneValidator(registry: r.registry).validate(f).filter { $0.severity == .error }.isEmpty)
    }

    @Test func renamingABaseEntityKeepsOverrides() throws {
        let renamed = slimeText.replacingOccurrences(of: "\"name\":\"Body\"", with: "\"name\":\"New Body\"")
        let inst = #"{"kind":"scene","version":1,"entities":[{"id":"e","prefab":{"path":"p"},"overrides":[{"op":"set","target":{"entity":"body"},"path":"sprite.z","value":7}]}]}"#
        for text in [slimeText, renamed] {
            let f = try resolver(["p": text]).flatten(try scene(inst)).scene
            #expect(f.entity("e/body")?.components["sprite"] == .object(JSONObject([("tint", .array([.int(1), .int(1), .int(1), .int(1)])), ("z", .int(7))])))
        }
    }

    @Test func nestedPrefabsAndAddressingInnerChildren() throws {
        let weaponText = #"{"kind":"scene","version":1,"entities":[{"id":"w","components":{"sprite":{"z":1}}},{"id":"blade","parent":"w","components":{"sprite":{"z":2}}}]}"#
        let knight = #"{"kind":"scene","version":1,"entities":[{"id":"k"},{"id":"hand","parent":"k","prefab":{"path":"weapon"}}]}"#
        let override = #"{"op":"set","target":{"instance":"hand","entity":"blade"},"path":"sprite.z","value":99}"#
        let level = #"{"kind":"scene","version":1,"entities":[{"id":"hero","prefab":{"path":"knight"},"overrides":["# + override + "]}]}"
        let f = try resolver(["weapon": weaponText, "knight": knight]).flatten(try scene(level))
        #expect(f.diagnostics.isEmpty, "\(f.diagnostics)")
        #expect(f.scene.entities.map(\.id) == ["hero", "hero/hand", "hero/hand/blade"])
        #expect(f.scene.entity("hero/hand/blade")?.components["sprite"] == .object(JSONObject([("z", .int(99))])))
        #expect(f.scene.entity("hero/hand")?.parent == "hero")
    }

    @Test func cyclesDepthMissingPrefabAndMissingTargetsAreErrorsWithPathsAndPreserveData() throws {
        // Cycle A -> B -> A
        let a = #"{"kind":"scene","version":1,"entities":[{"id":"x","prefab":{"path":"b"}}]}"#
        let b = #"{"kind":"scene","version":1,"entities":[{"id":"y","prefab":{"path":"a"}}]}"#
        let cyc = try resolver(["a": a, "b": b]).flatten(try scene(#"{"kind":"scene","version":1,"entities":[{"id":"r","prefab":{"path":"a"}}]}"#))
        #expect(cyc.diagnostics.contains { $0.severity == .error && $0.message.contains("prefab cycle: a → b → a") })
        // Depth
        var files: [String: String] = [:]
        for i in 0..<12 { files["p\(i)"] = #"{"kind":"scene","version":1,"entities":[{"id":"n","prefab":{"path":"p\#(i + 1)"}}]}"# }
        files["p12"] = #"{"kind":"scene","version":1,"entities":[{"id":"leaf"}]}"#
        let deep = try resolver(files).flatten(try scene(#"{"kind":"scene","version":1,"entities":[{"id":"r","prefab":{"path":"p0"}}]}"#))
        #expect(deep.diagnostics.contains { $0.message.contains("limit") })
        // Missing prefab: tolerant mode keeps `prefab` and `overrides`; strict mode reports an error
        let missing = #"{"kind":"scene","version":1,"entities":[{"id":"m","prefab":{"path":"nope"},"overrides":[{"op":"removeEntity","target":{"entity":"q"}}]}]}"#
        let tol = try resolver([:]).flatten(try scene(missing))
        #expect(tol.diagnostics.first?.severity == .warning && tol.diagnostics.first?.message.contains("MissingPrefab") == true)
        #expect(tol.scene.entity("m")?.extra["prefab"] != nil && tol.scene.entity("m")?.extra["overrides"] != nil)
        #expect(try resolver([:], strict: true).flatten(try scene(missing)).diagnostics.first?.severity == .error)
        // Missing target
        let overrides = [
            #"{"op":"set","target":{"entity":"ghost"},"path":"sprite.z","value":1}"#,
            #"{"op":"set","target":{"entity":"body"},"path":"sprite.z","value":5}"#,
            #"{"op":"bogus"}"#,
        ].joined(separator: ",")
        let missText = #"{"kind":"scene","version":1,"entities":[{"id":"e","prefab":{"path":"p"},"overrides":["# + overrides + "]}]}"
        let miss = try resolver(["p": slimeText]).flatten(try scene(missText))
        #expect(miss.diagnostics.count == 2 && miss.diagnostics[0].path == "e/ghost" && miss.diagnostics[0].severity == .warning)
        #expect(miss.scene.entity("e/body")?.components["sprite"] != nil, "a bad override does not block the following ones")
    }

    @Test func sceneInheritanceUsesTheSameMachinery() throws {
        let base = #"{"kind":"scene","version":1,"entities":[{"id":"ground","components":{"sprite":{"z":1}}},{"id":"tree","parent":"ground","components":{"sprite":{"z":2}}}]}"#
        let setTree = #"{"op":"set","target":{"entity":"tree"},"path":"sprite.z","value":8}"#
        let child = #"{"kind":"scene","version":1,"base":{"path":"base"},"overrides":["# + setTree
            + #",{"op":"removeEntity","target":{"entity":"ground"}}],"entities":[{"id":"extra"}]}"#
        let f = try resolver(["base": base]).flatten(try scene(child))
        #expect(f.diagnostics.isEmpty, "\(f.diagnostics)")
        #expect(f.scene.entities.map(\.id) == ["extra"] && f.scene.extra["base"] == nil)
        let keep = #"{"kind":"scene","version":1,"base":{"path":"base"},"overrides":["# + setTree
            + #"],"entities":[{"id":"extra","parent":"ground"}]}"#
        let g = try resolver(["base": base]).flatten(try scene(keep))
        #expect(g.scene.entities.map(\.id) == ["ground", "tree", "extra"])
        #expect(g.scene.entity("tree")?.components["sprite"] == .object(JSONObject([("z", .int(8))])))
    }

    /// On save the editor writes only the delta; reapplying the delta to the base reproduces the edit.
    @Test func makeOverridesThenApplyReproducesTheEditedPrefab() throws {
        let res = try resolver(["p": slimeText])
        let base = try scene(slimeText)
        func norm(_ s: SceneFile) -> [String] {
            s.entities.map { e in
                let comps = e.components.members.sorted { $0.key < $1.key }.map { c -> String in
                    guard case .object(let o) = c.value else { return c.key }
                    return c.key + ":" + o.members.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)".replacingOccurrences(of: "\"i/", with: "\"") }.joined(separator: ",")
                }
                return "\(e.id)|\(e.parent ?? "-")|\(e.name ?? "-")|\(comps.joined(separator: ";"))"
            }
        }
        var checked = 0
        for seed in 1...120 {
            var rng = DiffFuzzTests.RNG(s: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1)
            var edited = base
            var counter = 0
            for _ in 0..<(1 + rng.next(8)) {
                guard let c = DiffFuzzTests.randomEdit(edited, &rng, counter: &counter) else { continue }
                // The prefab root cannot be removed or reparented; renaming would change its identity
                switch c {
                case .destroy(let e) where e == "root": continue
                case .reparent(let e, _, _) where e == "root": continue
                case .rename: continue
                case .setMeta: continue   // the root name belongs to the instance; there is no name override
                case .spawn(let r, _) where r.parent == nil: continue   // other prefab roots become children of the instance
                case .reparent(_, nil, _): continue
                default: break
                }
                if (try? c.apply(to: &edited)) != nil { checked += 1 }
            }
            let ops = res.makeOverrides(from: base, to: edited)
            let opsText = String(decoding: JSONWriter.write(.array(ops), policy: .never), as: UTF8.self)
            let inst = try scene(#"{"kind":"scene","version":1,"entities":[{"id":"i","prefab":{"path":"p"},"overrides":"# + opsText + "}]}")
            let flat = res.flatten(inst)
            #expect(flat.diagnostics.filter { $0.severity >= .error }.isEmpty, "seed \(seed): \(flat.diagnostics)")
            // Map back to local ids to compare with `edited`
            func local(_ id: String) -> String { id == "i" ? "root" : String(id.dropFirst(2)) }
            let back = flat.scene.entities.map { e -> EntityRecord in var n = e; n.id = local(e.id); n.parent = e.parent.map(local); return n }
            #expect(norm(SceneFile(entities: back)) == norm(edited), "seed \(seed)")
        }
        #expect(checked > 200)
    }
}
