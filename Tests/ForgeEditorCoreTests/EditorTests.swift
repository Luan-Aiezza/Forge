// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
import ForgeMath
@testable import ForgeScene
@testable import ForgeEditorCore

private func doc(_ text: String = #"{"kind":"scene","version":1,"entities":[]}"#) throws -> EditorDocument {
    let d = EditorDocument(scene: try SceneFile.read(Array(text.utf8)))
    return d
}

private let sample = """
{"kind":"scene","version":1,"entities":[
 {"id":"root","name":"Root","components":{"transform":{"position":[100,100],"rotation":0}}},
 {"id":"a","name":"A","parent":"root","components":{"transform":{"position":[10,0]},"sprite":{"z":2}}},
 {"id":"b","name":"B","parent":"root","components":{"transform":{}}},
 {"id":"c","name":"C","parent":"a","components":{"transform":{}}},
 {"id":"x","components":{"mystery":{"k":1}}}
]}
"""

@Suite struct EditorDocumentTests {
    @Test func openSaveRoundTripAndDirtyTracking() throws {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-ed-\(UUID().uuidString).forge.json")
        defer { try? FileManager.default.removeItem(at: url) }
        let d = try doc(sample)
        try d.save(to: url)
        let reopened = try EditorDocument.open(url)
        #expect(reopened.scene.write(registry: reopened.registry) == d.scene.write(registry: d.registry) && !reopened.isDirty && reopened.fileURL == url)
        _ = try reopened.addEntity(name: "Novo")
        #expect(reopened.isDirty)
        try reopened.undo()
        #expect(!reopened.isDirty, "desfazer até o estado salvo deixa o documento limpo")
        _ = try reopened.addEntity(name: "Novo")
        try reopened.save()
        let saved = try SceneFile.read(contentsOf: url)
        #expect(!reopened.isDirty && saved.entities.count == 6)
        #expect(throws: (any Error).self) { try EditorDocument().save() }
    }

    @Test func addUniqueNamesDeleteAndUndo() throws {
        let d = try doc(sample)
        let n1 = try d.addEntity(name: "A", parent: "root")
        #expect(d.scene.entity(n1)?.name == "A 2" && d.selection == [n1] && d.scene.entity(n1)?.parent == "root")
        let n2 = try d.addEntity(name: "A", parent: "root")
        #expect(d.scene.entity(n2)?.name == "A 3")
        d.select(["a"]); try d.deleteSelection()
        #expect(!d.scene.contains("a") && !d.scene.contains("c") && d.selection.isEmpty, "apagar leva a subárvore")
        try d.undo()
        #expect(d.scene.contains("a") && d.scene.contains("c") && d.scene.entity("c")?.parent == "a")
        d.select(["a", "c"]); try d.deleteSelection()
        #expect(!d.scene.contains("c"), "pai e filho selecionados: só o pai é apagado, uma vez")
        try d.undo()
        #expect(d.scene.contains("c"))
    }

