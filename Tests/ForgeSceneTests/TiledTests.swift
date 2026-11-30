// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
@testable import ForgeScene

private func adler32(_ d: Data) -> UInt32 {
    var a: UInt32 = 1, b: UInt32 = 0
    for x in d { a = (a + UInt32(x)) % 65521; b = (b + a) % 65521 }
    return b << 16 | a
}

/// zlib = 78 9C header + raw deflate + Adler-32 (what Tiled writes with `compression: zlib`).
private func zlib(_ raw: Data) -> Data {
    let deflated = (try? (raw as NSData).compressed(using: .zlib) as Data) ?? Data()
    let ad = adler32(raw)
    return Data([0x78, 0x9C]) + deflated + Data([UInt8(ad >> 24), UInt8(ad >> 16 & 255), UInt8(ad >> 8 & 255), UInt8(ad & 255)])
}

private func le(_ v: [UInt32]) -> Data { Data(v.flatMap { [UInt8($0 & 255), UInt8($0 >> 8 & 255), UInt8($0 >> 16 & 255), UInt8($0 >> 24 & 255)] }) }

private let sets = """
[{"firstgid":1,"name":"terrain","image":"art/terrain.png","columns":2,"tilewidth":16,"tileheight":16,"tilecount":4,"spacing":1,"margin":2},
 {"firstgid":5,"name":"deco","image":"art/deco.png","columns":4,"tilewidth":16,"tileheight":16,"tilecount":4}]
"""

private func map(layers: String, tilesets: String = sets, orientation: String = "orthogonal", extra: String = "") -> [UInt8] {
    Array("""
    {"type":"map","orientation":"\(orientation)","width":4,"height":2,"tilewidth":16,"tileheight":16,"tilesets":\(tilesets),"layers":\(layers)\(extra)}
    """.utf8)
}

private let hBit: UInt32 = 0x8000_0000, dBit: UInt32 = 0x2000_0000

@Suite struct TiledImporterTests {
    private func convert(_ b: [UInt8]) throws -> TiledImporter.Result { try TiledImporter.convert(b, name: "stage1") }
    private func tilemap(_ e: EntityRecord?) -> JSONObject? { if case .object(let o)? = e?.components["tilemap"] { o } else { nil } }
    private func str(_ o: JSONObject?, _ k: String) -> String? { if case .string(let s)? = o?[k] { s } else { nil } }

