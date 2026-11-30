// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
@testable import ForgeScene
@testable import ForgeEditorCore

@Suite struct NodeCatalogTests {
    private let catalog = NodeCatalog()

    @Test func coversTheBasicGodot2DNodes() {
        let godot = Set(catalog.templates.compactMap(\.godotName))
        for n in ["Node", "Node2D", "Marker2D", "Sprite2D", "AnimatedSprite2D", "Label", "TileMapLayer", "Camera2D", "CPUParticles2D", "StaticBody2D", "RigidBody2D",
                  "CharacterBody2D", "AnimatableBody2D", "Area2D", "AudioStreamPlayer", "AudioStreamPlayer2D", "Timer", "RayCast2D", "ColorRect", "ParallaxLayer"] {
            #expect(godot.contains(n), "missing the equivalent of \(n)")
        }
        #expect(catalog.categories == ["Basic", "Visual", "Physics", "Drawing", "Animation", "Light & Navigation", "Interface", "Audio"])
        #expect(Set(catalog.templates.map(\.id)).count == catalog.templates.count, "unique ids")
    }

    @Test func everyTemplateBuildsAValidSceneAndIsRecognizedAsItself() throws {
        let registry = ComponentRegistry.standard()
        for t in catalog.templates {
            let doc = EditorDocument(registry: registry)
            let id = try doc.addNode(t)
            let errors = SceneValidator(registry: registry).validate(doc.scene).filter { $0.severity >= .error }
            #expect(errors.isEmpty, "\(t.id): \(errors)")
            for c in t.components { #expect(registry.descriptor(named: c.0) != nil, "\(t.id): component \(c.0) does not exist") }
            if !t.signature.isEmpty {
                #expect(doc.nodeKind(of: id)?.id == t.id, "\(t.id) should recognize itself (recognized \(doc.nodeKind(of: id)?.id ?? "nothing"))")
            }
            // Saving and re-reading does not change recognition (defaults are omitted in the file).
            let reread = try SceneFile.read(doc.scene.write(registry: registry))
            #expect(doc.catalog.kind(of: reread.entities[0], registry: registry).id == doc.nodeKind(of: id)?.id, "\(t.id)")
        }
    }

    @Test func derivedKindsFallBackToTheirParentType() throws {
        let registry = ComponentRegistry.standard()
        let doc = EditorDocument(registry: registry)
        for (template, expected) in [("marker2d", "node2d"), ("tilemap_iso", "tilemap"), ("tilemap_hex", "tilemap")] {
            let id = try doc.addNode(catalog.template(id: template)!)
            #expect(doc.nodeKind(of: id)?.id == expected, "\(template) → \(expected)")
        }
        let empty = try doc.addNode(catalog.template(id: "node")!)
        #expect(doc.nodeKind(of: empty)?.id == "node")
        // The more specific template wins: character + sprite is still a character body.
        try doc.addComponent(try doc.addNode(catalog.template(id: "characterbody2d")!), "sprite")
        #expect(doc.nodeKind(of: doc.selection[0])?.id == "characterbody2d")
        // Trigger vs static vs rigid vs animatable body (same collider, different values).
        #expect(doc.nodeKind(of: try doc.addNode(catalog.template(id: "area2d")!))?.id == "area2d")
        #expect(doc.nodeKind(of: try doc.addNode(catalog.template(id: "staticbody2d")!))?.id == "staticbody2d")
        #expect(doc.nodeKind(of: try doc.addNode(catalog.template(id: "animatablebody2d")!))?.id == "animatablebody2d")
        #expect(doc.nodeKind(of: try doc.addNode(catalog.template(id: "rigidbody2d")!))?.id == "rigidbody2d")
    }

    @Test func searchIsAccentAndCaseInsensitiveAndRanksNames() {
        func ids(_ q: String) -> [String] { catalog.search(q).map(\.id) }
        #expect(ids("sprite").prefix(2) == ["sprite2d", "animatedsprite2d"] || ids("sprite").first == "sprite2d")
        #expect(ids("CAMERA").first == "camera2d" && ids("câmera").first == "camera2d")
        #expect(ids("rigidbody2d").first == "rigidbody2d", "by Godot name")
        #expect(ids("zone").contains("area2d") && ids("trigger").contains("area2d"))
        #expect(ids("rigid body") == ["rigidbody2d"] || ids("rigid body").first == "rigidbody2d", "several terms: all must appear")
        #expect(ids("").count == catalog.templates.count && ids("zzzz").isEmpty)
        #expect(ids("tilemaplayer").contains("tilemap") && ids("player").contains("characterbody2d") && ids("aseprite").contains("animatedsprite2d"))
    }
}

@Suite struct NodeDocumentTests {
    private let catalog = NodeCatalog()