    @Test func duplicateRemapsInternalRefsOnly() throws {
        var reg = ComponentRegistry.standard()
        try reg.register(Follow.self)
        let text = """
        {"kind":"scene","version":1,"entities":[
          {"id":"p","name":"P","components":{"follow":{"target":"k"}}},
          {"id":"k","name":"K","parent":"p"},
          {"id":"o","name":"Outro"},
          {"id":"q","parent":"p","components":{"follow":{"target":"o"}}}
        ]}
        """
        let d = EditorDocument(scene: try SceneFile.read(Array(text.utf8)), registry: reg)
        d.select(["p"])
        let created = try d.duplicateSelection()
        #expect(created.count == 1 && d.selection == created)
        let copy = try #require(d.scene.entity(created[0]))
        #expect(copy.name == "P 2" && d.scene.subtree(of: created[0]).count == 3)
        let kidIDs = d.scene.children(of: created[0])
        #expect(kidIDs.count == 2 && !kidIDs.contains("k") && !kidIDs.contains("q"))
        // a referência p→k ficou dentro da cópia; a de q→o aponta para fora (continua "o")
        #expect(copy.components["follow"] == .object(JSONObject([("target", .string(kidIDs[0]))])))
        let q = try #require(d.scene.entity(kidIDs[1]))
        #expect(q.components["follow"] == .object(JSONObject([("target", .string("o"))])))
        #expect(d.scene.entity("p") != nil && d.scene.entity("k")?.parent == "p", "o original intacto")
        try d.undo()
        #expect(d.scene.entities.count == 4, "duplicar é um passo só")
        _ = try d.addEntity(name: "x"); _ = try d.addEntity(name: "x")   // a validação continua limpa
        #expect(SceneValidator(registry: reg).validate(d.scene).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func reparentNudgeAndRename() throws {
        let d = try doc(sample)
        try d.reparent("b", to: "a")
        #expect(d.scene.children(of: "a") == ["b", "c"], "sem irmão de referência: vira o primeiro filho")
        try d.nudge("b", by: -1)
        #expect(d.scene.children(of: "a") == ["b", "c"], "na ponta, nada acontece")
        let before = d.history.undoStack.count
        try d.nudge("b", by: -1)
        #expect(d.history.undoStack.count == before)
        try d.nudge("b", by: 1)
        #expect(d.scene.children(of: "a") == ["c", "b"])
        try d.rename("b", to: "C")
        #expect(d.scene.entity("b")?.name == "C 2" && d.scene.contains("b"), "o id não muda; o nome fica único")
        #expect(throws: (any Error).self) { try d.reparent("root", to: "c") }
    }

    @Test func selectionRoots() throws {
        let d = try doc(sample)
        d.select(["root", "a", "c", "b"])
        #expect(d.selectionRoots == ["root"])
        d.select(["c", "b"])
        #expect(d.selectionRoots == ["c", "b"])
        d.toggleSelection("b"); #expect(d.selection == ["c"])
        d.select(["nao-existe", "a"]); #expect(d.selection == ["a"])
    }

    /// E.7: quem escuta `onCommand` reproduz o documento (é o que o live edit envia ao jogo).
    @Test func commandStreamReplicatesTheDocument() throws {
        let d = try doc(sample)
        var mirror = d.scene
        var sent: [EditCommand] = []
        d.onCommand = { cmd in sent.append(cmd); _ = try? cmd.apply(to: &mirror, registry: d.registry) }
        _ = try d.addEntity(name: "N", parent: "b")
        d.select(["a"]); _ = try d.duplicateSelection()
        try d.setField("a", component: "sprite", field: "z", value: .int(9))
        d.select(["root"]); try d.translateSelection(by: Vector2(5, 5))
        try d.rename("b", to: "Bee")
        d.select(["c"]); try d.deleteSelection()
        #expect(mirror == d.scene)
        try d.undo(); try d.undo()
        #expect(mirror == d.scene, "desfazer também é um comando")
        try d.redo()
        #expect(mirror == d.scene && sent.count >= 8)
        // cada comando enviado sobrevive ao fio
        for c in sent { #expect(try EditCommand(json: try JSONParser.parse(JSONWriter.write(c.json, policy: .never))) == c) }
    }
}

@Suite struct EditorInspectorTests {
    @Test func sectionsComeFromTheRegistryWithDefaultsAndOverrideFlags() throws {
        let d = try doc(sample)
        let sections = d.inspector(for: "a")
        #expect(sections.map(\.component) == ["transform", "sprite"])
        let t = try #require(sections.first)
        let pos = try #require(t.fields.first { $0.name == "position" })
        #expect(pos.type == .vec2 && pos.isOverridden && pos.subfields == ["x", "y"])
        let scale = try #require(t.fields.first { $0.name == "scale" })
        #expect(!scale.isOverridden && scale.value == scale.defaultValue && scale.defaultValue == .array([.int(1), .int(1)]))
        let rot = try #require(t.fields.first { $0.name == "rotation" })
        #expect(rot.isAngle && rot.animatable)
        let z = try #require(sections[1].fields.first { $0.name == "z" })
        #expect(z.value == .int(2) && z.isOverridden && z.type == .int)
        let blend = try #require(sections[1].fields.first { $0.name == "blend" })
        #expect(blend.enumCases == ["alpha", "add", "multiply", "premultiplied"] && !blend.isOverridden)
        // desconhecido: JSON cru, somente leitura
        let mystery = try #require(d.inspector(for: "x").first)
        #expect(!mystery.isKnown && mystery.fields.isEmpty && mystery.raw == .object(JSONObject([("k", .int(1))])))
        #expect(d.inspector(for: "nao").isEmpty)
    }

