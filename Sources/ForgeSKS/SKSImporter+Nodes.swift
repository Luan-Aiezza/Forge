// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene

// Conversores por tipo de nó (emissor, ações, tilemap, física), separados de `SKSImporter.convert` por tamanho.
extension SKSImporter {
    /// `SKEmitterNode` → `particleEmitter` (2.7). Ângulo e aceleração em Y invertido; sequências de valores ao longo da vida
    /// (`_particle*Sequence`) e `_particleAction` não têm equivalente: avisam.
    static func emitter(_ n: ArchiveObject, into rec: inout EntityRecord, _ path: String, zInt: Int64, ctx: inout Context) -> ConversionReport.Status {
        var e = JSONObject()
        func num(_ key: String, _ out: String, scale: Double = 1) { if let d = n.double(key) { e[out] = .float(Float(d * scale)) } }
        if let tex = n["_particleTexture"]?.object, let a = textureRef(tex, path, &ctx) { e["texture"] = a.json }
        num("_birthrate", "birthRate"); num("_lifetime", "lifetime"); num("_lifetimeVariance", "lifetimeRange")
        num("_startSpeed", "speed"); num("_startSpeedVariance", "speedRange")
        num("_emissionAngle", "angle", scale: -1); num("_emissionAngleVariance", "angleRange")
        num("_startScale", "startScale"); num("_startScaleVariance", "scaleRange"); num("_scaleSpeed", "scaleSpeed")
        num("_startRotation", "startRotation", scale: -1); num("_rotationSpeed", "rotationSpeed", scale: -1); num("_alphaSpeed", "alphaSpeed")
        if let acc = n.point("_acceleration") { e["acceleration"] = vec(acc.x, -acc.y) }
        if case .string(let t)? = n["_startPositionVariance"], let v = SKSValue.point(t) { e["positionRange"] = vec(v.x, v.y) }
        if let max = n["_numParticlesToEmit"]?.int, max > 0 { e["maxParticles"] = .int(max) }
        if let c = n.color("_startColor") {
            // o SpriteKit grava `_startColorA` = 0 e usa `_startOpacity` como opacidade; o Forge junta os dois no alfa
            let alpha = Float(n.double("_startOpacity") ?? 1)
            e["startColor"] = .array([.float(c.x), .float(c.y), .float(c.z), .float(alpha)])
        }
        if let b = n["_particleBlendMode"]?.int, b != 0 {
            if b == 1 { e["blend"] = .string("add") } else if b == 3 { e["blend"] = .string("multiply") }
        }
        rec.components["particleEmitter"] = .object(e)
        var status = ConversionReport.Status.converted
        for k in ["_particleColorSequence", "_particleAlphaSequence", "_particleScaleSequence", "_particleSpeedSequence", "_particleRotationSequence"]
        where n[k]?.object != nil {
            ctx.report.add(.warning, path, "SKEmitterNode", "curva de valores ao longo da vida (`\(k)`) não é convertida"); status = .warning
        }
        if n["_particleAction"]?.object != nil { ctx.report.add(.warning, path, "SKEmitterNode", "`particleAction` ignorada"); status = .warning }
        if zInt != 0 { ctx.report.add(.warning, path, "SKEmitterNode", "zPosition do emissor não é aplicado às partículas"); status = .warning }
        return status
    }

    /// Ações como **dados descritivos** (2.7): `extra.sks.actions` = lista de `{name?, type, …}`, com `sequence`/`group`/`repeat`
    /// aninhados. Eixos convertidos (y e rotação invertidos). Tipos sem mapeamento viram `{"type": "unknown", "class": …}`.
    static func actions(of n: ArchiveObject, _ path: String, _ cls: String, _ ctx: inout Context) -> (json: JSONValue, lossy: Bool)? {
        var out: [JSONValue] = []
        var lossy = false
        var seen: Set<Int> = []
        func add(_ name: String?, _ a: ArchiveObject) {
            guard seen.insert(a.uid).inserted else { return }
            var o = describe(a, path, cls, &lossy, &ctx, depth: 0)
            if let name, case .object(var d) = o { var named = JSONObject([("name", .string(name))]); for (k, v) in d.members { named[k] = v }; d = named; o = .object(d) }
            out.append(o)
        }
        if case .dict(let keyed)? = n["_keyedActions"] { for (k, v) in keyed { if let a = v.object { add(k, a) } } }
        for v in n["_actions"]?.list ?? [] { if let a = v.object { add(nil, a) } }
        return out.isEmpty ? nil : (.array(out), lossy)
    }

