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

/// Importador `.sks` → Forge (2.4, P0): cena, hierarquia (com ordem), sprite, textura, label, câmera e nó vazio.
/// Lê o `NSKeyedArchiver` por conta própria (sem SpriteKit). Tudo que não converte vai para o relatório e
/// o nó é **preservado** (transform + `extra["sks"]` com a classe) em vez de sumir.
///
/// Convenção de eixos (ADR 0014): SpriteKit tem Y para cima e rotação anti-horária; o Forge tem Y para baixo
/// e rotação horária. `y' = -y`, `rotação' = -rotação`. A origem do mundo Forge é a origem da cena SpriteKit
/// (o ponto de ancoragem da cena); uma entidade de câmera enquadra a cena inteira.
public enum SKSImporter {
    public static let maxDepth = 256

    public static func importScene(contentsOf url: URL) throws -> SKSImportResult {
        try importScene(try KeyedArchive.read(contentsOf: url), name: url.deletingPathExtension().lastPathComponent)
    }

    public static func importScene(_ archive: KeyedArchive, name: String? = nil) throws -> SKSImportResult {
        var ctx = Context()
        guard let root = archive.root else { throw SKSImportError.unsupportedDocument("o arquivo não tem raiz (`root`/`scene`)") }
        guard let scene = root.object, scene.className == "SKScene" else {
            let what = root.object?.className ?? (root.list != nil ? "lista" : "dicionário")
            throw SKSImportError.unsupportedDocument("documento de \(what) ainda não é suportado (esta etapa converte `SKScene`)")
        }
        var out = SceneFile(kind: "scene", name: name)
        // configurações da cena
        // o tamanho da cena está em `Scene_bounds` (topo do objeto); `_bounds` só existe em arquivos mais antigos
        var size = SIMD2(1024.0, 768.0)
        if case .value(_, let t)? = scene["Scene_bounds"], let r = SKSValue.rect(t) {
            size = r.size
        } else if let r = scene.rect("_bounds") {
            size = r.size
        } else {
            ctx.report.add(.warning, name ?? "$", "SKScene", "tamanho da cena não encontrado: usando 1024×768")
        }
        let anchor = scene.point("_anchorPoint") ?? .zero
        var settings = JSONObject()
        settings["size"] = .array([.float(Float(size.x)), .float(Float(size.y))])
        if anchor != .zero { settings["anchorPoint"] = .array([.float(Float(anchor.x)), .float(Float(anchor.y))]) }
        if let bg = scene.color("_backgroundColor") { settings["backgroundColor"] = .array([.float(bg.x), .float(bg.y), .float(bg.z), .float(bg.w)]) }
        if let m = scene["_scaleMode"]?.int { settings["scaleMode"] = .string(["fill", "aspectFill", "aspectFit", "resizeFill"][safe: Int(m)] ?? "aspectFit") }
        if let world = scene["_physicsWorld"]?.object, case .string(let g)? = world["gravity"], let gv = SKSValue.point(g) {
            // SpriteKit: metros/s², Y para cima, ≈ 150 pontos por metro; o Forge usa pixels/s², Y para baixo
            let px = SIMD2(gv.x * 150, -gv.y * 150)
            if px != SIMD2(0, 1470) { settings["gravity"] = .array([.float(Float(px.x)), .float(Float(px.y))]) }
        }
        out.extra["scene"] = .object(settings)
        if let v = archive["_info"]?["_spriteKitVersion"]?.string { out.extra["source"] = .object(JSONObject([("format", .string("sks")), ("spriteKitVersion", .string(v))])) }

        ctx.report.add(.converted, name ?? "$", "SKScene", "nó: cena \(Int(size.x))×\(Int(size.y))", isNode: true)

        // câmera que enquadra a cena (centro da cena no espaço SpriteKit → Forge), a menos que o arquivo tenha a sua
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
        for r in ctx.records { do { try out.insert(r) } catch { ctx.report.add(.warning, r.id, "", "não foi possível inserir a entidade: \(error)") } }
        return SKSImportResult(scene: out, report: ctx.report)
    }