    @Test func editingValidatesTypesAndResetsToDefault() throws {
        let d = try doc(sample)
        try d.setField("b", component: "transform", field: "position", value: .array([.int(3), .int(4)]))
        #expect(d.scene.entity("b")?.components["transform"] == .object(JSONObject([("position", .array([.int(3), .int(4)]))])))
        try d.setSubfield("b", component: "transform", field: "position", sub: "y", value: 9)
        #expect(d.inspector(for: "b")[0].fields.first { $0.name == "position" }?.value == .array([.int(3), .float(9)]))
        #expect(throws: EditorError.invalidValue(path: "transform.position", expected: "vec2")) { try d.setField("b", component: "transform", field: "position", value: .string("x")) }
        #expect(throws: EditorError.invalidValue(path: "sprite.blend", expected: "enumeration")) { try d.setField("a", component: "sprite", field: "blend", value: .string("xor")) }
        #expect(throws: EditorError.unknownField("transform.nope")) { try d.setField("b", component: "transform", field: "nope", value: .int(1)) }
        #expect(throws: EditorError.unknownComponent("b/camera")) { try d.setField("b", component: "camera", field: "zoom", value: .int(1)) }
        #expect(throws: EditorError.unknownEntity("zz")) { try d.setField("zz", component: "transform", field: "position", value: .null) }
        try d.resetField("b", component: "transform", field: "position")
        #expect(d.scene.entity("b")?.components["transform"] == .object(JSONObject()))
        try d.undo()
        #expect(d.inspector(for: "b")[0].fields.first { $0.name == "position" }?.isOverridden == true)
    }

    @Test func addAndRemoveComponentsAndAliases() throws {
        let d = try doc(sample)
        #expect(d.availableComponents(for: "b").contains("sprite") && !d.availableComponents(for: "b").contains("transform"))
        try d.addComponent("b", "sprite")
        #expect(d.scene.entity("b")?.components.keys == ["transform", "sprite"] && !d.availableComponents(for: "b").contains("sprite"))
        #expect(throws: EditorError.componentExists("sprite")) { try d.addComponent("b", "sprite") }
        #expect(throws: EditorError.unknownComponent("nada")) { try d.addComponent("b", "nada") }
        try d.removeComponent("b", "sprite")
        #expect(d.scene.entity("b")?.components["sprite"] == nil)
        try d.removeComponent("x", "mystery")   // até o desconhecido pode ser removido
        #expect(d.scene.entity("x")?.components.count == 0)
        #expect(throws: EditorError.unknownComponent("sprite")) { try d.removeComponent("b", "sprite") }
    }

