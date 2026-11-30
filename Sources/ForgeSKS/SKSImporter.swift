// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene

public struct SKSImportResult: Sendable {
    public var scene: SceneFile
    public var report: ConversionReport
}

public enum SKSImportError: Error, Equatable, CustomStringConvertible {
    case unsupportedDocument(String)
    public var description: String {
        switch self { case .unsupportedDocument(let m): m }
    }
}

/// `.sks` to Forge importer: scene, hierarchy (ordered), sprite, texture, label, camera and empty node.
/// Reads the `NSKeyedArchiver` itself (no SpriteKit). Anything that does not convert goes into the report
/// and the node is **preserved** (transform + `extra["sks"]` with the class) instead of being dropped.
///
/// Axis convention: SpriteKit is Y-up with counter-clockwise rotation; Forge is Y-down with clockwise
/// rotation, so `y' = -y` and `rotation' = -rotation`. The Forge world origin is the SpriteKit scene origin
/// (the scene's anchor point); a camera entity frames the whole scene.
public enum SKSImporter {
    public static let maxDepth = 256

    public static func importScene(contentsOf url: URL) throws -> SKSImportResult {
        try importScene(try KeyedArchive.read(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
    }

    public static func importScene(_ archive: KeyedArchive, name: String? = nil) throws -> SKSImportResult {
        var ctx = Context()
        guard let root = archive.root else { throw SKSImportError.unsupportedDocument("the file has no root (`root`/`scene`)") }
        guard let scene = root.object, scene.className == "SKScene" else {
            let what = root.object?.className ?? (root.list != nil ? "list" : "dictionary")
            throw SKSImportError.unsupportedDocument("a \(what) document is not supported yet (only `SKScene` is converted)")
        }
        var out = SceneFile(kind: "scene", name: name)
        // The scene size is in `Scene_bounds` (top of the object); `_bounds` only exists in older files.
        var size = SIMD2(1024.0, 768.0)
        if case .value(_, let t)? = scene["Scene_bounds"], let r = SKSValue.rect(t) {
            size = r.size
        } else if let r = scene.rect("_bounds") {
            size = r.size
        } else {
            ctx.report.add(.warning, name ?? "$", "SKScene", "scene size not found: using 1024x768")
        }
        let anchor = scene.point("_anchorPoint") ?? .zero
        var settings = JSONObject()
        settings["size"] = .array([.float(Float(size.x)), .float(Float(size.y))])
        if anchor != .zero { settings["anchorPoint"] = .array([.float(Float(anchor.x)), .float(Float(anchor.y))]) }
        if let bg = scene.color("_backgroundColor") { settings["backgroundColor"] = .array([.float(bg.x), .float(bg.y), .float(bg.z), .float(bg.w)]) }
        if let m = scene["_scaleMode"]?.int { settings["scaleMode"] = .string(["fill", "aspectFill", "aspectFit", "resizeFill"][safe: Int(m)] ?? "aspectFit") }
        if let world = scene["_physicsWorld"]?.object, case .string(let g)? = world["gravity"], let gv = SKSValue.point(g) {
            // SpriteKit: m/s^2, Y up, about 150 points per meter; Forge uses pixels/s^2, Y down.
            let px = SIMD2(gv.x * 150, -gv.y * 150)
            if px != SIMD2(0, 1470) { settings["gravity"] = .array([.float(Float(px.x)), .float(Float(px.y))]) }
        }
        out.extra["scene"] = .object(settings)
        if let v = archive["_info"]?["_spriteKitVersion"]?.string { out.extra["source"] = .object(JSONObject([("format", .string("sks")), ("spriteKitVersion", .string(v))])) }

        ctx.report.add(.converted, name ?? "$", "SKScene", "node: scene \(Int(size.x))x\(Int(size.y))", isNode: true)

        // Camera framing the scene (scene center, SpriteKit to Forge space), unless the file has its own.
        ctx.sceneCamera = scene["_camera"]?.object?.uid
        if ctx.sceneCamera == nil {
            let center = SIMD2((0.5 - anchor.x) * size.x, (0.5 - anchor.y) * size.y)
            var cam = EntityRecord(id: "scene_camera", name: "Camera")
            cam.components["transform"] = .object(JSONObject([("position", vec(center.x, -center.y))]))
            cam.components["camera"] = .object(JSONObject([("current", .bool(true))]))
            ctx.used.insert("scene_camera")
            ctx.records.append(cam)
        }

        for child in scene["_children"]?.list ?? [] {
            if let o = child.object { convert(o, parent: nil, path: name ?? "scene", depth: 1, ctx: &ctx) }
        }
        for r in ctx.records { do { try out.insert(r) } catch { ctx.report.add(.warning, r.id, "", "could not insert the entity: \(error)") } }
        return SKSImportResult(scene: out, report: ctx.report)
    }

    // MARK: nodes

    struct Context {
        var records: [EntityRecord] = []
        var used: Set<String> = []
        var visited: Set<Int> = []
        var sceneCamera: Int?
        var report = ConversionReport()
    }

    static func vec(_ x: Double, _ y: Double) -> JSONValue { .array([.float(Float(x)), .float(Float(y))]) }

    static func slug(_ s: String) -> String {
        let t = s.lowercased().map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "_" }
        return String(t).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func convert(_ n: ArchiveObject, parent: String?, path: String, depth: Int, ctx: inout Context) {
        guard depth <= maxDepth else { ctx.report.add(.ignored, path, n.className, "nesting deeper than \(maxDepth): subtree ignored", isNode: true); return }
        guard ctx.visited.insert(n.uid).inserted else { ctx.report.add(.ignored, path, n.className, "node repeated in the file (cycle): ignored", isNode: true); return }

        let displayName = n["_name"]?.string.flatMap { $0.isEmpty ? nil : $0 }
        var id = displayName.map(slug).flatMap { $0.isEmpty ? nil : $0 } ?? ""
        if id.isEmpty || ctx.used.contains(id) { id = "e_" + String(n.uid, radix: 36).paddedLeft(to: 5) }
        while ctx.used.contains(id) { id += "_" }
        ctx.used.insert(id)
        let here = path + "/" + (displayName ?? "\(n.className)#\(n.uid)")

        var rec = EntityRecord(id: id, name: displayName, parent: parent)
        let pos = n.point("_position") ?? .zero
        let rot = n.double("_zRotation") ?? 0
        let sx = n.double("_xScale") ?? 1, sy = n.double("_yScale") ?? 1
        rec.components["transform"] = .object(JSONObject([("position", vec(pos.x, -pos.y)), ("rotation", .float(Float(-rot))), ("scale", vec(sx, sy))]))

        if let orig = n["_originalClass"]?.string, orig != n.className {
            rec.extra["sks"] = .object(JSONObject([("customClass", .string(orig))]))
            ctx.report.add(.warning, here, n.className, "custom class `\(orig)`: its code is not converted")
        }
        let z = n.double("_zPosition") ?? 0
        let zInt = Int64(z.rounded())
        if z != z.rounded() { ctx.report.add(.warning, here, n.className, "zPosition \(z) rounded to \(zInt) (Forge uses integers)") }
        let opacity = Float(n.double("_opacity") ?? 1)
        var status = ConversionReport.Status.converted
        var note = "node: \(n.className)"
        var convertChildren = true

        switch n.className {
        case "SKNode":
            break
        case "SKSpriteNode":
            var sprite = JSONObject()
            if let tex = n["_texture"]?.object {
                if let a = textureRef(tex, here, &ctx) { sprite["texture"] = a.json }
            } else {
                ctx.report.add(.warning, here, n.className, "sprite without a texture (solid color) is not supported yet: left without an image")
                status = .warning
            }
            if let b = n.rect("_bounds")?.size, b.x > 0, b.y > 0 { sprite["size"] = vec(b.x, b.y) }
            let anchor = n.point("_anchorPoint") ?? SIMD2(0.5, 0.5)
            if anchor != SIMD2(0.5, 0.5), let b = n.rect("_bounds")?.size {
                sprite["offset"] = vec((0.5 - anchor.x) * b.x, (anchor.y - 0.5) * b.y)   // image center relative to the node, Y down
            }
            let mix = n.double("_colorMix") ?? 0
            if mix > 0, let c = n.color("_baseColor") {
                sprite["tint"] = .array([.float(c.x), .float(c.y), .float(c.z), .float(c.w * opacity)])
            } else if opacity != 1 {
                sprite["tint"] = .array([.int(1), .int(1), .int(1), .float(opacity)])
            }
            if mix > 0, mix < 1 { ctx.report.add(.warning, here, n.className, "colorBlendFactor \(mix) treated as 1 (tint)"); status = .warning }
            if let bm = blend(n["_blendMode"]?.int, here, n.className, &ctx) { sprite["blend"] = .string(bm) } else if (n["_blendMode"]?.int ?? 0) != 0 { status = .warning }
            if zInt != 0 { sprite["z"] = .int(zInt) }
            rec.components["sprite"] = .object(sprite)
        case "SKLabelNode":
            var text = JSONObject()
            text["text"] = .string(n["_text"]?.string ?? "")
            if let s = n.double("_fontSize") { text["size"] = .float(Float(s)) }
            var color = n.color("_fontColor") ?? SIMD4(1, 1, 1, 1)
            color.w *= opacity
            if color != SIMD4(1, 1, 1, 1) { text["color"] = .array([.float(color.x), .float(color.y), .float(color.z), .float(color.w)]) }
            // SpriteKit: 0 center, 1 left, 2 right (Forge defaults to left, so center must be explicit).
            text["align"] = .string(["center", "left", "right"][safe: Int(n["_horizontalAlignmentMode"]?.int ?? 0)] ?? "center")
            if (n["_verticalAlignmentMode"]?.int ?? 0) != 0 { ctx.report.add(.warning, here, n.className, "vertical alignment ignored"); status = .warning }
            if zInt != 0 { text["z"] = .int(zInt) }
            rec.components["text"] = .object(text)
            if let f = n["_fontName"]?.string {
                var sks = rec.extra["sks"].flatMap { v -> JSONObject? in if case .object(let o) = v { o } else { nil } } ?? JSONObject()
                sks["fontName"] = .string(f)
                rec.extra["sks"] = .object(sks)
            }
            // A label's children are glyph sprites generated at runtime, not content.
            if !(n["_children"]?.list ?? []).isEmpty { ctx.report.add(.ignored, here, n.className, "generated glyph sprites (\(n["_children"]!.list!.count)) discarded") }
            convertChildren = false
        case "SKCameraNode":
            var camera = JSONObject()
            if n.uid == ctx.sceneCamera { camera["current"] = .bool(true) }
            camera["zoom"] = .float(Float(1 / max(1e-6, abs(sx))))   // SpriteKit scale 2 zooms out; zoom 0.5
            rec.components["camera"] = .object(camera)
            rec.components["transform"] = .object(JSONObject([("position", vec(pos.x, -pos.y)), ("rotation", .float(Float(-rot)))]))
        case "SKEmitterNode":
            status = emitter(n, into: &rec, here, zInt: zInt, ctx: &ctx)
        case "SKTileMapNode":
            if !tilemap(n, into: &rec, here, pos: pos, rot: rot, scale: SIMD2(sx, sy), zInt: zInt, ctx: &ctx) { status = .ignored } else { status = .warning }
        default:
            var sks = rec.extra["sks"].flatMap { v -> JSONObject? in if case .object(let o) = v { o } else { nil } } ?? JSONObject()
            sks["class"] = .string(n.className)
            rec.extra["sks"] = .object(sks)
            ctx.report.add(.ignored, here, n.className, "class not supported yet: only the transform and children were kept (empty node)")
            status = .ignored
        }
        if let body = (n["_PKPhysicsBody"] ?? n["_physicsBody"])?.object {
            if !physics(body, into: &rec, here, n.className, &ctx) { status = .warning }
        }
        if let acts = actions(of: n, here, n.className, &ctx) {
            var sks = rec.extra["sks"].flatMap { v -> JSONObject? in if case .object(let o) = v { o } else { nil } } ?? JSONObject()
            sks["actions"] = acts.json
            rec.extra["sks"] = .object(sks)
            if acts.lossy { status = .warning }
        }
        if n["_hidden"]?.bool ?? false { ctx.report.add(.warning, here, n.className, "hidden node (`hidden`) has no equivalent yet"); status = .warning }

        ctx.report.add(status, here, n.className, note, isNode: true)
        _ = note; note = ""
        ctx.records.append(rec)

        guard convertChildren else { return }
        for c in n["_children"]?.list ?? [] {
            if let o = c.object { convert(o, parent: id, path: here, depth: depth + 1, ctx: &ctx) }
        }
    }

    static func blend(_ mode: Int64?, _ path: String, _ cls: String, _ ctx: inout Context) -> String? {
        switch mode ?? 0 {
        case 0: return nil
        case 1: return "add"
        case 3: return "multiply"
        default:
            ctx.report.add(.warning, path, cls, "blendMode \(mode ?? 0) has no equivalent: using alpha")
            return nil
        }
    }

    static func textureRef(_ t: ArchiveObject, _ path: String, _ ctx: inout Context) -> AssetRef? {
        if t["_isPath"]?.bool == true, let n = t["_imgName"]?.string, n.hasPrefix("/") {
            ctx.report.add(.warning, path, "SKTexture", "system-internal texture (\(n.split(separator: "/").last ?? "")): no image")
            return nil
        }
        if let atlas = t["_originalAtlasName"]?.string, let sub = t["_subTextureName"]?.string {
            return AssetRef(path: "\(atlas).atlas/\(sub)")
        }
        guard let name = t["_imgName"]?.string, !name.isEmpty else {
            ctx.report.add(.warning, path, "SKTexture", "texture without an image name")
            return nil
        }
        // SpriteKit resolves "Mail" through the asset catalog; the real file is decided at asset import.
        return AssetRef(path: name.contains(".") ? name : name + ".png")
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

extension String {
    func paddedLeft(to n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
