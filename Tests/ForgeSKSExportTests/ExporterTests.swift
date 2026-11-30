// Copyright © 2026 Luan Aiezza.

import Foundation
import SpriteKit
import Testing
import ForgeJSON
import ForgeScene
import ForgeSKS
@testable import ForgeSKSExport

private let ownDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/sks/own")

/// Classes SpriteKit needs to rebuild an archived scene.
let allowedClasses: [AnyClass] = [
    SKScene.self, SKNode.self, SKSpriteNode.self, SKLabelNode.self, SKCameraNode.self, SKPhysicsBody.self, SKTexture.self,
    NSArray.self, NSDictionary.self, NSString.self, NSNumber.self, NSValue.self, NSColor.self,
]

@MainActor @Suite struct ExporterTests {
    private func tempURL() -> URL { URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-\(UUID().uuidString).sks") }

    private func exportBasic() throws -> (SceneFile, URL, ConversionReport) {
        let imported = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("basic.sks"))
        let url = tempURL()
        let report = try SKSExporter.export(imported.scene, to: url)
        return (imported.scene, url, report)
    }

    /// Real SpriteKit loads the exported file.
    @Test func realSpriteKitLoadsTheExportedFile() throws {
        let (_, url, report) = try exportBasic()
        defer { try? FileManager.default.removeItem(at: url) }
        let data = try Data(contentsOf: url)
        let scene = try #require(try NSKeyedUnarchiver.unarchivedObject(ofClasses: allowedClasses, from: data) as? SKScene)
        #expect(scene.size == CGSize(width: 800, height: 600))
        let hero = try #require(scene.childNode(withName: "hero") as? SKSpriteNode)
        #expect(hero.position == CGPoint(x: 100, y: 200), "Y is positive again")
        #expect(abs(hero.zRotation - 0.5) < 1e-6 && hero.xScale == 2 && hero.zPosition == 3 && hero.blendMode == .add)
        // The size after loading depends on the image, which does not exist here; the round trip below checks `size` in the file.
        #expect(abs(hero.alpha - 0.75) < 1e-6 && hero.size.height == 48)
        let tinted = try #require(hero.childNode(withName: "tinted") as? SKSpriteNode)
        #expect(tinted.anchorPoint == CGPoint(x: 0, y: 1) && tinted.colorBlendFactor == 1)
        let label = try #require(scene.childNode(withName: "group/score") as? SKLabelNode)
        #expect(label.text == "Score 100" && label.fontSize == 24 && label.horizontalAlignmentMode == .left && label.fontName == "Helvetica")
        #expect(scene.camera?.name == "cam" && scene.camera?.xScale == 2)
        #expect(report.coverage == 1)
    }