    @Test func tileLayerSplitsPerTilesetAndKeepsFlipFlags() throws {
        let cells = [1, 2, 0, 5, 3, 0, 6 | hBit, 4 | dBit | hBit].map(String.init).joined(separator: ",")
        let r = try convert(map(layers: #"[{"type":"tilelayer","name":"Café","width":4,"height":2,"data":[\#(cells)]}]"#))
        #expect(r.diagnostics.filter { $0.severity >= .error }.isEmpty, "\(r.diagnostics)")
        let a = try #require(r.scene.entities.first { $0.name == "Café (terrain)" }), b = try #require(r.scene.entities.first { $0.name == "Café (deco)" })
        let ta = tilemap(a), tb = tilemap(b)
        #expect(str(ta, "data") == "0,1,,\n2,,,3ht", "gids 1–4 → tiles 0–3 of the 1st tileset; D+H become transpose+flip")
        #expect(str(tb, "data") == ",,,0\n,,1h,", "gids 5–8 → tiles 0–3 of the 2nd tileset")
        #expect(AssetRef(json: ta?["tileset"] ?? .null)?.path == "art/terrain.png" && ta?["columns"] == .int(2) && ta?["spacing"] == .int(1) && ta?["margin"] == .int(2))
        #expect(tb?["columns"] == .int(4) && tb?["spacing"] == nil)
        #expect(ta?["z"] == .int(1) && r.scene.entity("camera") != nil, "camera and layer z")
        #expect(SceneValidator(registry: .standard()).validate(r.scene).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func base64AndZlibDataDecodeToTheSameGrid() throws {
        let gids: [UInt32] = [1, 2, 0, 0, 3, 4, 0, 1 | hBit]
        let plain = try convert(map(layers: #"[{"type":"tilelayer","name":"a","width":4,"height":2,"encoding":"base64","data":"\#(le(gids).base64EncodedString())"}]"#))
        let packed = try convert(map(layers: #"[{"type":"tilelayer","name":"a","width":4,"height":2,"encoding":"base64","compression":"zlib","data":"\#(zlib(le(gids)).base64EncodedString())"}]"#))
        let csv = try #require(str(tilemap(plain.scene.entities.first { $0.components["tilemap"] != nil }), "data"))
        #expect(csv == "0,1,,\n2,3,,0h")
        #expect(str(tilemap(packed.scene.entities.first { $0.components["tilemap"] != nil }), "data") == csv, "zlib yields the same grid")
        let bad = try convert(map(layers: #"[{"type":"tilelayer","name":"a","width":4,"height":2,"encoding":"base64","compression":"zstd","data":"AAAA"}]"#))
        #expect(bad.diagnostics.contains { $0.severity == .error && $0.message.contains("zstd") } && bad.scene.entities.filter { $0.components["tilemap"] != nil }.isEmpty)
    }

    @Test func objectLayersBecomeEntitiesWithCollidersAndProperties() throws {
        let objects = """
        [{"type":"objectgroup","name":"Objects","objects":[
          {"id":1,"name":"wall","x":32,"y":16,"width":64,"height":16,"rotation":90,"properties":[{"name":"damage","type":"int","value":5}]},
          {"id":2,"name":"trigger","x":10,"y":10,"width":20,"height":20,"ellipse":true},
          {"id":3,"name":"item","x":5,"y":5,"width":16,"height":16,"gid":3},
          {"id":4,"name":"route","x":0,"y":0,"polyline":[{"x":0,"y":0},{"x":4,"y":4}]},
          {"id":5,"x":1,"y":2}]}]
        """
        let r = try convert(map(layers: objects, extra: #","properties":[{"name":"music","type":"string","value":"theme.mp3"}]"#))
        let s = r.scene
        let wall = try #require(s.entities.first { $0.name == "wall" })
        guard case .object(let tr)? = wall.components["transform"], case .array(let pos)? = tr["position"], case .number(let rot)? = tr["rotation"] else { Issue.record("transform"); return }
        #expect(pos == [.float(32), .float(16)] && abs((rot.float ?? 0) - .pi / 2) < 1e-5, "clockwise degrees → radians")
        guard case .object(let col)? = wall.components["collider"] else { Issue.record("collider"); return }
        #expect(col["offset"] == .array([.float(32), .float(8)]), "the Tiled corner becomes the collider center")
        #expect(wall.extra["tiled"] == .object(JSONObject([("damage", .int(5))])) && s.extra["tiled"] == .object(JSONObject([("music", .string("theme.mp3"))])))
        guard case .object(let circle)? = s.entities.first(where: { $0.name == "trigger" })?.components["collider"] else { Issue.record("ellipse"); return }
        #expect(circle["shape"] == .string("circle") && circle["radius"] == .float(10))
        #expect(s.entities.first { $0.name == "item" }?.components["collider"] == nil && s.entities.first { $0.name == "route" } != nil)
        #expect(s.entities.first { $0.name == "object5" } != nil, "an unnamed object gets a name")
        #expect(r.diagnostics.filter { $0.severity == .warning }.count == 2, "tile object and polyline both warn: \(r.diagnostics)")
        #expect(s.children(of: "objects").count == 5 && SceneValidator(registry: .standard()).validate(s).filter { $0.severity >= .error }.isEmpty)
    }

    @Test func isometricHexagonalGroupsAndOrphans() throws {
        let layer = """
        [{"type":"tilelayer","name":"t","width":4,"height":2,"data":[1,0,0,99,0,0,0,0]},
         {"type":"group","name":"g","layers":[{"type":"tilelayer","name":"u","width":4,"height":2,"data":[2,0,0,0,0,0,0,0]}]},
         {"type":"imagelayer","name":"background"}]
        """
        let iso = try convert(map(layers: layer, orientation: "isometric"))
        let tm = iso.scene.entities.filter { $0.components["tilemap"] != nil }
        #expect(tm.count == 2 && tm.allSatisfy { str(tilemap($0), "shape") == "isometric" })
        for needle in ["isometric map", "no tileset", "imagelayer"] { #expect(iso.diagnostics.contains { $0.message.contains(needle) }, "\(needle)") }
        let secondZ: JSONValue? = tm[1].components["tilemap"].flatMap { v in if case .object(let o) = v { o["z"] } else { nil } }
        #expect(secondZ == .int(2), "layers inside a group keep their order")
        let hex = try convert(map(layers: layer, orientation: "hexagonal", extra: #","staggeraxis":"x""#))
        #expect(hex.scene.entities.contains { str(tilemap($0), "shape") == "hexagonalFlat" })
    }

    @Test func rejectsWhatIsNotAMapAndSurvivesGarbage() throws {
        #expect(throws: TiledImporter.ImportError.self) { try TiledImporter.convert(Array("garbage".utf8)) }
        #expect(throws: TiledImporter.ImportError.self) { try TiledImporter.convert(Array(#"{"type":"tileset"}"#.utf8)) }
        #expect(throws: TiledImporter.ImportError.self) { try TiledImporter.convert(Array(#"{"type":"map"}"#.utf8)) }
        // Absurd dimensions and truncated data become a layer error, not a crash
        let huge = try convert(map(layers: #"[{"type":"tilelayer","name":"x","width":100000,"height":100000,"data":[]}]"#))
        #expect(huge.diagnostics.contains { $0.severity == .error })
        let short = try convert(map(layers: #"[{"type":"tilelayer","name":"x","width":4,"height":2,"data":[1,2]}]"#))
        #expect(short.diagnostics.contains { $0.message.contains("expected 8") })
        var seed: UInt64 = 9
        let base = map(layers: #"[{"type":"tilelayer","name":"a","width":4,"height":2,"data":[1,2,3,4,5,6,7,8]}]"#)
        for _ in 0..<500 {
            var b = base
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            b[Int(seed % UInt64(b.count))] = UInt8(truncatingIfNeeded: seed >> 8)
            _ = try? TiledImporter.convert(b)
        }
    }

    @Test func externalTilesetsNeedALoader() throws {
        let ext = #"[{"firstgid":1,"source":"terrain.tsj"}]"#
        let layers = #"[{"type":"tilelayer","name":"a","width":4,"height":2,"data":[1,0,0,0,0,0,0,0]}]"#
        let without = try convert(map(layers: layers, tilesets: ext))
        #expect(without.diagnostics.contains { $0.message.contains("terrain.tsj") })
        let loaded = try TiledImporter.convert(map(layers: layers, tilesets: ext), name: "x") { _ in
            Array(#"{"name":"terrain","image":"t.png","columns":2,"tilewidth":16,"tileheight":16,"tilecount":4}"#.utf8)
        }
        #expect(loaded.scene.entities.contains { tilemap($0) != nil } && loaded.diagnostics.filter { $0.severity >= .warning }.isEmpty)
    }
}
