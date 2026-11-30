// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeCore
import ForgeMath
@testable import ForgeScene

@Suite struct BBCodeAndSkeletonTests {
    @Test func parsesColorsUnderlineAndBreaks() {
        let runs = BBCode.parse("a [color=#ff0000]b[/color][u]c[/u]\nd[br]e")
        #expect(runs.map(\.text) == ["a ", "b", "c", "d", "e"])
        #expect(runs[1].color == SIMD4(1, 0, 0, 1) && runs[0].color == nil && runs[2].underline && !runs[1].underline)
        #expect(runs[3].newLine && runs[4].newLine && !runs[0].newLine)
    }

    @Test func boldAndItalicRuns() {
        let runs = BBCode.parse("a[b]b[i]c[/i][/b]d")
        #expect(runs.map(\.text) == ["a", "b", "c", "d"])
        #expect(runs.map(\.bold) == [false, true, true, false] && runs.map(\.italic) == [false, false, true, false])
    }

    @Test func nestedColorsNamesShortHexAndMalformedTagsAreSafe() {
        let runs = BBCode.parse("[color=red]x[color=#0f0]y[/color]z[/color]w[/color] [zz]q[/zz] [color=nope]r [")
        #expect(runs.map(\.text) == ["x", "y", "z", "w", " [zz]q[/zz] [color=nope]r ["], "unknown tags become text")
        #expect(runs[0].color == BBCode.color("red") && runs[1].color == SIMD4(0, 1, 0, 1) && runs[2].color == BBCode.color("red") && runs[3].color == nil)
        #expect(BBCode.color("#ff000080")?.w ?? 0 > 0.49 && BBCode.color("zzz") == nil && BBCode.color("#12") == nil)
    }

    @Test func skeletonRecordsAndRestoresTheRestPose() throws {
        var w = World()
        let skel = w.spawn(Transform(), Skeleton2D())
        let hip = w.spawn(Transform(rotation: 0.1), Bone2D()); w.setParent(hip, to: skel)
        let knee = w.spawn(Transform(rotation: -0.3), Bone2D()); w.setParent(knee, to: hip)
        let other = w.spawn(Transform()); w.setParent(other, to: skel)   // not a bone
        #expect(SkeletonSystem.bones(of: skel, in: &w) == [hip, knee])
        SkeletonSystem.recordRestPose(&w, skeleton: skel)
        w.insert(Transform(rotation: 1.5), to: hip); w.insert(Transform(rotation: 2), to: knee)
        SkeletonSystem.resetPose(&w, skeleton: skel)
        #expect(w.get(Transform.self, for: hip)?.rotation == 0.1 && w.get(Transform.self, for: knee)?.rotation == -0.3)
        #expect(w.get(Transform.self, for: other)?.rotation == 0, "a non-bone does not change")
    }
}

@Suite struct MeshDataTests {
    @Test func parsesTrianglesAndCopies() throws {
        let tris = try #require(MeshData.triangles(vertices: "0 0 0 0\n10 0 1 0\n10 10 1 1\n0 10 0 1", indices: "0 1 2\n0 2 3"))
        #expect(tris.count == 2 && tris[1].map(\.position) == [SIMD2(0, 0), SIMD2(10, 10), SIMD2(0, 10)] && tris[0][1].uv == SIMD2(1, 0))
        #expect(MeshData.triangles(vertices: "0 0 0 0\n1 0 1 0\n1 1 1 1\n5 5 0 0", indices: "")?.count == 1, "no indices: consecutive triples")
        #expect(MeshData.triangles(vertices: "0 0 0 0", indices: "0 1 2") == nil, "index out of range")
        #expect(MeshData.triangles(vertices: "0 0 0", indices: "") == nil, "needs x y u v")
        #expect(MeshData.triangles(vertices: "0 0 0 0\n1 0 1 0\n1 1 1 1", indices: "0 1") == nil, "not a multiple of three")
        let copies = try #require(MeshData.copies("1 2\n3 4 0.5\n5 6 0 2 3\n7 8 0 1 1 1 0 0 0.5"))
        #expect(copies.count == 4 && copies[1].rotation == 0.5 && copies[2].scale == SIMD2(2, 3) && copies[3].color == SIMD4(1, 0, 0, 0.5))
        #expect(MeshData.copies("1") == nil && MeshData.copies("a b") == nil && MeshData.copies("")?.isEmpty == true)
    }
}
