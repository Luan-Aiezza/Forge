// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
@testable import ForgeScene

@Component("transform")
struct STransform { var position: SIMD2<Float> = .zero; var rotation: Float = 0; var scale: SIMD2<Float> = .one }

@Component("body", aliases: ["rigid"])
struct Body {
    @Prop(min: 0, max: 100) var mass: Float = 1
    var target: Entity?
    var art: AssetRef = AssetRef(path: "")
    var kind: BodyKind = .dynamic
    var tags: Int = 0
}
enum BodyKind: String, FieldEnum { case dynamic, fixed }

func sceneRegistry() throws -> ComponentRegistry {
    var r = ComponentRegistry()
    try r.register(STransform.self)
    try r.register(Body.self)
    return r
}

let canonicalScene = """
{
  "kind": "scene",
  "version": 1,
  "uid": "uid://q8d2m5v1ra",
  "name": "Level1",
  "dependencies": [
    {"uid": "uid://k3m9x2q7w4", "path": "art/hero.png"}
  ],
  "editor": {"grid": 16},
  "entities": [
    {
      "id": "root",
      "name": "Root",
      "components": {
        "transform": {}
      }
    },
    {
      "id": "player",
      "name": "Player",
      "parent": "root",
      "components": {
        "transform": {
          "position": [10.5, -3],
          "rotation": 0.1
        },
        "body": {
          "mass": 2.5,
          "art": {"uid": "uid://k3m9x2q7w4", "path": "art/hero.png"},
          "kind": "fixed"
        },
        "fancy": {"x": 1}
      }
    },
    {
      "id": "enemy",
      "parent": "root",
      "components": {
        "body": {"target": "player"}
      }
    }
  ]
}

"""

@Suite struct SceneFileTests {
    @Test func canonicalFileRoundTripsByteForByte() throws {
        let r = try sceneRegistry()
        let scene = try SceneFile.read(Array(canonicalScene.utf8))
        let out = String(decoding: scene.write(registry: r), as: UTF8.self)
        #expect(out == canonicalScene.trimmingCharacters(in: .newlines) + "\n")
        #expect(try SceneFile.read(Array(out.utf8)) == scene)
    }

