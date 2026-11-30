// Copyright © 2026 Luan Aiezza.

import Compression
import Foundation
import ForgeJSON

/// Imports Tiled maps (`.tmj`, JSON) into a Forge scene. Tile layers become entities with `tilemap` (one per
/// tileset used in the layer); object layers become entities with `transform` (plus `collider` for rectangles and ellipses);
/// Tiled properties are stored in `extra.tiled`. Tiled flip/transpose flags become `h`/`v`/`t`.
///
/// Supported: orthogonal (complete); isometric and hexagonal map to the matching `shape`, but the map position has not
/// been validated against Tiled (a warning is reported). Data as an array, or base64 uncompressed or zlib. Infinite layers
/// (chunks), image layers and nested groups: a warning is reported and they are ignored.
public enum TiledImporter {
    public struct Result {
        public var scene: SceneFile
        public var diagnostics: [Diagnostic]
    }

    public enum ImportError: Error, Equatable, CustomStringConvertible {
        case notAMap(String), invalid(String)
        public var description: String { switch self { case .notAMap(let m), .invalid(let m): m } }
    }

    static let flipH: UInt32 = 0x8000_0000, flipV: UInt32 = 0x4000_0000, flipD: UInt32 = 0x2000_0000, hexRot: UInt32 = 0x1000_0000
    static let maxCells = TilemapGrid.maxCells

    private struct TileSetInfo { var firstGID: Int; var image: String?; var columns: Int; var tileW: Int; var tileH: Int; var spacing: Int; var margin: Int; var count: Int; var name: String }

    // swiftlint:disable:next function_body_length
    public static func convert(_ bytes: [UInt8], name: String? = nil, loadTileset: ((String) -> [UInt8]?)? = nil) throws -> Result {
        let json: JSONValue
        do { json = try JSONParser.parse(bytes) } catch let e as JSONError { throw ImportError.notAMap("invalid JSON: \(e)") }
        guard case .object(let map) = json, case .string("map")? = map["type"] else { throw ImportError.notAMap("expected a Tiled map (\"type\": \"map\")") }
        func int(_ o: JSONObject, _ k: String) -> Int? { if case .number(let n)? = o[k], let i = n.int64 { Int(i) } else { nil } }
        func dbl(_ o: JSONObject, _ k: String) -> Double? { if case .number(let n)? = o[k] { n.double } else { nil } }
        guard let tw = int(map, "tilewidth"), let th = int(map, "tileheight"), tw > 0, th > 0 else { throw ImportError.invalid("missing tilewidth/tileheight") }
        var diags: [Diagnostic] = []
        var shape = "square"
        if case .string(let o)? = map["orientation"] {
            switch o {
            case "orthogonal": break
            case "isometric": shape = "isometric"; diags.append(.init(.warning, "$", "isometric map: shape converted, but the map position has not been validated against Tiled"))
            case "hexagonal":
                shape = (map["staggeraxis"] == .string("x")) ? "hexagonalFlat" : "hexagonalPointy"
                diags.append(.init(.warning, "$", "hexagonal map: shape converted, but the map position has not been validated against Tiled"))
            default: diags.append(.init(.warning, "$", "orientation \"\(o)\" not supported: treated as orthogonal"))
            }
        }

        // Tilesets (embedded ones; external `source` tilesets only with `loadTileset`)
        var sets: [TileSetInfo] = []
        if case .array(let list)? = map["tilesets"] {
            for (i, item) in list.enumerated() {
                guard case .object(var ts) = item, let first = int(ts, "firstgid") else { continue }
                if case .string(let src)? = ts["source"] {
                    guard let data = loadTileset?(src), case .object(let ext)? = try? JSONParser.parse(data) else {
                        diags.append(.init(.warning, "$.tilesets[\(i)]", "external tileset \"\(src)\" could not be read: its cells are left empty")); continue
                    }
                    ts = ext; ts["firstgid"] = .int(Int64(first))
                }
                guard case .string(let img)? = ts["image"] else {
                    diags.append(.init(.warning, "$.tilesets[\(i)]", "image-collection tilesets are not supported")); continue
                }
                sets.append(TileSetInfo(firstGID: first, image: img, columns: max(1, int(ts, "columns") ?? 1), tileW: int(ts, "tilewidth") ?? tw,
                                        tileH: int(ts, "tileheight") ?? th, spacing: int(ts, "spacing") ?? 0, margin: int(ts, "margin") ?? 0,
                                        count: int(ts, "tilecount") ?? Int.max, name: (ts["name"].flatMap { if case .string(let s) = $0 { s } else { nil } }) ?? "tileset"))
            }
        }
        sets.sort { $0.firstGID < $1.firstGID }

        var scene = SceneFile(kind: "scene", name: name)
        var used: Set<String> = []
        func uniqueID(_ base: String) -> String {
            var s = base.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }.map(String.init).joined()
            if s.isEmpty || s.allSatisfy({ $0 == "_" }) { s = "layer" }
            var id = s, n = 2
            while used.contains(id) { id = "\(s)_\(n)"; n += 1 }
            used.insert(id); return id
        }
        let camera = EntityRecord(id: "camera", name: "Camera", components: JSONObject([("camera", .object(JSONObject([("current", .bool(true))])))]))
        used.insert("camera")
        try? scene.insert(camera)
        if let w = int(map, "width"), let h = int(map, "height") {
            scene.extra["scene"] = .object(JSONObject([("size", .array([.int(Int64(w * tw)), .int(Int64(h * th))]))]))
        }

