// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
import ForgeCore
import ForgeScene
@testable import ForgeSKS

private let appleDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/sks/apple")
private let ownDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/sks/own")

@Suite struct ValueParserTests {
    @Test func parsesPointsSizesAndRects() {
        #expect(SKSValue.point("{0.5, 0.5}") == SIMD2(0.5, 0.5))
        #expect(SKSValue.point("{-39.385601598741474, 569.70022461222754}") == SIMD2(-39.385601598741474, 569.70022461222754))
        #expect(SKSValue.rect("{{0, 0}, {1024, 768}}")?.size == SIMD2(1024, 768))
        #expect(SKSValue.point("{1e3, -2E-2}") == SIMD2(1000, -0.02))
        for bad in ["", "{1}", "{1,2,3}", "{a, b}", "{1, nan}", "{1, 2}x", "{1e999, 1}"] {
            #expect(SKSValue.point(bad) == nil && SKSValue.rect(bad) == nil, "\(bad)")
        }
        #expect(SKSValue.rect("{{1,2},{3}}") == nil)
        #expect(SKSValue.float(0.1000000014901161) == 0.1)
    }
}

@Suite struct ImporterTests {
    private func appleScene(_ name: String) throws -> SKSImportResult? {
        let url = appleDir.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: url.path) else { print("no \(name) (Apple fixture); skipped"); return nil }
        return try SKSImporter.importScene(contentsOf: url)
    }

    @Test func convertsMyScene() throws {
        guard let r = try appleScene("MyScene.sks") else { return }
        let s = r.scene
        let registry = ComponentRegistry.standard()
        #expect(SceneValidator(registry: registry).validate(s).filter { $0.severity == .error }.isEmpty)
        #expect(s.entities.first?.id == "scene_camera")
        #expect(s.extra["scene"] != nil)
        // Two labels with text and Y-flipped position; label glyph sprites do not become entities.
        let labels = s.entities.filter { $0.components["text"] != nil }
        #expect(labels.count == 2)
        #expect(!s.entities.contains { $0.components["sprite"] != nil && ($0.parent.flatMap(s.entity)?.components["text"] != nil) })
        let label = try #require(labels.first)
        guard case .object(let t)? = label.components["transform"], case .array(let p)? = t["position"], case .number(let py) = p[1] else { Issue.record("transform"); return }
        #expect((py.float ?? 0) < 0, "positive SpriteKit y becomes negative")
        // Only the shape node is left out; label glyphs are deliberately discarded.
        #expect(Set(r.report.entries.filter { $0.status == .ignored && $0.isNode }.map(\.className)) == ["SKShapeNode"])
        #expect(r.report.coverage > 0.8)
        // write and read back
        let bytes = s.write(registry: registry)
        #expect(try SceneFile.read(bytes).write(registry: registry) == bytes, "the converted scene is a fixed point of the writer")
    }

    @Test func allAppleSceneFixturesImportWithoutCrashing() throws {
        let files = (try? FileManager.default.contentsOfDirectory(at: appleDir, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "sks" } ?? []
        guard !files.isEmpty else { return }
        var scenes = 0
        for f in files {
            do {
                let r = try SKSImporter.importScene(contentsOf: f)
                scenes += 1
                #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity == .error }.isEmpty, "\(f.lastPathComponent)")
                _ = r.report.text
            } catch is SKSImportError { /* actions and tile sets are not scenes */ }
        }
        #expect(scenes >= 6)
    }

    @Test func unsupportedDocumentsAreReportedNotCrashed() throws {
        let url = appleDir.appendingPathComponent("TileSet_grid.sks")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        #expect(throws: SKSImportError.self) { try SKSImporter.importScene(contentsOf: url) }
    }
}