    @Test func nonCanonicalInputIsNormalizedAndLosesNothing() throws {
        let r = try sceneRegistry()
        let messy = """
        {"version":1,"kind":"scene","entities":[{"components":{"rigid":{"tags":0,"mass":1.0,"kind":"dynamic","zzz":[1,2,3],"target":null},
        "transform":{"scale":[1.0,1],"rotation":1e0,"position":[0.0,-0]}, "mystery":{"a":1}},"parent":null,"id":"a","x-extra":{"keep":true}}],
        "future-key":[1,2]}
        """
        let scene = try SceneFile.read(Array(messy.utf8))
        let out = String(decoding: scene.write(registry: r), as: UTF8.self)
        #expect(out == """
        {
          "kind": "scene",
          "version": 1,
          "future-key": [1, 2],
          "entities": [
            {
              "id": "a",
              "x-extra": {"keep": true},
              "components": {
                "body": {
                  "zzz": [1, 2, 3]
                },
                "transform": {"rotation": 1},
                "mystery": {"a": 1}
              }
            }
          ]
        }

        """.trimmingCharacters(in: .newlines) + "\n")
        // Idempotent
        #expect(try SceneFile.read(Array(out.utf8)).write(registry: r) == Array(out.utf8))
    }

    @Test func changingOneFieldTouchesOneLine() throws {
        let r = try sceneRegistry()
        var scene = try SceneFile.read(Array(canonicalScene.utf8))
        let before = String(decoding: scene.write(registry: r), as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        try scene.update("player") { e in
            guard case .object(var t)? = e.components["transform"] else { return }
            t["position"] = .array([.float(99), .float(-3)])
            e.components["transform"] = .object(t)
        }
        let after = String(decoding: scene.write(registry: r), as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(before.count == after.count)
        #expect(zip(before, after).filter { $0 != $1 }.count == 1)
    }

    @Test func siblingOrderAndPreOrderSurviveRoundTrip() throws {
        let r = try sceneRegistry()
        var s = SceneFile()
        for id in ["r", "c", "a", "b"] { try s.insert(EntityRecord(id: id, parent: id == "r" ? nil : "r")) }
        try s.insert(EntityRecord(id: "a1", parent: "a"), at: 3)
        #expect(s.entities.map(\.id) == ["r", "c", "a", "a1", "b"])
        let again = try SceneFile.read(s.write(registry: r))
        #expect(again.children(of: "r") == ["c", "a", "b"])
        #expect(again.subtree(of: "a") == ["a", "a1"])
    }

    @Test func mutationsKeepIndexAndPreOrder() throws {
        var s = try SceneFile.read(Array(canonicalScene.utf8))
        let rev = s.revision
        try s.move("enemy", toParent: "root", after: nil)           // becomes the first child
        #expect(s.children(of: "root") == ["enemy", "player"])
        #expect(s.entities.map(\.id) == ["root", "enemy", "player"])
        try s.move("player", toParent: "enemy", after: nil)
        #expect(s.subtree(of: "root") == ["root", "enemy", "player"] && s.entity("player")?.parent == "enemy")
        #expect(throws: SceneFile.EditError.cycle("root")) { try s.move("root", toParent: "player", after: nil) }
        try s.rename("enemy", to: "boss")
        #expect(s.entity("player")?.parent == "boss" && !s.contains("enemy"))
        let (removed, _) = try s.removeSubtree("boss")
        #expect(removed.map(\.id) == ["boss", "player"] && s.entities.map(\.id) == ["root"])
        #expect(s.revision > rev)
        #expect(throws: SceneFile.EditError.duplicateID("root")) { try s.insert(EntityRecord(id: "root")) }
        #expect(throws: SceneFile.EditError.unknownParent("zz")) { try s.insert(EntityRecord(id: "n", parent: "zz")) }
    }

    @Test func versionErrorsAndMigrations() throws {
        #expect(throws: SceneError.self) { try SceneFile.read(Array(#"{"kind":"scene","version":9}"#.utf8)) }
        do { _ = try SceneFile.read(Array(#"{"kind":"scene","version":9}"#.utf8)) } catch let e as SceneError { #expect(e.path == "$.version" && e.message.contains("version 9")) }

        var m = SceneMigrations()
        m.register(from: 1) { json in
            // v1 -> v2: renames "title" to "name"
            guard case .object(var o) = json else { return json }
            if let t = o["title"] { o["name"] = t; o["title"] = nil }
            return .object(o)
        }
        let s = try SceneFile.read(Array(#"{"kind":"scene","version":1,"title":"Old"}"#.utf8), migrations: m, currentVersion: 2)
        #expect(s.name == "Old" && s.version == 2)
        #expect(throws: SceneError.self) { try SceneFile.read(Array(#"{"kind":"scene","version":1}"#.utf8), currentVersion: 3) }   // no 1->2 migration
    }

    @Test func structuralErrorsCarryPaths() {
        func fail(_ text: String) -> SceneError? { do { _ = try SceneFile.read(Array(text.utf8)); return nil } catch let e as SceneError { return e } catch { return nil } }
        #expect(fail("[]")?.path == "$")
        #expect(fail(#"{"version":1}"#)?.path == "$.kind")
        #expect(fail(#"{"kind":"x","version":1}"#)?.path == "$.kind")
        #expect(fail(#"{"kind":"scene","version":"1"}"#)?.path == "$.version")
        #expect(fail(#"{"kind":"scene","version":1,"entities":[{"name":"x"}]}"#)?.path == "$.entities[0].id")
        #expect(fail(#"{"kind":"scene","version":1,"entities":[{"id":"a","components":{"t":3}}]}"#)?.path == "a/t")
        #expect(fail(#"{"kind":"scene","version":1,"entities":[{"id":"a","parent":5}]}"#)?.path == "a/parent")
        let e = fail("{\"kind\":\"scene\",\n \"version\":1,\n \"entities\": [1,]}")
        #expect(e?.line == 3)
    }

    @Test func limitsReject() {
        var tiny = SceneLimits(); tiny.maxBytes = 10
        #expect(throws: SceneError.self) { try SceneFile.read(Array(canonicalScene.utf8), limits: tiny) }
        var few = SceneLimits(); few.maxEntities = 2
        #expect(throws: SceneError.self) { try SceneFile.read(Array(canonicalScene.utf8), limits: few) }
        var shortID = SceneLimits(); shortID.maxIDLength = 3
        #expect(throws: SceneError.self) { try SceneFile.read(Array(canonicalScene.utf8), limits: shortID) }
        let deep = String(repeating: "[", count: 5000)
        #expect(throws: SceneError.self) { try SceneFile.read(Array(deep.utf8)) }
    }

    @Test func nonSceneKindsKeepTheirBody() throws {
        let r = try sceneRegistry()
        let text = #"{"kind":"resource","version":1,"data":{"a":[1,2]},"entities":[{"id":"x"}]}"#
        let s = try SceneFile.read(Array(text.utf8))
        #expect(s.entities.isEmpty && s.extra["data"] != nil)
        let again = try SceneFile.read(s.write(registry: r))
        #expect(again == s)
    }
}

@Suite struct ValidatorTests {
    func validate(_ text: String, strict: Bool = false) throws -> [Diagnostic] {
        SceneValidator(registry: try sceneRegistry(), strict: strict).validate(try SceneFile.read(Array(text.utf8)))
    }

    @Test func canonicalSceneIsClean() throws {
        let d = try validate(canonicalScene)
        #expect(d.filter { $0.severity >= .error }.isEmpty)
        #expect(d.contains { $0.path == "player/fancy" && $0.severity == .warning })   // unknown: warning
        #expect(try validate(canonicalScene, strict: true).contains { $0.path == "player/fancy" && $0.severity == .error })
    }

    @Test func reportsEveryProblemAtOnceWithStablePaths() throws {
        let d = try validate("""
        {"kind":"scene","version":1,"uid":"bad","dependencies":[{"path":"../x.png"}],"entities":[
          {"id":"a","parent":"b"},
          {"id":"b","parent":"a"},
          {"id":"c","parent":"zz"},
          {"id":"c"},
          {"id":"d","components":{"body":{"mass":500,"kind":"nope","target":"ghost","art":{"path":"/abs"}},"transform":{"position":[1]},"transform2":{}}},
          {"id":"e","name":"N"},{"id":"f","name":"N"}
        ]}
        """)
        let paths = Set(d.map { "\($0.severity.rawValue) \($0.path)" })
        for expected in ["error $.uid", "error $.dependencies[0]", "error a", "error c", "error d/body/kind", "error d/body/target",
                         "error d/body/art", "error d/transform/position", "warning d/body/mass", "warning d/transform2", "warning f"] {
            #expect(paths.contains(expected), "missing \(expected); got \(paths.sorted())")
        }
        #expect(d.contains { $0.message.contains("cycle") })
        #expect(d.contains { $0.message.contains("after its child") })
        #expect(d.contains { $0.message.contains("duplicate") })
    }

    @Test func aliasIsReportedAsInfoAndRewritten() throws {
        let text = #"{"kind":"scene","version":1,"entities":[{"id":"a","components":{"rigid":{"mass":3}}}]}"#
        #expect(try validate(text).contains { $0.severity == .info && $0.path == "a/rigid" })
        let r = try sceneRegistry()
        #expect(String(decoding: try SceneFile.read(Array(text.utf8)).write(registry: r), as: UTF8.self).contains("\"body\""))
    }
}

/// Fuzzing: no input may crash the process; the result is either an error or a valid scene.
@Suite struct FuzzTests {
    struct RNG { var s: UInt64; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }

    @Test func mutatedFilesNeverCrash() throws {
        let r = try sceneRegistry()
        let base = Array(canonicalScene.utf8)
        var rng = RNG(s: 0x9E37_79B9_7F4A_7C15)
        var ok = 0, failed = 0
        for _ in 0..<3000 {
            var b = base
            for _ in 0..<(1 + Int(rng.next() % 6)) {
                switch rng.next() % 4 {
                case 0: b[Int(rng.next() % UInt64(b.count))] = UInt8(truncatingIfNeeded: rng.next())
                case 1: b.remove(at: Int(rng.next() % UInt64(b.count)))
                case 2: b.insert(UInt8(truncatingIfNeeded: rng.next()), at: Int(rng.next() % UInt64(b.count)))
                default: b = Array(b.prefix(Int(rng.next() % UInt64(b.count))))
                }
                if b.isEmpty { b = [0] }
            }
            do {
                let s = try SceneFile.read(b)
                _ = SceneValidator(registry: r).validate(s)
                let out = s.write(registry: r)
                #expect((try? SceneFile.read(out)) != nil, "whatever Forge writes it can read")
                ok += 1
            } catch is SceneError { failed += 1 }
        }
        print("fuzz: \(ok) valid, \(failed) rejected")
        #expect(failed > 0 && ok > 0)
    }

    @Test func randomBytesAndHugeNumbers() {
        var rng = RNG(s: 42)
        for _ in 0..<500 {
            let b = (0..<Int(rng.next() % 200)).map { _ in UInt8(truncatingIfNeeded: rng.next()) }
            _ = try? SceneFile.read(b)
        }
        #expect((try? SceneFile.read(Array(#"{"kind":"scene","version":99999999999999999999}"#.utf8))) == nil)
        let outOfRange = #"{"kind":"scene","version":1,"entities":[{"id":"a","components":{"transform":{"position":[1e999,0]}}}]}"#
        #expect((try? SceneFile.read(Array(outOfRange.utf8))) == nil, "outside the Double range: the reader rejects it")
    }
}