        func layers(_ array: [JSONValue], prefix: String, z: inout Int) {
            for (i, item) in array.enumerated() {
                guard case .object(let l) = item, case .string(let type)? = l["type"] else { continue }
                let lname: String = { if case .string(let s)? = l["name"] { s } else { "layer\(i)" } }()
                let path = "\(prefix)[\(i)] \"\(lname)\""
                if case .bool(false)? = l["visible"] { diags.append(.init(.info, path, "layer hidden in Tiled: imported anyway")) }
                switch type {
                case "tilelayer":
                    z += 1
                    tileLayer(l, name: lname, path: path, z: z)
                case "objectgroup":
                    z += 1
                    objectLayer(l, name: lname, path: path, z: z)
                case "group":
                    if case .array(let inner)? = l["layers"] { layers(inner, prefix: path + "/", z: &z) }
                default: diags.append(.init(.warning, path, "layer \"\(type)\" not supported: ignored"))
                }
            }
        }

        func tileLayer(_ l: JSONObject, name: String, path: String, z: Int) {
            guard let w = int(l, "width"), let h = int(l, "height"), w > 0, h > 0, w * h <= maxCells else {
                diags.append(.init(.error, path, "layer without valid dimensions (or too large): ignored")); return
            }
            if l["chunks"] != nil { diags.append(.init(.warning, path, "infinite layers (chunks) are not supported: ignored")); return }
            guard let gids = decodeData(l["data"], count: w * h, path: path, diags: &diags, encoding: l["encoding"], compression: l["compression"]) else { return }
            // Group cells by tileset
            var grids: [Int: TilemapGrid] = [:]
            var orphan = 0
            for (idx, raw) in gids.enumerated() where raw != 0 {
                let gid = Int(raw & ~(flipH | flipV | flipD | hexRot))
                guard let si = sets.lastIndex(where: { $0.firstGID <= gid }), gid - sets[si].firstGID < sets[si].count else { orphan += 1; continue }
                var g = grids[si] ?? TilemapGrid()
                g[idx % w, idx / w] = .init(tile: gid - sets[si].firstGID, flipH: raw & flipH != 0, flipV: raw & flipV != 0, transpose: raw & flipD != 0)
                grids[si] = g
            }
            if orphan > 0 { diags.append(.init(.warning, path, "\(orphan) cell(s) with a gid that has no tileset: left empty")) }
            if grids.isEmpty { diags.append(.init(.info, path, "empty layer")) }
            let opacity = dbl(l, "opacity") ?? 1
            if opacity != 1 { diags.append(.init(.warning, path, "layer opacity \(opacity) is not applied")) }
            let ox = dbl(l, "offsetx") ?? 0, oy = dbl(l, "offsety") ?? 0
            for si in grids.keys.sorted() {
                var g = grids[si]!
                g[w - 1, h - 1] = g[w - 1, h - 1]   // pins the layer's real width and height
                let s = sets[si]
                var m = JSONObject()
                m["tileset"] = AssetRef(path: s.image ?? "").json
                if shape != "square" { m["shape"] = .string(shape) }
                m["tileSize"] = .array([.int(Int64(s.tileW)), .int(Int64(s.tileH))])
                m["columns"] = .int(Int64(s.columns))
                if s.spacing != 0 { m["spacing"] = .int(Int64(s.spacing)) }
                if s.margin != 0 { m["margin"] = .int(Int64(s.margin)) }
                m["data"] = .string(g.csv)
                if z != 0 { m["z"] = .int(Int64(z)) }
                let id = uniqueID(grids.count > 1 ? "\(name)_\(s.name)" : name)
                var rec = EntityRecord(id: id, name: grids.count > 1 ? "\(name) (\(s.name))" : name)
                rec.components["transform"] = .object(JSONObject([("position", .array([.float(Float(ox)), .float(Float(oy))]))]))
                rec.components["tilemap"] = .object(m)
                if let e = props(l["properties"]) { rec.extra["tiled"] = e }
                try? scene.insert(rec)
            }
        }