    /// Import, export, import reproduces the scene (round trip through Apple's format).
    @Test func importExportImportIsStable() throws {
        let (first, url, _) = try exportBasic()
        defer { try? FileManager.default.removeItem(at: url) }
        let second = try SKSImporter.importScene(contentsOf: url).scene
        let reg = ComponentRegistry.standard()
        func normalized(_ s: SceneFile) -> [UInt8] { var t = s; t.setHeader { $0.name = "x" }; return t.write(registry: reg) }
        // Ids of unnamed nodes change (they depend on the uid in the file), so compare by content, in order.
        func shape(_ s: SceneFile) -> [String] {
            s.entities.map { e in
                let comps = e.components.members.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: ";")
                return "\(e.name ?? "-")|\(comps)"
            }
        }
        #expect(shape(first) == shape(second))
        #expect(first.extra["scene"] == second.extra["scene"])
        _ = normalized
    }

    @Test func physicsBodiesRoundTripThroughRealSpriteKit() throws {
        let kitchen = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("kitchen_sink.sks"))
        let url = tempURL()
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try SKSExporter.export(kitchen.scene, to: url)
        let scene = try #require(try NSKeyedUnarchiver.unarchivedObject(ofClasses: allowedClasses, from: Data(contentsOf: url)) as? SKScene)
        let crate = try #require(scene.childNode(withName: "crate"))
        let body = try #require(crate.physicsBody)
        #expect(body.isDynamic && abs(body.density - 42.1875) < 0.01 && abs(body.friction - 0.2) < 1e-6)
        #expect(body.categoryBitMask == 0xFFFF_FFFF && body.collisionBitMask == 0xFFFF_FFFF)
        #expect(abs(scene.physicsWorld.gravity.dy + 9.8) < 1e-4)
    }

    @Test func exportsAHandWrittenForgeSceneAndReportsLosses() throws {
        let text = """
        {"kind":"scene","version":1,"name":"Hand","entities":[
          {"id":"a","name":"A","components":{"transform":{"position":[10,-20],"rotation":0.25},"sprite":{"texture":{"path":"art/hero.png"},"tint":[0.5,0.5,0.5,1]}}},
          {"id":"b","name":"B","parent":"a","components":{"text":{"text":"Hi","align":"center"},"collider":{}}},
          {"id":"c","parent":"a","sks":{"class":"SKEmitterNode"}}
        ]}
        """
        let s = try SceneFile.read(Array(text.utf8))
        let r = SKSExporter.makeScene(from: s)
        let a = try #require(r.scene.childNode(withName: "A") as? SKSpriteNode)
        #expect(a.position == CGPoint(x: 10, y: 20) && abs(a.zRotation + 0.25) < 1e-6 && a.colorBlendFactor == 1)
        let b = try #require(a.childNode(withName: "B") as? SKLabelNode)
        #expect(b.text == "Hi" && b.horizontalAlignmentMode == .center)
        #expect(r.report.entries.contains { $0.message.contains("audioSource") } == false)
        #expect(r.report.entries.contains { $0.message.contains("SKEmitterNode") })
        #expect(a.children.count == 2)
    }
}

@MainActor @Suite struct TilemapExportTests {
    @Test func tilemapSurvivesImportExportImport() throws {
        let first = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("tilemap.sks"))
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-tm-\(UUID().uuidString).sks")
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try SKSExporter.export(first.scene, to: url)
        let second = try SKSImporter.importScene(contentsOf: url)
        func tilemap(_ s: SceneFile) -> (JSONValue?, JSONValue?, JSONValue?) {
            let e = s.entities.first { $0.components["tilemap"] != nil }
            guard case .object(let m)? = e?.components["tilemap"], case .object(let t)? = e?.components["transform"] else { return (nil, nil, nil) }
            return (m["data"], t["position"], e?.extra["sks"])
        }
        let a = tilemap(first.scene), b = tilemap(second.scene)
        #expect(a.0 != nil && a.0 == b.0, "cells come back equal")
        #expect(a.1 == b.1, "the top-left corner position comes back equal")
        #expect(a.2 == b.2, "the tile order comes back equal")
        // and real SpriteKit loads the map
        let tileClasses: [AnyClass] = [SKTileMapNode.self, SKTileSet.self, SKTileGroup.self, SKTileDefinition.self, SKTileGroupRule.self]
        let data = try Data(contentsOf: url)
        let scene = try #require(try NSKeyedUnarchiver.unarchivedObject(ofClasses: allowedClasses + tileClasses, from: data) as? SKScene)
        let map = try #require(scene.children.compactMap { $0 as? SKTileMapNode }.first)
        #expect(map.numberOfColumns == 3 && map.numberOfRows == 2 && map.tileGroup(atColumn: 1, row: 0)?.name == "water" && map.tileGroup(atColumn: 1, row: 1) == nil)
    }
}

@MainActor @Suite struct EmitterExportTests {
    @Test func emitterSurvivesImportExportImport() throws {
        let first = try SKSImporter.importScene(contentsOf: ownDir.appendingPathComponent("kitchen_sink.sks"))
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-em-\(UUID().uuidString).sks")
        defer { try? FileManager.default.removeItem(at: url) }
        _ = try SKSExporter.export(first.scene, to: url)
        let second = try SKSImporter.importScene(contentsOf: url)
        func em(_ r: SKSImportResult) -> JSONValue? { r.scene.entity("sparks")?.components["particleEmitter"] }
        #expect(em(first) != nil && em(first) == em(second), "the emitter comes back equal")
    }
}
