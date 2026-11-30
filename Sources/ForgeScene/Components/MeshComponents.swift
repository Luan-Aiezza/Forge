// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// A textured triangle mesh (`MeshInstance2D`). `vertices` has one vertex per line as `x y u v` (`u`, `v` in 0...1 over the texture);
/// `indices` lists triangles as integers (any whitespace; three per triangle). Without indices, vertices are consecutive triples.
/// Without a texture the mesh is a solid `tint`.
@Component("mesh2d")
public struct Mesh2D: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    @Prop(multiline: true) public var vertices: String = "-32 -32 0 0\n32 -32 1 0\n32 32 1 1\n-32 32 0 1"
    @Prop(multiline: true) public var indices: String = "0 1 2\n0 2 3"
    @Prop(animatable: true) public var tint: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Many copies of one sprite in a single entity (`MultiMeshInstance2D`): `instances` has one line per copy as
/// `x y [rotation [scaleX scaleY [r g b a]]]` (position relative to the entity, rotation in radians, tint 0...1). Cheap for particles, grass,
/// bullets: the copies are drawn in the same batch.
@Component("multiSprite")
public struct MultiSprite: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    @Prop(min: 0) public var size: SIMD2<Float> = SIMD2(16, 16)
    @Prop(multiline: true) public var instances: String = "0 0\n24 0\n48 0"
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Parsed form of `Mesh2D` / `MultiSprite` text data.
public enum MeshData {
    public struct Vertex: Equatable, Sendable { public var position: SIMD2<Float>; public var uv: SIMD2<Float> }
    public struct Copy: Equatable, Sendable { public var position: SIMD2<Float>; public var rotation: Float; public var scale: SIMD2<Float>; public var color: SIMD4<Float> }

    public static let maxVertices = 100_000
    public static let maxCopies = 100_000

    private static func numbers(_ line: Substring) -> [Float]? {
        var out: [Float] = []
        for part in line.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" || $0 == "\r" }) {
            guard let v = Float(part), v.isFinite else { return nil }
            out.append(v)
        }
        return out
    }

    /// Triangles as vertex triples. `nil` if the text is malformed, an index is out of range or the limits are exceeded.
    public static func triangles(vertices: String, indices: String) -> [[Vertex]]? {
        var verts: [Vertex] = []
        for line in vertices.split(separator: "\n") {
            guard let n = numbers(line) else { return nil }
            if n.isEmpty { continue }
            guard n.count == 4 else { return nil }
            verts.append(Vertex(position: SIMD2(n[0], n[1]), uv: SIMD2(n[2], n[3])))
            if verts.count > maxVertices { return nil }
        }
        var idx: [Int] = []
        let words = indices.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "," || $0 == "\t" || $0 == "\r" })
        if words.isEmpty { idx = Array(0..<(verts.count / 3 * 3)) } else {
            for w in words {
                guard let i = Int(w), i >= 0, i < verts.count else { return nil }
                idx.append(i)
            }
        }
        guard idx.count % 3 == 0 else { return nil }
        return stride(from: 0, to: idx.count, by: 3).map { [verts[idx[$0]], verts[idx[$0 + 1]], verts[idx[$0 + 2]]] }
    }

    /// Copies of a `MultiSprite`. `nil` if a line is malformed or there are too many.
    public static func copies(_ text: String) -> [Copy]? {
        var out: [Copy] = []
        for line in text.split(separator: "\n") {
            guard let n = numbers(line) else { return nil }
            if n.isEmpty { continue }
            guard n.count == 2 || n.count == 3 || n.count == 5 || n.count == 9 else { return nil }
            out.append(Copy(position: SIMD2(n[0], n[1]), rotation: n.count > 2 ? n[2] : 0,
                            scale: n.count > 4 ? SIMD2(n[3], n[4]) : SIMD2(1, 1), color: n.count > 8 ? SIMD4(n[5], n[6], n[7], n[8]) : .one))
            if out.count > maxCopies { return nil }
        }
        return out
    }
}
