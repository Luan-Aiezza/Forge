// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
@testable import ForgeScene

private let arrayFormat = """
{"frames":[
 {"filename":"a 0","frame":{"x":0,"y":0,"w":16,"h":16},"rotated":false,"trimmed":false,"duration":100},
 {"filename":"a 1","frame":{"x":16,"y":0,"w":16,"h":16},"rotated":false,"trimmed":true,"duration":200},
 {"filename":"a 2","frame":{"x":32,"y":0,"w":16,"h":16},"rotated":false,"trimmed":false,"duration":50},
 {"filename":"a 3","frame":{"x":48,"y":0,"w":16,"h":16},"rotated":false,"trimmed":false,"duration":50}],
 "meta":{"image":"hero.png","size":{"w":64,"h":16},"frameTags":[
   {"name":"idle","from":0,"to":1,"direction":"forward"},
   {"name":"run","from":0,"to":3,"direction":"pingpong"},
   {"name":"back","from":1,"to":3,"direction":"reverse"},
   {"name":"bad","from":2,"to":9,"direction":"forward"}]}}
"""

@Suite struct AsepriteImporterTests {
    @Test func arrayFormatFramesTagsAndDurations() throws {
        let r = try AsepriteImporter.convert(Array(arrayFormat.utf8))
        let f = r.frames
        #expect(f.image == "hero.png" && f.frames.count == 4)
        #expect(f.frames[1] == .init(region: SIMD4(16, 0, 16, 16), duration: 0.2))
        #expect(f.animations.map(\.name) == ["idle", "run", "back"], "a tag outside the frame range is ignored")
        #expect(f.animation(named: "run")?.direction == .pingpong && f.animation(named: "back")?.direction == .reverse)
        #expect(r.diagnostics.filter { $0.severity == .warning }.count == 2, "trimmed and invalid tag both warn: \(r.diagnostics)")
    }

    @Test func hashFormatAndNoTagsGivesDefault() throws {
        let hash = #"{"frames":{"x 0":{"frame":{"x":0,"y":0,"w":8,"h":8},"duration":80},"x 1":{"frame":{"x":8,"y":0,"w":8,"h":8},"duration":80}},"meta":{"image":"x.png"}}"#
        let r = try AsepriteImporter.convert(Array(hash.utf8))
        #expect(r.frames.frames.count == 2 && r.frames.animations.map(\.name) == ["default"] && r.frames.animation(named: "default")?.to == 1)
        #expect(r.frames.frames[0].duration == 0.08)
    }

    @Test func rejectsRotatedBadFramesAndGarbage() {
        #expect(throws: SceneError.self) { try AsepriteImporter.convert(Array("garbage".utf8)) }
        #expect(throws: SceneError.self) { try AsepriteImporter.convert(Array(#"{"frames":[]}"#.utf8)) }
        #expect(throws: SceneError.self) { try AsepriteImporter.convert(Array(#"{"frames":[{"frame":{"x":0,"y":0,"w":0,"h":4}}],"meta":{}}"#.utf8)) }
        #expect(throws: SceneError.self) { try AsepriteImporter.convert(Array(#"{"frames":[{"frame":{"x":0,"y":0,"w":4,"h":4},"rotated":true}],"meta":{}}"#.utf8)) }
    }
}

@Suite struct SpriteFramesTests {
    private func frames() throws -> SpriteFrames { try AsepriteImporter.convert(Array(arrayFormat.utf8)).frames }

    @Test func sequencesForwardReversePingpong() throws {
        let f = try frames()
        #expect(f.sequence(of: f.animation(named: "idle")!) == [0, 1])
        #expect(f.sequence(of: f.animation(named: "back")!) == [3, 2, 1])
        #expect(f.sequence(of: f.animation(named: "run")!) == [0, 1, 2, 3, 2, 1], "ping-pong without repeating the end frames")
        #expect(f.sequence(of: .init(from: 0, to: 99)) == [0, 1, 2, 3], "clamped to the frames that exist")
        #expect(SpriteFrames().sequence(of: .init(from: 0, to: 1)).isEmpty)
    }

    @Test func fileRoundTripAndValidation() throws {
        let f = try frames()
        let again = try SpriteFrames.read(f.write())
        #expect(again == f)
        #expect(String(decoding: f.write(), as: UTF8.self).contains("\"type\": \"spriteFrames\""))
        for bad in [#"{"kind":"scene","version":1}"#, #"{"kind":"resource","version":1,"type":"spriteFrames","data":{"frames":[{"region":[0,0,0,4]}]}}"#,
                    #"{"kind":"resource","version":1,"type":"spriteFrames","data":{"frames":[{"region":[0,0,4,4]}],"animations":{"a":{"from":0,"to":5}}}}"#] {
            #expect(throws: SceneError.self) { try SpriteFrames.read(Array(bad.utf8)) }
        }
    }
}