/// Own fixtures (generated with `sks-fixture-gen`): redistributable, run on any machine.
@Suite struct OwnFixtureTests {
    private func load(_ n: String) throws -> SKSImportResult { try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent(n)) }
    private func comp(_ s: SceneFile, _ id: String, _ c: String) -> JSONObject? {
        if case .object(let o)? = s.entity(id)?.components[c] { return o }
        return nil
    }
    private func floats(_ v: JSONValue?) -> [Float]? {
        guard case .array(let a)? = v else { return nil }
        return a.compactMap { if case .number(let n) = $0 { n.float } else { nil } }
    }

    @Test func basicSceneConvertsEveryField() throws {
        let r = try load("basic.sks")
        let s = r.scene
        #expect(SceneValidator(registry: .standard()).validate(s).filter { $0.severity >= .error }.isEmpty)
        // scene
        guard case .object(let settings)? = s.extra["scene"] else { Issue.record("no `scene`"); return }
        #expect(floats(settings["size"]) == [800, 600] && settings["scaleMode"] == .string("aspectFit"))
        #expect(floats(settings["backgroundColor"]) == [0.1, 0.2, 0.3, 1])
        // The file's camera is the current one; no camera is generated.
        #expect(s.entity("scene_camera") == nil)
        #expect(comp(s, "cam", "camera")?["current"] == .bool(true) && floats(comp(s, "cam", "camera")?["zoom"] .map { .array([$0]) }) == [0.5])
        // sprite: flipped Y, flipped rotation, scale, opacity, blend, z, size, texture
        let t = try #require(comp(s, "hero", "transform"))
        #expect(floats(t["position"]) == [100, -200] && floats(t["rotation"].map { .array([$0]) }) == [-0.5] && floats(t["scale"]) == [2, 1])
        let sp = try #require(comp(s, "hero", "sprite"))
        #expect(floats(sp["size"]) == [64, 48] && floats(sp["tint"]) == [1, 1, 1, 0.75] && sp["blend"] == .string("add") && sp["z"] == .int(3))
        #expect(AssetRef(json: sp["texture"] ?? .null)?.path == "hero.png")
        // Child with anchor (0, 1) and tint: image center 16 px right and 16 down (Y down).
        let ts = try #require(comp(s, "tinted", "sprite"))
        #expect(s.entity("tinted")?.parent == "hero" && floats(ts["offset"]) == [16, 16] && floats(ts["tint"]) == [1, 0, 0, 1])
        #expect(floats(comp(s, "tinted", "transform")?["position"]) == [-50, -40])
        // label: text, size, color, left alignment, font preserved
        let tx = try #require(comp(s, "score", "text"))
        #expect(tx["text"] == .string("Score 100") && floats(tx["color"]) == [1, 1, 0, 1] && tx["align"] == .string("left"))
        #expect(s.entity("score")?.extra["sks"] == .object(JSONObject([("fontName", .string("Helvetica"))])))
        #expect(s.entity("score")?.parent == "group" && !s.entities.contains { $0.parent == "score" })
        // sibling order and unique ids for repeated names
        #expect(s.children(of: "group").count == 3 && Set(s.entities.map(\.id)).count == s.entities.count)
        #expect(s.entities.filter { $0.name == "dup" }.count == 2)
        #expect(r.report.count(.ignored) == 0 && r.report.coverage == 1)
    }

    @Test func tilemapCellsRowsAndAtlasOrderAreDecoded() throws {
        let r = try load("tilemap.sks")
        let s = r.scene
        #expect(SceneValidator(registry: .standard()).validate(s).filter { $0.severity >= .error }.isEmpty)
        let map = try #require(comp(s, "map", "tilemap"))
        // SpriteKit row 0 is the bottom: (0,0)=grass, (1,0)=water, (2,1)=grass, so top to bottom: ",,0" and "0,1,"
        #expect(map["data"] == .string(",,0\n0,1,"))
        #expect(map["columns"] == .int(2) && floats(map["tileSize"]) == [16, 16])
        #expect(s.entity("map")?.extra["sks"] == .object(JSONObject([("tiles", .array([.string("grass"), .string("water")]))])))
        // Anchor (0,0) at (100,100) with 2 rows of 16: the top-left corner is at (100, -132).
        #expect(floats(comp(s, "map", "transform")?["position"]) == [100, -132])
        #expect(r.report.entries.contains { $0.message.contains("atlas") })
        // the grid reaches the world
        var w = World()
        let loaded = SceneInstantiator.instantiate(s, registry: .standard(), into: &w)
        #expect(loaded.diagnostics.isEmpty)
        #expect(w.get(Tilemap.self, for: loaded.entityByID["map"]!)?.data == ",,0\n0,1,")
    }

    @Test func emitterParametersBecomeAParticleEmitter() throws {
        let r = try load("kitchen_sink.sks")
        let e = try #require(comp(r.scene, "sparks", "particleEmitter"))
        #expect(floats(e["birthRate"].map { .array([$0]) }) == [50] && floats(e["lifetime"].map { .array([$0]) }) == [1.5] && floats(e["speed"].map { .array([$0]) }) == [80])
        #expect(abs((floats(e["angle"].map { .array([$0]) })?.first ?? 0) + .pi / 2) < 1e-5, "emission angle with flipped Y")
        #expect(r.scene.entity("sparks")?.extra["sks"] == nil)
        #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func basicSceneIsAFixedPointOfTheWriter() throws {
        let r = try load("basic.sks")
        let reg = ComponentRegistry.standard()
        let bytes = r.scene.write(registry: reg)
        #expect(try SceneFile.read(bytes).write(registry: reg) == bytes)
        // and instantiates into the world without diagnostics
        var w = World()
        let loaded = SceneInstantiator.instantiate(r.scene, registry: reg, into: &w)
        #expect(loaded.diagnostics.isEmpty, "\(loaded.diagnostics)")
        #expect(w.get(Transform.self, for: loaded.entityByID["hero"]!)?.position == SIMD2(100, -200))
    }

    @Test func kitchenSinkNeverCrashesAndReportsWhatItCannotConvert() throws {
        let r = try load("kitchen_sink.sks")
        #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity >= .error }.isEmpty)
        let classes = Set(r.report.entries.filter { $0.status == .ignored && $0.isNode }.map(\.className))
        for c in ["SKShapeNode", "SKAudioNode", "SKLightNode", "SKCropNode", "SKEffectNode", "SKReferenceNode", "SKTransformNode"] {
            #expect(classes.contains(c), "missing warning for \(c)")
        }
        // Rectangular physics body becomes `rigidBody` + `collider` (SpriteKit mask -1 = all bits).
        let box = try #require(comp(r.scene, "crate", "collider"))
        #expect(floats(box["size"]) == [40, 40] && box["layers"] == .int(0xFFFF_FFFF) && box["mask"] == .int(0xFFFF_FFFF))
        let body = try #require(comp(r.scene, "crate", "rigidBody"))
        #expect(body["type"] == nil && floats(body["density"].map { .array([$0]) })?.first.map { $0 > 40 && $0 < 45 } == true, "dynamic is the default; density comes from the file")
        #expect(r.scene.extra["scene"].map { if case .object(let o) = $0 { o["gravity"] == nil } else { false } } == true, "default gravity is not written")
        #expect(r.scene.entity("coin")?.extra["sks"] != nil, "the coin actions are kept in extra.sks.actions")
        // The source class stays in the file (nothing is lost silently).
        #expect(r.scene.entity("circle")?.extra["sks"] == .object(JSONObject([("class", .string("SKShapeNode"))])))
        // anchorPoint (0.5, 0.5): the camera frames the center (origin).
        #expect(floats(comp(r.scene, "scene_camera", "transform")?["position"]) == [0, 0], "anchor 0.5: the scene center is the origin")
        #expect(r.report.coverage < 0.5)
        #expect(r.report.text.contains("ignored"))
        #expect(r.report.json != .null)
    }
}