    static func describe(_ a: ArchiveObject, _ path: String, _ cls: String, _ lossy: inout Bool, _ ctx: inout Context, depth: Int) -> JSONValue { // swiftlint:disable:this function_parameter_count
        var o = JSONObject()
        func duration() { if let d = a.double("_duration"), d > 0 { o["duration"] = .float(Float(d)) } }
        func timing() { if let t = a["_timingMode"]?.int, t != 0 { o["timing"] = .string(["linear", "easeIn", "easeOut", "easeInOut"][safe: Int(t)] ?? "linear") } }
        func relative() -> Bool { a["_isRelative"]?.bool ?? false }
        guard depth < 32 else {
            lossy = true
            return .object(JSONObject([("type", .string("unknown")), ("class", .string(a.className))]))
        }
        switch a.className {
        case "SKMove":
            o["type"] = .string("move")
            let v = vec(a.double("_posTarget.x") ?? 0, -(a.double("_posTarget.y") ?? 0))
            o[relative() ? "by" : "to"] = v
            duration(); timing()
        case "SKRotate":
            o["type"] = .string("rotate")
            o[relative() ? "by" : "to"] = .float(Float(-(a.double("_rotZ") ?? 0)))
            duration(); timing()
        case "SKScale":
            o["type"] = .string("scale")
            o[relative() ? "by" : "to"] = vec(a.double("_scaleTargetX") ?? 1, a.double("_scaleTargetY") ?? 1)
            if a["_useX"]?.bool == false || a["_useY"]?.bool == false { o["axes"] = .string(a["_useX"]?.bool == true ? "x" : "y") }
            if a["_isTargetSizeBased"]?.bool == true { lossy = true; ctx.report.add(.warning, path, cls, "escala por tamanho-alvo não é convertida (usa o fator)") }
            duration(); timing()
        case "SKFade":
            o["type"] = .string("fade")
            o[(a.double("_isRelative") ?? 0) != 0 ? "by" : "to"] = .float(Float(a.double("_alphaTarget") ?? 0))
            duration(); timing()
        case "SKWait": o["type"] = .string("wait"); duration()
        case "SKRemove": o["type"] = .string("remove")
        case "SKHide": o["type"] = .string(a["_hiddenValue"]?.bool == false ? "unhide" : "hide")
        case "SKSequence", "SKGroup":
            o["type"] = .string(a.className == "SKSequence" ? "sequence" : "group")
            o["actions"] = .array((a["_actions"]?.list ?? []).compactMap { $0.object }.map { describe($0, path, cls, &lossy, &ctx, depth: depth + 1) })
        case "SKRepeat":
            o["type"] = .string("repeat")
            if a["_forever"]?.bool == true { o["forever"] = .bool(true) } else { o["count"] = .int(a["_timesToRepeat"]?.int ?? 1) }
            if let inner = a["_repeatedAction"]?.object { o["action"] = describe(inner, path, cls, &lossy, &ctx, depth: depth + 1) }
        default:
            lossy = true
            o["type"] = .string("unknown")
            o["class"] = .string(a.className)
            duration()
            ctx.report.add(.warning, path, cls, "ação `\(a.className)` ainda sem mapeamento: só o tipo e a duração foram guardados")
        }
        return .object(o)
    }