    @Test func addNodeCreatesWithComponentsNamesSelectionAndOneUndoStep() throws {
        let d = EditorDocument()
        let a = try d.addNode(catalog.template(id: "sprite2d")!)
        let b = try d.addNode(catalog.template(id: "sprite2d")!)
        #expect(d.scene.entity(a)?.name == "Sprite 2D" && d.scene.entity(b)?.name == "Sprite 2D 2" && d.selection == [b])
        #expect(d.scene.entity(a)?.components.keys == ["transform", "sprite"])
        let kid = try d.addNode(catalog.template(id: "camera2d")!, parent: a, name: "View")
        #expect(d.scene.entity(kid)?.parent == a && d.scene.entity(kid)?.name == "View")
        let steps = d.history.undoStack.count
        try d.undo()
        #expect(!d.scene.contains(kid) && d.history.undoStack.count == steps - 1)
        #expect(throws: (any Error).self) { try d.addNode(self.catalog.template(id: "node")!, parent: "does-not-exist") }
        let empty = try d.addNode(catalog.template(id: "node")!)
        #expect(d.scene.entity(empty)?.components.count == 0)
    }

    @Test func templatesWithChildrenBuildTheWholeSubtreeInOneStep() throws {
        let body: [(String, JSONObject)] = [("transform", JSONObject()), ("collider", JSONObject()), ("characterBody", JSONObject())]
        let tpl = NodeTemplate(id: "hero", name: "Hèro", category: "Project", baseName: "Hèro", components: body,
                               children: [.init(name: "Sprite", components: [("transform", JSONObject()), ("sprite", JSONObject())]),
                                          .init(name: "Vièw", components: [("transform", JSONObject()), ("camera", JSONObject())], children: [.init(name: "Mark")])])
        let d = EditorDocument()
        let root = try d.addNode(tpl)
        #expect(d.scene.entities.count == 4 && d.scene.children(of: root).count == 2)
        let vision = d.scene.children(of: root)[1]
        #expect(d.scene.entity(vision)?.name == "Vièw" && d.scene.children(of: vision).count == 1)
        #expect(Set(d.scene.entities.map(\.id)).count == 4)
        try d.undo()
        #expect(d.scene.entities.isEmpty, "one step undoes the whole subtree")
    }

    @Test func applyTemplateOnlyAddsWhatIsMissing() throws {
        let d = EditorDocument()
        let id = try d.addNode(catalog.template(id: "node2d")!)
        try d.setField(id, component: "transform", field: "position", value: .array([.int(7), .int(8)]))
        let added = try d.applyTemplate(catalog.template(id: "rigidbody2d")!, to: id)
        #expect(added == ["collider", "rigidBody"])
        #expect(d.scene.entity(id)?.components["transform"] == .object(JSONObject([("position", .array([.int(7), .int(8)]))])), "existing values are unchanged")
        #expect(d.nodeKind(of: id)?.id == "rigidbody2d")
        #expect(try d.applyTemplate(catalog.template(id: "rigidbody2d")!, to: id).isEmpty, "idempotent")
        #expect(throws: EditorError.self) { try d.applyTemplate(self.catalog.template(id: "node2d")!, to: "x") }
    }
}

@Suite struct NodeFileTests {
    private func project(_ files: [String: String]) throws -> URL {
        let root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-nodes-\(UUID().uuidString)")
        let dir = root.appendingPathComponent(NodeCatalog.projectFolder)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (n, text) in files { try Data(text.utf8).write(to: dir.appendingPathComponent(n)) }
        return root
    }

    private let enemy = """
    {"kind":"resource","version":1,"type":"nodeTemplate","name":"Enemy","data":{"id":"enemy","category":"My Nodes","icon":"ant","summary":"Patrols and deals damage","godot":"CharacterBody2D",
      "tags":["evil","villâin"],"baseName":"Enemy","signature":["characterBody","animatedSprite"],
      "components":{"transform":{},"collider":{"size":[20,28]},"characterBody":{}},
      "children":[{"name":"Sprite","components":{"transform":{},"sprite":{},"animatedSprite":{}}}]}}
    """