@Suite struct ActionImportTests {
    private func actions(_ r: SKSImportResult, _ id: String) -> [JSONObject] {
        guard case .object(let sks)? = r.scene.entity(id)?.extra["sks"], case .array(let list)? = sks["actions"] else { return [] }
        return list.compactMap { if case .object(let o) = $0 { o } else { nil } }
    }
    private func f(_ v: JSONValue?) -> [Float] {
        switch v { case .array(let a)?: a.compactMap { if case .number(let n) = $0 { n.float } else { nil } }
        case .number(let n)?: n.float.map { [$0] } ?? []
        default: [] }
    }

    @Test func eachActionKindBecomesDescriptiveData() throws {
        let r = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("actions.sks"))
        func one(_ id: String) -> JSONObject { actions(r, id).first ?? JSONObject() }
        #expect(one("scaleby")["type"] == .string("scale") && f(one("scaleby")["by"]) == [2, 2] && f(one("scaleby")["duration"]) == [1])
        #expect(one("scaleby")["name"] == .string("a"))
        #expect(f(one("scaleto")["to"]) == [1.5, 1.5] && f(one("scalexy")["to"]) == [2, 3])
        #expect(one("wait")["type"] == .string("wait") && f(one("wait")["duration"]) == [0.5])
        #expect(f(one("fadein")["to"]) == [1] && f(one("fadeout")["to"]) == [0] && f(one("fadeto")["to"]) == [0.3])
        #expect(f(one("moveto")["to"]) == [10, -20], "flipped Y")
        #expect(f(one("movebyease")["by"]) == [5, -5] && one("movebyease")["timing"] == .string("easeInOut"))
        #expect(f(one("rotateto")["to"]) == [-1.5], "flipped rotation")
        #expect(one("remove")["type"] == .string("remove") && one("hide")["type"] == .string("hide") && one("unhide")["type"] == .string("unhide"))
        #expect(one("group")["type"] == .string("group"))
        if case .array(let inner)? = one("group")["actions"] { #expect(inner.count == 2) } else { Issue.record("group without children") }
        #expect(one("repeatn")["type"] == .string("repeat") && one("repeatn")["count"] == .int(3))
        #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func unknownActionsAreKeptByTypeAndReported() throws {
        let r = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("actions.sks"))
        for id in ["speed", "colorize", "playsound"] {
            #expect(actions(r, id).first?["type"] == .string("unknown") && actions(r, id).first?["class"] != nil, "\(id)")
        }
        #expect(r.report.entries.contains { $0.message.contains("no mapping") })
    }

    @Test func foreverRepeatOfASequenceKeepsTheNesting() throws {
        let r = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("kitchen_sink.sks"))
        let a = try #require(actions(r, "coin").first)
        #expect(a["type"] == .string("repeat") && a["forever"] == .bool(true) && a["name"] == .string("spin"))
        guard case .object(let seq)? = a["action"], case .array(let steps)? = seq["actions"] else { Issue.record("no sequence"); return }
        #expect(seq["type"] == .string("sequence") && steps.count == 3)
        guard case .object(let move) = steps[0] else { Issue.record("step 0"); return }
        #expect(move["type"] == .string("move") && f(move["by"]).first == 50)
    }
}