    @Test func readOnlyFieldsRefuseEdits() throws {
        var reg = ComponentRegistry.standard(); try reg.register(ReadOnlyBox.self)
        let d = EditorDocument(scene: try SceneFile.read(Array(#"{"kind":"scene","version":1,"entities":[{"id":"e","components":{"ro":{}}}]}"#.utf8)), registry: reg)
        #expect(throws: EditorError.readOnly("ro.id")) { try d.setField("e", component: "ro", field: "id", value: .int(5)) }
        try d.setField("e", component: "ro", field: "free", value: .int(5))
        #expect(d.inspector(for: "e")[0].fields.first { $0.name == "id" }?.readOnly == true)
    }
}

@Suite struct EditorTransformTests {
    @Test func translateRespectsParentTransformSnapAndDragMerging() throws {
        let text = """
        {"kind":"scene","version":1,"entities":[
          {"id":"p","components":{"transform":{"position":[100,0],"rotation":1.5707964}}},
          {"id":"k","parent":"p","components":{"transform":{"position":[10,0]}}}
        ]}
        """
        let d = EditorDocument(scene: try SceneFile.read(Array(text.utf8)))
        d.now = { 0 }
        d.select(["k"])
        let w0 = d.worldMatrix(of: "k").origin
        #expect(w0.isEqualApprox(Vector2(100, 10)), "o pai gira 90°: (10,0) vira (0,10) + (100,0)")
        try d.translateSelection(by: Vector2(0, 20))                    // 20 px para baixo no mundo
        #expect(d.worldMatrix(of: "k").origin.isEqualApprox(Vector2(100, 30)))
        guard case .object(let tr)? = d.scene.entity("k")?.components["transform"], case .array(let p)? = tr["position"], case .number(let lx) = p[0] else { Issue.record("posição"); return }
        #expect(abs((lx.float ?? 0) - 30) < 1e-3, "no espaço do pai (girado) isso é +20 em x local")
        // snap em grade de 16 no mundo
        try d.moveSelection(toWorld: ["k": Vector2(107, 41)], snap: 16)
        #expect(d.worldMatrix(of: "k").origin.isEqualApprox(Vector2(112, 48)))
        // arraste: 30 passos em 0,3 s = um passo de desfazer
        var t = 100.0   // longe dos passos anteriores: não funde com eles
        d.now = { t }
        let before = d.history.undoStack.count
        for i in 0..<30 { t += 0.01; try d.moveSelection(toWorld: ["k": Vector2(200 + Float(i), 200)]) }
        #expect(d.history.undoStack.count == before + 1)
        try d.undo()
        #expect(d.worldMatrix(of: "k").origin.isEqualApprox(Vector2(112, 48)), "desfazer volta ao ponto de partida do arraste")
    }

    @Test func multiSelectionMovesRootsOnceAndMergesTheBatch() throws {
        let text = """
        {"kind":"scene","version":1,"entities":[
          {"id":"a","components":{"transform":{"position":[0,0]}}},
          {"id":"b","parent":"a","components":{"transform":{"position":[5,5]}}},
          {"id":"c","components":{"transform":{"position":[50,50]}}}
        ]}
        """
        let d = EditorDocument(scene: try SceneFile.read(Array(text.utf8)))
        var t = 0.0; d.now = { t }
        d.select(["a", "b", "c"])
        let n = d.history.undoStack.count
        for _ in 0..<5 { t += 0.01; try d.translateSelection(by: Vector2(1, 0)) }
        #expect(d.worldMatrix(of: "a").origin == Vector2(5, 0) && d.worldMatrix(of: "c").origin == Vector2(55, 50))
        #expect(d.worldMatrix(of: "b").origin == Vector2(10, 5), "o filho acompanha o pai e não é movido de novo")
        #expect(d.history.undoStack.count == n + 1, "arraste de várias entidades = um passo")
    }

    @Test func rotateAndScaleWithSnap() throws {
        let d = try doc(#"{"kind":"scene","version":1,"entities":[{"id":"a","components":{"transform":{"rotation":0.1}}},{"id":"n"}]}"#)
        d.select(["a", "n"])
        try d.rotateSelection(by: FMath.degToRad(40), snapDegrees: 15)
        guard case .object(let tr)? = d.scene.entity("a")?.components["transform"], case .number(let r)? = tr["rotation"] else { Issue.record("rotação"); return }
        #expect(abs((r.float ?? 0) - FMath.degToRad(45)) < 1e-4, "5,7° + 40° = 45,7° → 45° na grade de 15°")
        try d.scaleSelection(by: 2, snap: 0.5)
        #expect(d.inspector(for: "a")[0].fields.first { $0.name == "scale" }?.value == .array([.float(2), .float(2)]))
        try d.scaleSelection(by: 0)       // fator inválido: nada
        #expect(d.scene.entity("n")?.components.count == 0, "sem transform: ignorado")
    }
}

@Component("ro")
struct ReadOnlyBox { @Prop(usage: .readOnly) var id: Int = 1; var free: Int = 0 }

@Component("follow")
struct Follow { var target: Entity?; var speed: Float = 1 }

private extension SIMD2 where Scalar == Float {
    func isEqualApprox(_ o: SIMD2<Float>) -> Bool { abs(x - o.x) < 1e-3 && abs(y - o.y) < 1e-3 }
}

@Suite struct EditorDropTests {
    private func doc() throws -> EditorDocument {
        EditorDocument(scene: try SceneFile.read(Array("""
        {"kind":"scene","version":1,"entities":[
          {"id":"a","name":"A"},{"id":"a1","parent":"a"},{"id":"a2","parent":"a"},
          {"id":"b","name":"B"},{"id":"c","name":"C"},{"id":"d"}]}
        """.utf8)))
    }

    @Test func rulesForbidCyclesAndUnknownTargets() throws {
        let d = try doc()
        #expect(!d.canDrop(["a"], on: "a", .inside) && !d.canDrop(["a"], on: "a1", .inside), "nem em si nem num descendente")
        #expect(!d.canDrop(["a", "b"], on: "a2", .before), "basta um do grupo ser ancestral do alvo")
        #expect(d.canDrop(["a1"], on: "b", .inside) && d.canDrop(["b"], on: "a", .after))
        #expect(!d.canDrop([], on: "a", .inside) && !d.canDrop(["x"], on: "a", .inside) && !d.canDrop(["a"], on: "x", .inside))
        #expect(throws: EditorError.self) { try d.drop(["a"], on: "a1", .inside) }
    }

    @Test func dropInsideBeforeAndAfterKeepOrderAndUndoInOneStep() throws {
        let d = try doc()
        try d.drop(["b"], on: "a", .inside)
        #expect(d.scene.children(of: "a") == ["a1", "a2", "b"], "dentro = último filho")
        try d.drop(["d"], on: "a2", .before)
        #expect(d.scene.children(of: "a") == ["a1", "d", "a2", "b"])
        try d.drop(["c"], on: "a1", .after)
        #expect(d.scene.children(of: "a") == ["a1", "c", "d", "a2", "b"])
        try d.drop(["a1"], on: "a", .before)
        #expect(d.scene.children(of: nil) == ["a1", "a"], "antes de uma raiz: vira a primeira raiz")
        try d.undo()
        #expect(d.scene.children(of: nil) == ["a"] && d.scene.children(of: "a").first == "a1")
    }

    @Test func groupDropKeepsRelativeOrderAndMovesSubtreesOnce() throws {
        let d = try doc()
        try d.drop(["c", "a", "a1", "d"], on: "b", .inside)   // a1 vai junto de a (raiz do grupo é só a)
        #expect(d.scene.children(of: "b") == ["a", "c", "d"], "ordem do documento: a, c, d")
        #expect(d.scene.children(of: "a") == ["a1", "a2"] && d.scene.entities.count == 6)
        try d.undo()
        #expect(d.scene.children(of: "b").isEmpty && d.scene.children(of: nil) == ["a", "b", "c", "d"], "um passo desfaz o grupo inteiro")
    }
}