    @Test func projectTemplatesAreLoadedSearchedBuiltAndRecognized() throws {
        let root = try project(["enemy.node.json": enemy])
        defer { try? FileManager.default.removeItem(at: root) }
        let c = NodeCatalog.load(projectRoot: root)
        #expect(c.diagnostics.filter { $0.severity >= .error }.isEmpty, "\(c.diagnostics)")
        let t = try #require(c.template(id: "enemy"))
        #expect(!t.isBuiltIn && t.category == "My Nodes" && c.categories.last == "My Nodes" && c.search("villain").first?.id == "enemy"
                && c.search("VILLÂIN").first?.id == "enemy" && c.search("antagonist").isEmpty)
        let d = EditorDocument()
        d.catalog = c
        let id = try d.addNode(t)
        #expect(d.scene.children(of: id).count == 1 && d.scene.entity(id)?.name == "Enemy")
        let child = d.scene.children(of: id)[0]
        try d.addComponent(id, "animatedSprite")   // the enemy is only recognized with both signature components
        #expect(d.nodeKind(of: id)?.id == "enemy" && d.nodeKind(of: child)?.id == "animatedsprite2d")
    }

    @Test func aProjectFileOverridesABuiltInAndBadFilesAreReportedNotFatal() throws {
        let override = #"{"kind":"resource","version":1,"type":"nodeTemplate","name":"My Sprite","data":{"id":"sprite2d","components":{"transform":{},"sprite":{"z":5}}}}"#
        let root = try project([
            "a_override.node.json": override,
            "b_junk.node.json": "not json",
            "c_kind.node.json": #"{"kind":"scene","version":1}"#,
            "d_no_id.node.json": #"{"kind":"resource","version":1,"type":"nodeTemplate","data":{"components":{}}}"#,
            "e_bad_value.node.json": #"{"kind":"resource","version":1,"type":"nodeTemplate","data":{"id":"bad","components":{"sprite":{"z":"x"}}}}"#,
            "f_bad_id.node.json": #"{"kind":"resource","version":1,"type":"nodeTemplate","data":{"id":"x y","components":{}}}"#,
            "not_a_template.json": "ignored",
        ])
        defer { try? FileManager.default.removeItem(at: root) }
        let c = NodeCatalog.load(projectRoot: root)
        #expect(c.template(id: "sprite2d")?.name == "My Sprite" && c.templates.count == NodeCatalog.builtIn.count, "replaced, not duplicated")
        #expect(c.diagnostics.contains { $0.severity == .info && $0.message.contains("replaces") })
        let errors = c.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 5, "each bad file becomes an error: \(errors)")
        #expect(c.template(id: "bad") == nil)
        #expect(NodeCatalog.load(projectRoot: root.appendingPathComponent("does-not-exist")).templates.count == NodeCatalog.builtIn.count)
    }

    @Test func limitsAndUnknownComponentsAreHandled() throws {
        var deep = #"{"name":"x"}"#
        for _ in 0..<12 { deep = #"{"name":"x","children":[\#(deep)]}"# }
        #expect(throws: SceneError.self) { try NodeCatalog.parse(Array(#"{"kind":"resource","version":1,"type":"nodeTemplate","data":{"id":"d","children":[\#(deep)]}}"#.utf8)) }
        let many = (0..<300).map { _ in #"{"name":"n"}"# }.joined(separator: ",")
        #expect(throws: SceneError.self) { try NodeCatalog.parse(Array(#"{"kind":"resource","version":1,"type":"nodeTemplate","data":{"id":"m","children":[\#(many)]}}"#.utf8)) }
        let (t, diags) = try NodeCatalog.parse(Array(#"{"kind":"resource","version":1,"type":"nodeTemplate","data":{"id":"u","components":{"myComponent":{"a":1}}}}"#.utf8))
        #expect(t.components.count == 1 && diags.contains { $0.severity == .warning && $0.message.contains("unknown") })
    }

    @Test func openingADocumentLoadsTheProjectCatalog() throws {
        let root = try project(["enemy.node.json": enemy])
        defer { try? FileManager.default.removeItem(at: root) }
        try Data(#"{"kind":"project","version":1}"#.utf8).write(to: root.appendingPathComponent(ProjectSettings.filename))
        let file = root.appendingPathComponent("level.forge.json")
        try Data(#"{"kind":"scene","version":1}"#.utf8).write(to: file)
        let d = try EditorDocument.open(file)
        #expect(d.catalog.template(id: "enemy") != nil)
    }
}