    /// `SKTileMapNode` → `tilemap` (2.6). Cada célula guarda (grupo, definição global) em 16 bits (`0x7fff` = vazia) e a
    /// linha 0 é a **de baixo**. As texturas dos tiles viram um atlas de **uma linha** na ordem de `extra.sks.tiles`
    /// (montar com `forge atlas`/ferramenta de imagem); o relatório avisa.
    static func tilemap(_ n: ArchiveObject, into rec: inout EntityRecord, _ path: String, pos: SIMD2<Double>, rot: Double, // swiftlint:disable:this function_parameter_count
                        scale: SIMD2<Double>, zInt: Int64, ctx: inout Context) -> Bool {
        guard let cols = n["_currentColumns"]?.int ?? n["_numberOfColumns"]?.int, let rows = n["_currentRows"]?.int ?? n["_numberOfRows"]?.int,
              cols > 0, rows > 0, cols * rows <= TilemapGrid.maxCells,
              case .data(let raw)? = n["_rawTiles"], raw.count >= Int(cols * rows) * 4 else {
            ctx.report.add(.warning, path, "SKTileMapNode", "mapa sem dimensões ou `_rawTiles` válidos: ignorado")
            return false
        }
        let tw = n.double("_tileWidth") ?? 16, th = n.double("_tileHeight") ?? 16
        // texturas das definições, numeradas **globalmente** no tile set (grupos e regras na ordem do arquivo)
        var defs: [String] = []
        let groupCount = (n["_tileSet"]?.object?["_groups"]?.list ?? []).count
        for g in n["_tileSet"]?.object?["_groups"]?.list ?? [] {
            for rule in g.object?["_rules"]?.list ?? [] {
                for d in rule.object?["_tileDefinitions"]?.list ?? [] {
                    defs.append(d.object?["_textures"]?.list?.first?.object?["_imgName"]?.string ?? "")
                }
            }
        }
        var unique: [String] = []
        var grid = TilemapGrid()
        var bad = 0
        for r in 0..<Int(rows) {
            for c in 0..<Int(cols) {
                let o = (r * Int(cols) + c) * 4
                let group = Int(raw[o]) | Int(raw[o + 1]) << 8, def = Int(raw[o + 2]) | Int(raw[o + 3]) << 8
                if group == 0x7fff || def == 0x7fff { continue }
                guard group < groupCount, def < defs.count, !defs[def].isEmpty else { bad += 1; continue }
                let name = defs[def]
                if !unique.contains(name) { unique.append(name) }
                grid[c, Int(rows) - 1 - r] = .init(tile: unique.firstIndex(of: name)!)   // linha 0 = embaixo no SpriteKit
            }
        }
        grid[Int(cols) - 1, Int(rows) - 1] = grid[Int(cols) - 1, Int(rows) - 1]   // fixa a largura e a altura reais, mesmo com bordas vazias
        let anchor = n.point("_anchorPoint") ?? SIMD2(0.5, 0.5)
        // a grade do Forge começa no canto superior esquerdo: aplica o transform do nó ao deslocamento até lá
        let node = Transform2D(rotation: Float(-rot), scale: Vector2(Float(scale.x), Float(scale.y)), skew: 0, position: Vector2(Float(pos.x), Float(-pos.y)))
        let corner = node.xform(Vector2(Float(-anchor.x * Double(cols) * tw), Float(-(1 - anchor.y) * Double(rows) * th)))
        rec.components["transform"] = .object(JSONObject([("position", .array([.float(corner.x), .float(corner.y)])),
                                                           ("rotation", .float(Float(-rot))), ("scale", vec(scale.x, scale.y))]))
        var map = JSONObject()
        let setName = n["_tileSet"]?.object?["_name"]?.string.flatMap { $0.isEmpty ? nil : slug($0) } ?? rec.id
        map["tileset"] = AssetRef(path: "\(setName).tiles.png").json
        map["tileSize"] = vec(tw, th)
        map["columns"] = .int(Int64(max(1, unique.count)))
        map["data"] = .string(grid.csv)
        if zInt != 0 { map["z"] = .int(zInt) }
        rec.components["tilemap"] = .object(map)
        rec.extra["sks"] = .object(JSONObject([("tiles", .array(unique.map { .string($0) }))]))
        ctx.report.add(.warning, path, "SKTileMapNode", "\(unique.count) tile(s) em atlas de 1 linha `\(setName).tiles.png`: montar a imagem na ordem de `extra.sks.tiles`")
        if bad > 0 { ctx.report.add(.warning, path, "SKTileMapNode", "\(bad) célula(s) com grupo/definição inválidos: vazias") }
        if (n["_tileSet"]?.object?["_groups"]?.list ?? []).contains(where: { ($0.object?["_type"]?.int ?? 0) != 0 }) {
            ctx.report.add(.warning, path, "SKTileMapNode", "grupos de adjacência/aleatórios: só as células já resolvidas foram convertidas")
        }
        return true
    }

    /// `PKPhysicsBody` → `rigidBody` + `collider`. Devolve `false` se algo ficou de fora.
    static func physics(_ b: ArchiveObject, into rec: inout EntityRecord, _ path: String, _ cls: String, _ ctx: inout Context) -> Bool {
        var ok = true
        var collider = JSONObject()
        switch b["_shapeType"]?.int ?? -1 {
        case 1:   // círculo
            collider["shape"] = .string("circle")
            collider["radius"] = .float(Float(b.double("_radius") ?? 1))
        case 2:   // retângulo
            if case .string(let t)? = b["_size"], let sz = SKSValue.size(t) {
                collider["size"] = vec(sz.x, sz.y)
            } else {
                ctx.report.add(.warning, path, cls, "corpo retangular sem `_size`")
                ok = false
            }
        default:
            ctx.report.add(.warning, path, cls, "forma de física \(b["_shapeType"]?.int ?? -1) (polígono, borda ou composta) sem equivalente: corpo ignorado")
            return false
        }
        // máscaras: SpriteKit usa UInt32 e grava -1 para "todas"
        func mask(_ k: String, _ fallback: Int64) -> Int64 { Int64(UInt32(truncatingIfNeeded: b[k]?.int ?? fallback)) }
        collider["layers"] = .int(mask("categoryBitMask", 0xFFFF_FFFF))
        collider["mask"] = .int(mask("collisionBitMask", 0xFFFF_FFFF))
        rec.components["collider"] = .object(collider)

        var body = JSONObject()
        if b["dynamic"]?.bool == false { body["type"] = .string("static") }
        func f(_ k: String, _ out: String) { if let d = b.double(k) { body[out] = .float(Float(d)) } }
        f("density", "density"); f("friction", "friction"); f("restitution", "restitution")
        f("linearDamping", "linearDamping"); f("angularDamping", "angularDamping")
        if b["affectedByGravity"]?.bool == false { body["gravityScale"] = .int(0) }
        if b["allowRotation"]?.bool == false { body["lockRotation"] = .bool(true) }
        if b["needsContinuousCollsionDetection"]?.bool == true { body["continuousDetection"] = .bool(true) }
        if b["pinned"]?.bool == true { ctx.report.add(.warning, path, cls, "`pinned` sem equivalente"); ok = false }
        rec.components["rigidBody"] = .object(body)
        return ok
    }
}
