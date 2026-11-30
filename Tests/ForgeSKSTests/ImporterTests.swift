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
        guard FileManager.default.fileExists(atPath: url.path) else { print("sem \(name) (fixture da Apple); ignorado"); return nil }
        return try SKSImporter.importScene(contentsOf: url)
    }

    @Test func convertsMyScene() throws {
        guard let r = try appleScene("MyScene.sks") else { return }
        let s = r.scene
        let registry = ComponentRegistry.standard()
        #expect(SceneValidator(registry: registry).validate(s).filter { $0.severity == .error }.isEmpty)
        #expect(s.entities.first?.id == "scene_camera")
        #expect(s.extra["scene"] != nil)
        // dois labels com texto e posição com Y invertido; os sprites de glifos dos labels não viram entidades
        let labels = s.entities.filter { $0.components["text"] != nil }
        #expect(labels.count == 2)
        #expect(!s.entities.contains { $0.components["sprite"] != nil && ($0.parent.flatMap(s.entity)?.components["text"] != nil) })
        let label = try #require(labels.first)
        guard case .object(let t)? = label.components["transform"], case .array(let p)? = t["position"], case .number(let py) = p[1] else { Issue.record("transform"); return }
        #expect((py.float ?? 0) < 0, "y positivo do SpriteKit vira negativo")
        // só o emissor e a forma (etapas 2.5/2.7) ficam de fora; os glifos dos labels são descartados de propósito
        #expect(Set(r.report.entries.filter { $0.status == .ignored && $0.isNode }.map(\.className)) == ["SKShapeNode"])
        #expect(r.report.coverage > 0.8)
        // grava e relê
        let bytes = s.write(registry: registry)
        #expect(try SceneFile.read(bytes).write(registry: registry) == bytes, "a cena convertida é ponto fixo do escritor")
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
            } catch is SKSImportError { /* ações e tile sets: etapas seguintes */ }
        }
        #expect(scenes >= 6)
    }

    @Test func unsupportedDocumentsAreReportedNotCrashed() throws {
        let url = appleDir.appendingPathComponent("TileSet_grid.sks")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        #expect(throws: SKSImportError.self) { try SKSImporter.importScene(contentsOf: url) }
    }
}

