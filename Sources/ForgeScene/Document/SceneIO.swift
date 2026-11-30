// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON

/// Migrações do envelope `v(n) → v(n+1)` sobre o JSON cru (1.7). Versão futura é erro claro.
public struct SceneMigrations: Sendable {
    public typealias Step = @Sendable (JSONValue) throws -> JSONValue
    private var steps: [Int: Step] = [:]
    public static let standard = SceneMigrations()
    public init() {}

    public mutating func register(from version: Int, _ step: @escaping Step) { steps[version] = step }

    func migrate(_ json: JSONValue, from version: Int, to target: Int) throws -> JSONValue {
        var value = json, v = version
        while v < target {
            guard let step = steps[v] else {
                throw SceneError(path: "$.version", message: "não há migração da versão \(v) para \(v + 1)")
            }
            value = try step(value)
            v += 1
            guard case .object(var o) = value else { throw SceneError(path: "$", message: "a migração \(v - 1)→\(v) devolveu algo que não é objeto") }
            o["version"] = .int(Int64(v))
            value = .object(o)
        }
        return value
    }
}

extension SceneFile {
    // MARK: leitura

    public static func read(_ bytes: [UInt8], limits: SceneLimits = .default, migrations: SceneMigrations = .standard,
                            currentVersion: Int = SceneFormat.currentVersion) throws -> SceneFile {
        guard bytes.count <= limits.maxBytes else {
            throw SceneError(path: "$", message: "arquivo de \(bytes.count) bytes passa do limite de \(limits.maxBytes)")
        }
        let json: JSONValue
        do { json = try JSONParser.parse(bytes) } catch let e as JSONError { throw SceneError(path: e.path, message: e.message, line: e.line, column: e.column) }
        return try decode(json, limits: limits, migrations: migrations, currentVersion: currentVersion)
    }

    public static func read(contentsOf url: URL, limits: SceneLimits = .default) throws -> SceneFile {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= limits.maxBytes else { throw SceneError(path: "$", message: "arquivo de \(size) bytes passa do limite de \(limits.maxBytes)") }
        return try read(Array(try Data(contentsOf: url)), limits: limits)
    }

    static func decode(_ json: JSONValue, limits: SceneLimits, migrations: SceneMigrations, currentVersion: Int) throws -> SceneFile {
        guard case .object(var root) = json else { throw SceneError(path: "$", message: "o arquivo precisa ser um objeto") }
        guard case .string(let kind)? = root["kind"] else { throw SceneError(path: "$.kind", message: "falta `kind` (texto)") }
        guard knownKinds.contains(kind) else { throw SceneError(path: "$.kind", message: "`kind` desconhecido: \"\(kind)\"") }
        guard case .number(let vn)? = root["version"], let version = vn.int64.flatMap({ Int(exactly: $0) }), version >= 1 else {
            throw SceneError(path: "$.version", message: "falta `version` (inteiro ≥ 1)")
        }
        if version > currentVersion {
            throw SceneError(path: "$.version", message: "o arquivo é da versão \(version); esta versão do Forge entende até a \(currentVersion). Atualize o Forge")
        }
        if version < currentVersion {
            guard case .object(let m) = try migrations.migrate(json, from: version, to: currentVersion) else { throw SceneError(path: "$", message: "migração inválida") }
            root = m
        }

        var uid: String?, name: String?
        if let v = root["uid"] { guard case .string(let s) = v else { throw SceneError(path: "$.uid", message: "`uid` precisa ser texto") }; uid = s }
        if let v = root["name"] { guard case .string(let s) = v else { throw SceneError(path: "$.name", message: "`name` precisa ser texto") }; name = s }

        var deps: [AssetRef] = []
        if let d = root["dependencies"] {
            guard case .array(let list) = d else { throw SceneError(path: "$.dependencies", message: "precisa ser uma lista") }
            for (i, item) in list.enumerated() {
                guard let a = AssetRef(json: item) else { throw SceneError(path: "$.dependencies[\(i)]", message: "esperado { \"uid\": …, \"path\": … }") }
                deps.append(a)
            }
        }

        var extra = JSONObject()
        let header: Set<String> = ["kind", "version", "uid", "name", "dependencies", "entities"]
        for (k, v) in root.members where !header.contains(k) { extra[k] = v }
        if kind != "scene", let e = root["entities"] { extra["entities"] = e }   // só cena tem entidades

        var entities: [EntityRecord] = []
        if kind == "scene", let list = root["entities"] {
            guard case .array(let items) = list else { throw SceneError(path: "$.entities", message: "precisa ser uma lista") }
            guard items.count <= limits.maxEntities else {
                throw SceneError(path: "$.entities", message: "\(items.count) entidades passam do limite de \(limits.maxEntities)")
            }
            entities.reserveCapacity(items.count)
            for (i, item) in items.enumerated() { entities.append(try decodeEntity(item, at: i, limits: limits)) }
        }
        return SceneFile(kind: kind, version: currentVersion, uid: uid, name: name, dependencies: deps, extra: extra, entities: entities)
    }

