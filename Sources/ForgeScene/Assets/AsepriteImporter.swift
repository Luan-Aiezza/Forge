// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON

/// Importa a exportação JSON do Aseprite (*Export Sprite Sheet* com "JSON Data", formatos **array** e **hash**) como
/// `SpriteFrames`: quadros com duração em segundos e uma animação por *tag* (`forward`, `reverse`, `pingpong`).
/// Sem tags, cria a animação `default` com todos os quadros. Quadros rotacionados são recusados; `trimmed` avisa (o deslocamento do
/// recorte aparado não é aplicado).
public enum AsepriteImporter {
    public struct Result { public var frames: SpriteFrames; public var diagnostics: [Diagnostic] }

    public static func convert(_ bytes: [UInt8]) throws -> Result {
        let json: JSONValue
        do { json = try JSONParser.parse(bytes) } catch let e as JSONError { throw SceneError(path: e.path, message: "JSON inválido: \(e.message)", line: e.line, column: e.column) }
        guard case .object(let root) = json, case .object(let meta)? = root["meta"], let framesJSON = root["frames"] else {
            throw SceneError(path: "$", message: "não parece a exportação JSON do Aseprite (faltam `meta` e `frames`)")
        }
        var out = SpriteFrames()
        var diags: [Diagnostic] = []
        if case .string(let img)? = meta["image"] { out.image = img }
        let entries: [(String, JSONValue)]
        switch framesJSON {
        case .array(let a): entries = a.enumerated().map { (String($0.offset), $0.element) }
        case .object(let o): entries = o.members.map { ($0.key, $0.value) }
        default: throw SceneError(path: "$.frames", message: "esperado lista ou objeto de quadros")
        }
        guard entries.count <= 100_000 else { throw SceneError(path: "$.frames", message: "quadros demais") }
        for (name, value) in entries {
            guard case .object(let f) = value, case .object(let r)? = f["frame"] else { throw SceneError(path: "$.frames.\(name)", message: "quadro sem `frame`") }
            func num(_ k: String) -> Float? { if case .number(let n)? = r[k] { n.float } else { nil } }
            guard let x = num("x"), let y = num("y"), let w = num("w"), let h = num("h"), w > 0, h > 0 else {
                throw SceneError(path: "$.frames.\(name).frame", message: "x, y, w, h numéricos (w e h positivos)")
            }
            if f["rotated"] == .bool(true) { throw SceneError(path: "$.frames.\(name)", message: "quadro rotacionado não é suportado (exporte sem \"Rotate\"/\"Pack\" agressivo)") }
            if f["trimmed"] == .bool(true) { diags.append(.init(.warning, "$.frames.\(name)", "quadro aparado (trim): o deslocamento original não é aplicado")) }
            var ms: Float = 100
            if case .number(let d)? = f["duration"], let v = d.float, v >= 0 { ms = v }
            out.frames.append(.init(region: SIMD4(x, y, w, h), duration: ms / 1000))
        }
        if case .array(let tags)? = meta["frameTags"], !tags.isEmpty {
            for (i, t) in tags.enumerated() {
                guard case .object(let o) = t, case .string(let n)? = o["name"], case .number(let f)? = o["from"], case .number(let to)? = o["to"],
                      let from = f.int64, let end = to.int64, from >= 0, end >= from, Int(end) < out.frames.count else {
                    diags.append(.init(.warning, "$.meta.frameTags[\(i)]", "tag inválida ou fora dos quadros: ignorada")); continue
                }
                var a = SpriteFrames.Animation(from: Int(from), to: Int(end))
                switch o["direction"] {
                case .string("reverse")?: a.direction = .reverse
                case .string("pingpong")?: a.direction = .pingpong
                case .string("pingpong_reverse")?:
                    a.direction = .pingpong
                    diags.append(.init(.warning, "$.meta.frameTags[\(i)]", "`pingpong_reverse` tocada como `pingpong`"))
                default: break
                }
                if out.animations.contains(where: { $0.name == n }) { diags.append(.init(.warning, "$.meta.frameTags[\(i)]", "tag \"\(n)\" repetida: a primeira vale")); continue }
                out.animations.append((n, a))
            }
        } else if !out.frames.isEmpty {
            out.animations.append(("default", .init(from: 0, to: out.frames.count - 1)))
        }
        return Result(frames: out, diagnostics: diags)
    }
}