/// Fixtures **próprias** (geradas com `sks-fixture-gen`): redistribuíveis, rodam em qualquer máquina.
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
        // cena
        guard case .object(let settings)? = s.extra["scene"] else { Issue.record("sem `scene`"); return }
        #expect(floats(settings["size"]) == [800, 600] && settings["scaleMode"] == .string("aspectFit"))
        #expect(floats(settings["backgroundColor"]) == [0.1, 0.2, 0.3, 1])
        // a câmera do arquivo é a atual; não há câmera gerada
        #expect(s.entity("scene_camera") == nil)
        #expect(comp(s, "cam", "camera")?["current"] == .bool(true) && floats(comp(s, "cam", "camera")?["zoom"] .map { .array([$0]) }) == [0.5])
        // sprite: Y invertido, rotação invertida, escala, opacidade, blend, z, tamanho, textura
        let t = try #require(comp(s, "hero", "transform"))
        #expect(floats(t["position"]) == [100, -200] && floats(t["rotation"].map { .array([$0]) }) == [-0.5] && floats(t["scale"]) == [2, 1])
        let sp = try #require(comp(s, "hero", "sprite"))
        #expect(floats(sp["size"]) == [64, 48] && floats(sp["tint"]) == [1, 1, 1, 0.75] && sp["blend"] == .string("add") && sp["z"] == .int(3))
        #expect(AssetRef(json: sp["texture"] ?? .null)?.path == "hero.png")
        // filho com âncora (0, 1) e tinta: centro da imagem 16 px à direita e 16 abaixo (Y para baixo)
        let ts = try #require(comp(s, "tinted", "sprite"))
        #expect(s.entity("tinted")?.parent == "hero" && floats(ts["offset"]) == [16, 16] && floats(ts["tint"]) == [1, 0, 0, 1])
        #expect(floats(comp(s, "tinted", "transform")?["position"]) == [-50, -40])
        // label: texto, tamanho, cor, alinhamento à esquerda, fonte preservada
        let tx = try #require(comp(s, "score", "text"))
        #expect(tx["text"] == .string("Placar 100") && floats(tx["color"]) == [1, 1, 0, 1] && tx["align"] == .string("left"))
        #expect(s.entity("score")?.extra["sks"] == .object(JSONObject([("fontName", .string("Helvetica"))])))
        #expect(s.entity("score")?.parent == "group" && !s.entities.contains { $0.parent == "score" })
        // ordem dos irmãos e ids únicos para nomes repetidos
        #expect(s.children(of: "group").count == 3 && Set(s.entities.map(\.id)).count == s.entities.count)
        #expect(s.entities.filter { $0.name == "dup" }.count == 2)
        #expect(r.report.count(.ignored) == 0 && r.report.coverage == 1)
    }

    @Test func tilemapCellsRowsAndAtlasOrderAreDecoded() throws {
        let r = try load("tilemap.sks")
        let s = r.scene
        #expect(SceneValidator(registry: .standard()).validate(s).filter { $0.severity >= .error }.isEmpty)
        let map = try #require(comp(s, "mapa", "tilemap"))
        // SpriteKit: linha 0 embaixo; (0,0)=grama, (1,0)=água, (2,1)=grama → de cima para baixo: ",,0" e "0,1,"
        #expect(map["data"] == .string(",,0\n0,1,"))
        #expect(map["columns"] == .int(2) && floats(map["tileSize"]) == [16, 16])
        #expect(s.entity("mapa")?.extra["sks"] == .object(JSONObject([("tiles", .array([.string("grass"), .string("water")]))])))
        // âncora (0,0) em (100,100) e 2 linhas de 16: o canto superior esquerdo fica em (100, −132)
        #expect(floats(comp(s, "mapa", "transform")?["position"]) == [100, -132])
        #expect(r.report.entries.contains { $0.message.contains("atlas") })
        // a grade chega ao mundo
        var w = World()
        let loaded = SceneInstantiator.instantiate(s, registry: .standard(), into: &w)
        #expect(loaded.diagnostics.isEmpty)
        #expect(w.get(Tilemap.self, for: loaded.entityByID["mapa"]!)?.data == ",,0\n0,1,")
    }

    @Test func emitterParametersBecomeAParticleEmitter() throws {
        let r = try load("kitchen_sink.sks")
        let e = try #require(comp(r.scene, "sparks", "particleEmitter"))
        #expect(floats(e["birthRate"].map { .array([$0]) }) == [50] && floats(e["lifetime"].map { .array([$0]) }) == [1.5] && floats(e["speed"].map { .array([$0]) }) == [80])
        #expect(abs((floats(e["angle"].map { .array([$0]) })?.first ?? 0) + .pi / 2) < 1e-5, "ângulo de emissão com Y invertido")
        #expect(r.scene.entity("sparks")?.extra["sks"] == nil)
        #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func basicSceneIsAFixedPointOfTheWriter() throws {
        let r = try load("basic.sks")
        let reg = ComponentRegistry.standard()
        let bytes = r.scene.write(registry: reg)
        #expect(try SceneFile.read(bytes).write(registry: reg) == bytes)
        // e instancia no mundo sem diagnósticos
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
            #expect(classes.contains(c), "faltou aviso para \(c)")
        }
        // corpo de física retangular: vira `rigidBody` + `collider` (máscara -1 do SpriteKit = todos os bits)
        let box = try #require(comp(r.scene, "crate", "collider"))
        #expect(floats(box["size"]) == [40, 40] && box["layers"] == .int(0xFFFF_FFFF) && box["mask"] == .int(0xFFFF_FFFF))
        let body = try #require(comp(r.scene, "crate", "rigidBody"))
        #expect(body["type"] == nil && floats(body["density"].map { .array([$0]) })?.first.map { $0 > 40 && $0 < 45 } == true, "dinâmico é o padrão; densidade vem do arquivo")
        #expect(r.scene.extra["scene"].map { if case .object(let o) = $0 { o["gravity"] == nil } else { false } } == true, "gravidade padrão não é gravada")
        #expect(r.scene.entity("coin")?.extra["sks"] != nil, "as ações do coin ficam em extra.sks.actions")
        // a classe de origem fica no arquivo (nada se perde em silêncio)
        #expect(r.scene.entity("circle")?.extra["sks"] == .object(JSONObject([("class", .string("SKShapeNode"))])))
        // anchorPoint (0.5, 0.5): a câmera enquadra o centro (origem)
        #expect(floats(comp(r.scene, "scene_camera", "transform")?["position"]) == [0, 0], "âncora 0.5: o centro da cena é a origem")
        #expect(r.report.coverage < 0.5)
        #expect(r.report.text.contains("ignorado"))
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
        #expect(f(one("moveto")["to"]) == [10, -20], "Y invertido")
        #expect(f(one("movebyease")["by"]) == [5, -5] && one("movebyease")["timing"] == .string("easeInOut"))
        #expect(f(one("rotateto")["to"]) == [-1.5], "rotação invertida")
        #expect(one("remove")["type"] == .string("remove") && one("hide")["type"] == .string("hide") && one("unhide")["type"] == .string("unhide"))
        #expect(one("group")["type"] == .string("group"))
        if case .array(let inner)? = one("group")["actions"] { #expect(inner.count == 2) } else { Issue.record("group sem filhos") }
        #expect(one("repeatn")["type"] == .string("repeat") && one("repeatn")["count"] == .int(3))
        #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func unknownActionsAreKeptByTypeAndReported() throws {
        let r = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("actions.sks"))
        for id in ["speed", "colorize", "playsound"] {
            #expect(actions(r, id).first?["type"] == .string("unknown") && actions(r, id).first?["class"] != nil, "\(id)")
        }
        #expect(r.report.entries.contains { $0.message.contains("sem mapeamento") })
    }

    @Test func foreverRepeatOfASequenceKeepsTheNesting() throws {
        let r = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("kitchen_sink.sks"))
        let a = try #require(actions(r, "coin").first)
        #expect(a["type"] == .string("repeat") && a["forever"] == .bool(true) && a["name"] == .string("spin"))
        guard case .object(let seq)? = a["action"], case .array(let steps)? = seq["actions"] else { Issue.record("sem sequência"); return }
        #expect(seq["type"] == .string("sequence") && steps.count == 3)
        guard case .object(let move) = steps[0] else { Issue.record("passo 0"); return }
        #expect(move["type"] == .string("move") && f(move["by"]).first == 50)
    }
}