    private static func decodeEntity(_ json: JSONValue, at i: Int, limits: SceneLimits) throws -> EntityRecord {
        let here = "$.entities[\(i)]"
        guard case .object(let o) = json else { throw SceneError(path: here, message: "a entidade precisa ser um objeto") }
        guard case .string(let id)? = o["id"], !id.isEmpty else { throw SceneError(path: here + ".id", message: "falta `id` (texto não vazio)") }
        guard id.count <= limits.maxIDLength else { throw SceneError(path: here + ".id", message: "`id` com \(id.count) caracteres passa do limite de \(limits.maxIDLength)") }
        var rec = EntityRecord(id: id)
        if let v = o["name"] { guard case .string(let s) = v else { throw SceneError(path: "\(id)/name", message: "`name` precisa ser texto") }; rec.name = s }
        if let v = o["parent"] {
            switch v {
            case .string(let s): rec.parent = s
            case .null: rec.parent = nil
            default: throw SceneError(path: "\(id)/parent", message: "`parent` precisa ser o id do pai (texto)")
            }
        }
        if let c = o["components"] {
            guard case .object(let comps) = c else { throw SceneError(path: "\(id)/components", message: "precisa ser um objeto") }
            guard comps.count <= limits.maxComponentsPerEntity else {
                throw SceneError(path: "\(id)/components", message: "\(comps.count) componentes passam do limite de \(limits.maxComponentsPerEntity)")
            }
            for (k, v) in comps.members {
                guard case .object = v else { throw SceneError(path: "\(id)/\(k)", message: "o componente precisa ser um objeto de campos") }
            }
            rec.components = comps
        }
        for (k, v) in o.members where !["id", "name", "parent", "components"].contains(k) { rec.extra[k] = v }
        return rec
    }

    // MARK: escrita

    /// Escrita canônica (ADR 0009): chaves na ordem de declaração do registro, **padrões omitidos**,
    /// números na menor forma exata, folhas em uma linha. Desconhecidos são preservados.
    public func write(registry: ComponentRegistry) -> [UInt8] {
        Array(text(registry: registry).utf8)
    }

    public func text(registry: ComponentRegistry) -> String {
        JSONWriter(policy: .hybridCount(registry.leafFieldNames.union(Self.leafKeys), maxScalars: 4)).text(json(registry: registry))
    }

    /// Chaves fixas do formato que são folhas.
    static let leafKeys: Set<String> = ["uid", "path"]

    public func json(registry: ComponentRegistry) -> JSONValue {
        var o = JSONObject()
        o["kind"] = .string(kind)
        o["version"] = .int(Int64(version))
        if let uid { o["uid"] = .string(uid) }
        if let name { o["name"] = .string(name) }
        if !dependencies.isEmpty { o["dependencies"] = .array(dependencies.map(\.json)) }
        for (k, v) in extra.members where k != "entities" { o[k] = v }
        if kind == "scene" {
            o["entities"] = .array(entities.map { entityJSON($0, registry: registry) })
        } else if let e = extra["entities"] {
            o["entities"] = e
        }
        return .object(o)
    }

    private func entityJSON(_ e: EntityRecord, registry: ComponentRegistry) -> JSONValue {
        var o = JSONObject()
        o["id"] = .string(e.id)
        if let n = e.name { o["name"] = .string(n) }
        if let p = e.parent { o["parent"] = .string(p) }
        for (k, v) in e.extra.members { o[k] = v }
        if e.components.count > 0 {
            var c = JSONObject()
            for (name, data) in e.components.members {
                if let d = registry.descriptor(named: name), case .object(let fields) = data {
                    c[d.name] = .object(Self.canonical(fields, for: d))   // alias vira o nome canônico
                } else {
                    c[name] = data
                }
            }
            o["components"] = .object(c)
        }
        return .object(o)
    }

    /// Campos do componente **com os padrões preenchidos** (o inverso de omitir): serve a quem lê o arquivo
    /// e precisa de todos os valores (exportadores, inspetor).
    public static func canonicalFields(_ fields: JSONObject, for d: ComponentDescriptor) -> JSONObject {
        var out = JSONObject()
        for f in d.fields { out[f.name] = fields[f.name] ?? f.defaultValue.json }
        for (k, v) in fields.members where d.fieldIndex(k) == nil { out[k] = v }
        return out
    }

    static func canonical(_ fields: JSONObject, for d: ComponentDescriptor) -> JSONObject {
        var out = JSONObject()
        for f in d.fields {
            guard let raw = fields[f.name] else { continue }
            if let parsed = f.parse(raw) {
                if parsed != f.defaultValue { out[f.name] = f.canonicalJSON(parsed, raw: raw) }
            } else {
                out[f.name] = raw   // inválido: preserva (o validador reclama)
            }
        }
        for (k, v) in fields.members where d.fieldIndex(k) == nil { out[k] = v }   // campos desconhecidos
        return out
    }
}

extension FieldDescriptor {
    /// Interpreta o JSON do arquivo conforme o tipo. `entityRef` no arquivo é o **ID** (texto), não um `Entity`.
    public func parse(_ raw: JSONValue) -> FieldValue? {
        switch type {
        case .entityRef:
            switch raw {
            case .null: return .entityRef(nil)
            case .string, .object: return .string("\(raw)")   // forma válida; a resolução é a 2ª passada
            default: return nil
            }
        case .enumeration:
            guard case .string(let s) = raw, enumCases.contains(s) else { return nil }
            return .string(s)
        default:
            return FieldValue(json: raw, as: type)
        }
    }

    func canonicalJSON(_ v: FieldValue, raw: JSONValue) -> JSONValue {
        type == .entityRef ? raw : v.json
    }
}

extension ComponentRegistry {
    /// Nomes de campo que ficam sempre em uma linha (vetores, cores, referências).
    public var leafFieldNames: Set<String> {
        var s: Set<String> = []
        for d in descriptors { for f in d.fields where [.vec2, .color, .entityRef, .assetRef].contains(f.type) { s.insert(f.name) } }
        return s
    }
}