        func objectLayer(_ l: JSONObject, name: String, path: String, z: Int) {
            guard case .array(let objs)? = l["objects"] else { return }
            let parent = EntityRecord(id: uniqueID(name), name: name, components: JSONObject([("transform", .object(JSONObject()))]))
            let parentID = parent.id
            try? scene.insert(parent)
            for (i, item) in objs.enumerated() {
                guard case .object(let o) = item else { continue }
                let oname: String = { if case .string(let s)? = o["name"], !s.isEmpty { s } else { "object\(int(o, "id") ?? i)" } }()
                var rec = EntityRecord(id: uniqueID("\(name)_\(oname)"), name: oname, parent: parentID)
                var tr = JSONObject([("position", .array([.float(Float(dbl(o, "x") ?? 0)), .float(Float(dbl(o, "y") ?? 0))]))])
                if let r = dbl(o, "rotation"), r != 0 { tr["rotation"] = .float(Float(r * .pi / 180)) }   // clockwise degrees, like Forge
                rec.components["transform"] = .object(tr)
                let w = dbl(o, "width") ?? 0, h = dbl(o, "height") ?? 0
                if o["gid"] != nil {
                    diags.append(.init(.warning, "\(path)/\(oname)", "tile object (gid) becomes an empty entity: the tile image is not applied"))
                } else if o["polygon"] != nil || o["polyline"] != nil || o["text"] != nil || o["point"] == .bool(true) {
                    diags.append(.init(.warning, "\(path)/\(oname)", "polygon, polyline, text and point: only the position was imported"))
                } else if w > 0, h > 0 {
                    // Tiled stores the top-left corner; Forge colliders are centered
                    let ellipse = o["ellipse"] == .bool(true)
                    var c = JSONObject()
                    if ellipse && abs(w - h) < 1e-6 { c["shape"] = .string("circle"); c["radius"] = .float(Float(w / 2)) } else { c["size"] = .array([.float(Float(w)), .float(Float(h))]) }
                    if ellipse && abs(w - h) >= 1e-6 { diags.append(.init(.warning, "\(path)/\(oname)", "non-circular ellipse becomes a box")) }
                    c["offset"] = .array([.float(Float(w / 2)), .float(Float(h / 2))])
                    rec.components["collider"] = .object(c)
                }
                if let e = props(o["properties"]) { rec.extra["tiled"] = e }
                try? scene.insert(rec)
            }
        }

        var z = 0
        if case .array(let ls)? = map["layers"] { layers(ls, prefix: "$.layers", z: &z) }
        if let e = props(map["properties"]) { scene.extra["tiled"] = e }
        return Result(scene: scene, diagnostics: diags)
    }

    /// Tiled `properties` (a list of `{name, type, value}`) to a `{name: value}` object.
    static func props(_ v: JSONValue?) -> JSONValue? {
        guard case .array(let list)? = v, !list.isEmpty else { return nil }
        var o = JSONObject()
        for item in list { if case .object(let p) = item, case .string(let n)? = p["name"], let value = p["value"] { o[n] = value } }
        return o.count == 0 ? nil : .object(o)
    }

    // `data` as an array of gids or a base64 string (uncompressed or zlib).
    // swiftlint:disable:next function_parameter_count
    static func decodeData(_ v: JSONValue?, count: Int, path: String, diags: inout [Diagnostic], encoding: JSONValue?, compression: JSONValue?) -> [UInt32]? {
        switch v {
        case .array(let a)?:
            guard a.count == count else { diags.append(.init(.error, path, "data has \(a.count) values, expected \(count)")); return nil }
            var out: [UInt32] = []
            out.reserveCapacity(count)
            for x in a { guard case .number(let n) = x, let i = n.int64, i >= 0, i <= Int64(UInt32.max) else { diags.append(.init(.error, path, "invalid gid")); return nil }; out.append(UInt32(i)) }
            return out
        case .string(let b64)?:
            guard case .string("base64")? = encoding, var data = Data(base64Encoded: b64) else { diags.append(.init(.error, path, "string data must be base64")); return nil }
            switch compression {
            case nil, .string("")?: break
            case .string("zlib")?:
                guard data.count > 6, let raw = try? (data.dropFirst(2).dropLast(4) as Data as NSData).decompressed(using: .zlib) as Data else {
                    diags.append(.init(.error, path, "invalid zlib")); return nil
                }
                data = raw
            case .string(let other)?: diags.append(.init(.error, path, "compression \"\(other)\" not supported (use CSV, base64 or zlib)")); return nil
            default: return nil
            }
            guard data.count == count * 4 else { diags.append(.init(.error, path, "decoded data has \(data.count) bytes, expected \(count * 4)")); return nil }
            return (0..<count).map { i in
                let o = i * 4
                return UInt32(data[o]) | UInt32(data[o + 1]) << 8 | UInt32(data[o + 2]) << 16 | UInt32(data[o + 3]) << 24
            }
        default:
            diags.append(.init(.error, path, "layer without `data`")); return nil
        }
    }
}