    // MARK: nós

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
        guard depth <= maxDepth else { ctx.report.add(.ignored, path, n.className, "aninhamento acima de \(maxDepth): subárvore ignorada", isNode: true); return }
        guard ctx.visited.insert(n.uid).inserted else { ctx.report.add(.ignored, path, n.className, "nó repetido no arquivo (ciclo): ignorado", isNode: true); return }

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
            ctx.report.add(.warning, here, n.className, "classe personalizada `\(orig)`: o código dela não é convertido")
        }
        let z = n.double("_zPosition") ?? 0
        let zInt = Int64(z.rounded())
        if z != z.rounded() { ctx.report.add(.warning, here, n.className, "zPosition \(z) arredondado para \(zInt) (o Forge usa inteiros)") }
        let opacity = Float(n.double("_opacity") ?? 1)
        var status = ConversionReport.Status.converted
        var note = "nó: \(n.className)"
        var convertChildren = true

        switch n.className {
        case "SKNode":
            break
        case "SKSpriteNode":
            var sprite = JSONObject()
            if let tex = n["_texture"]?.object {
                if let a = textureRef(tex, here, &ctx) { sprite["texture"] = a.json }
            } else {
                ctx.report.add(.warning, here, n.className, "sprite sem textura (cor sólida) ainda não é suportado: fica sem imagem")
                status = .warning
            }
            if let b = n.rect("_bounds")?.size, b.x > 0, b.y > 0 { sprite["size"] = vec(b.x, b.y) }
            let anchor = n.point("_anchorPoint") ?? SIMD2(0.5, 0.5)
            if anchor != SIMD2(0.5, 0.5), let b = n.rect("_bounds")?.size {
                sprite["offset"] = vec((0.5 - anchor.x) * b.x, (anchor.y - 0.5) * b.y)   // centro da imagem relativo ao nó, em Y para baixo
            }
            let mix = n.double("_colorMix") ?? 0
            if mix > 0, let c = n.color("_baseColor") {
                sprite["tint"] = .array([.float(c.x), .float(c.y), .float(c.z), .float(c.w * opacity)])
            } else if opacity != 1 {
                sprite["tint"] = .array([.int(1), .int(1), .int(1), .float(opacity)])
            }
            if mix > 0, mix < 1 { ctx.report.add(.warning, here, n.className, "colorBlendFactor \(mix) tratado como 1 (tint)"); status = .warning }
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
            // SpriteKit: 0 centro, 1 esquerda, 2 direita (o padrão do Forge é esquerda, então o centro precisa ser explícito)
            text["align"] = .string(["center", "left", "right"][safe: Int(n["_horizontalAlignmentMode"]?.int ?? 0)] ?? "center")
            if (n["_verticalAlignmentMode"]?.int ?? 0) != 0 { ctx.report.add(.warning, here, n.className, "alinhamento vertical ignorado"); status = .warning }
            if zInt != 0 { text["z"] = .int(zInt) }
            rec.components["text"] = .object(text)
            if let f = n["_fontName"]?.string {
                var sks = rec.extra["sks"].flatMap { v -> JSONObject? in if case .object(let o) = v { o } else { nil } } ?? JSONObject()
                sks["fontName"] = .string(f)
                rec.extra["sks"] = .object(sks)
            }
            // os filhos de um label são os glifos gerados em execução: não são conteúdo
            if !(n["_children"]?.list ?? []).isEmpty { ctx.report.add(.ignored, here, n.className, "sprites de glifos gerados (\(n["_children"]!.list!.count)) descartados") }
            convertChildren = false
        case "SKCameraNode":
            var camera = JSONObject()
            if n.uid == ctx.sceneCamera { camera["current"] = .bool(true) }
            camera["zoom"] = .float(Float(1 / max(1e-6, abs(sx))))   // escala 2 no SpriteKit afasta; zoom 0,5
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
            ctx.report.add(.ignored, here, n.className, "classe ainda não suportada: só o transform e os filhos foram mantidos (nó vazio)")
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
        if n["_hidden"]?.bool ?? false { ctx.report.add(.warning, here, n.className, "nó oculto (`hidden`) sem equivalente ainda"); status = .warning }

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
            ctx.report.add(.warning, path, cls, "blendMode \(mode ?? 0) sem equivalente: usando alpha")
            return nil
        }
    }

    static func textureRef(_ t: ArchiveObject, _ path: String, _ ctx: inout Context) -> AssetRef? {
        if t["_isPath"]?.bool == true, let n = t["_imgName"]?.string, n.hasPrefix("/") {
            ctx.report.add(.warning, path, "SKTexture", "textura interna do sistema (\(n.split(separator: "/").last ?? "")): sem imagem")
            return nil
        }
        if let atlas = t["_originalAtlasName"]?.string, let sub = t["_subTextureName"]?.string {
            return AssetRef(path: "\(atlas).atlas/\(sub)")
        }
        guard let name = t["_imgName"]?.string, !name.isEmpty else {
            ctx.report.add(.warning, path, "SKTexture", "textura sem nome de imagem")
            return nil
        }
        // SpriteKit resolve "Mail" no catálogo de assets; o arquivo real é decidido na importação de assets (3.4b)
        return AssetRef(path: name.contains(".") ? name : name + ".png")
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

extension String {
    func paddedLeft(to n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
