// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Cabeçalho do documento (tudo menos as entidades), para `setHeader` e `diff`.
public struct SceneHeader: Equatable, Sendable {
    public var kind: String, version: Int, uid: String?, name: String?, dependencies: [AssetRef], extra: JSONObject
    public init(_ s: SceneFile) { kind = s.kind; version = s.version; uid = s.uid; name = s.name; dependencies = s.dependencies; extra = s.extra }
}

/// Comando de edição **inversível e serializável** (ADR 0012). `apply` devolve o comando inverso, já com o
/// estado antigo capturado; desfazer é aplicar o inverso. É o mesmo vocabulário do live edit e do `diff`.
public indirect enum EditCommand: Equatable, Sendable {
    /// `value == nil` remove o campo (volta ao padrão).
    case setField(entity: String, component: String, field: String, value: JSONValue?)
    /// Troca os dados de **um** componente inteiro (preserva a ordem das chaves; inverso exato de remover um campo).
    case replaceComponent(entity: String, component: String, data: JSONObject)
    case setComponents(entity: String, JSONObject)
    case addComponent(entity: String, component: String, data: JSONObject, index: Int?)
    case removeComponent(entity: String, component: String)
    case setMeta(entity: String, name: String?, extra: JSONObject)
    case spawn(EntityRecord, index: Int?)
    /// Devolve uma subárvore removida, com os mesmos IDs, na posição original (tombstone do `destroy`).
    case restore([EntityRecord], index: Int)
    /// Remove a entidade e a subárvore.
    case destroy(entity: String)
    case reparent(entity: String, parent: String?, after: String?)
    case rename(entity: String, to: String)
    case setHeader(SceneHeader)
    case batch([EditCommand])

    public enum Failure: Error, Equatable {
        case unknownEntity(String), unknownComponent(entity: String, component: String), duplicateComponent(entity: String, component: String)
        case scene(SceneFile.EditError)
        case malformed(String)
    }

    /// Aplica e devolve o inverso. Em `batch`, se um passo falha os anteriores são desfeitos (tudo ou nada).
    @discardableResult
    public func apply(to scene: inout SceneFile, registry: ComponentRegistry? = nil) throws -> EditCommand {
        func need(_ id: String) throws -> EntityRecord {
            guard let e = scene.entity(id) else { throw Failure.unknownEntity(id) }
            return e
        }
        func wrap<T>(_ body: () throws -> T) throws -> T {
            do { return try body() } catch let e as SceneFile.EditError { throw Failure.scene(e) }
        }
        switch self {
        case .setField(let id, let comp, let field, let value):
            let e = try need(id)
            guard case .object(var fields)? = e.components[comp] else { throw Failure.unknownComponent(entity: id, component: comp) }
            let old = fields[field]
            let before = fields
            fields[field] = value
            try wrap { try scene.update(id) { $0.components[comp] = .object(fields) } }
            // remover um campo perde a posição da chave: o inverso restaura o componente inteiro
            if value == nil, old != nil { return .replaceComponent(entity: id, component: comp, data: before) }
            return .setField(entity: id, component: comp, field: field, value: old)

        case .replaceComponent(let id, let comp, let data):
            let e = try need(id)
            guard case .object(let old)? = e.components[comp] else { throw Failure.unknownComponent(entity: id, component: comp) }
            try wrap { try scene.update(id) { $0.components[comp] = .object(data) } }
            return .replaceComponent(entity: id, component: comp, data: old)

        case .setComponents(let id, let comps):
            let old = try need(id).components
            try wrap { try scene.update(id) { $0.components = comps } }
            return .setComponents(entity: id, old)

        case .addComponent(let id, let comp, let data, let index):
            let e = try need(id)
            if e.components[comp] != nil { throw Failure.duplicateComponent(entity: id, component: comp) }
            try wrap { try scene.update(id) { $0.components = $0.components.inserting(comp, .object(data), at: index) } }
            return .removeComponent(entity: id, component: comp)

        case .removeComponent(let id, let comp):
            let e = try need(id)
            guard case .object(let data)? = e.components[comp] else { throw Failure.unknownComponent(entity: id, component: comp) }
            let at = e.components.keys.firstIndex(of: comp)
            try wrap { try scene.update(id) { $0.components[comp] = nil } }
            return .addComponent(entity: id, component: comp, data: data, index: at)

        case .setMeta(let id, let name, let extra):
            let e = try need(id)
            try wrap { try scene.update(id) { $0.name = name; $0.extra = extra } }
            return .setMeta(entity: id, name: e.name, extra: e.extra)

        case .spawn(let rec, let index):
            try wrap { try scene.insert(rec, at: index) }
            return .destroy(entity: rec.id)

        case .restore(let recs, let index):
            guard let first = recs.first else { return .batch([]) }
            // pré-ordem: o pai de cada um já está no documento ou veio antes na lista
            var inserted = 0
            do {
                for (k, r) in recs.enumerated() { try scene.insert(r, at: index + k); inserted += 1 }
            } catch let e as SceneFile.EditError {
                for r in recs.prefix(inserted).reversed() { _ = try? scene.remove(r.id) }
                throw Failure.scene(e)
            }
            return .destroy(entity: first.id)

        case .destroy(let id):
            _ = try need(id)
            let (removed, pos) = try wrap { try scene.removeSubtree(id) }
            return .restore(removed, index: pos)

        case .reparent(let id, let parent, let after):
            let e = try need(id)
            let siblings = scene.children(of: e.parent)
            let prev = siblings.firstIndex(of: id).flatMap { $0 > 0 ? siblings[$0 - 1] : nil }
            try wrap { try scene.move(id, toParent: parent, after: after) }
            return .reparent(entity: id, parent: e.parent, after: prev)

        case .rename(let id, let new):
            _ = try need(id)
            try wrap { try scene.rename(id, to: new) }
            if let registry { Self.rewriteRefs(in: &scene, from: id, to: new, registry: registry) }
            return .rename(entity: new, to: id)

        case .setHeader(let h):
            let old = SceneHeader(scene)
            scene.setHeader { s in
                s.kind = h.kind; s.version = h.version; s.uid = h.uid; s.name = h.name; s.dependencies = h.dependencies; s.extra = h.extra
            }
            return .setHeader(old)

        case .batch(let list):
            var inverses: [EditCommand] = []
            for c in list {
                do { inverses.append(try c.apply(to: &scene, registry: registry)) } catch {
                    for inv in inverses.reversed() { _ = try? inv.apply(to: &scene, registry: registry) }
                    throw error
                }
            }
            return .batch(inverses.reversed())
        }
    }

    /// `EntityRef` em campos (texto com o id) que apontavam para `old` passam a apontar para `new`.
    private static func rewriteRefs(in scene: inout SceneFile, from old: String, to new: String, registry: ComponentRegistry) {
        for e in scene.entities {
            var changed = e.components
            var dirty = false
            for (cname, data) in e.components.members {
                guard let d = registry.descriptor(named: cname), case .object(var fields) = data else { continue }
                for f in d.fields where f.type == .entityRef {
                    if case .string(let s)? = fields[f.name], s == old { fields[f.name] = .string(new); dirty = true }
                }
                changed[cname] = .object(fields)
            }
            if dirty { try? scene.update(e.id) { $0.components = changed } }
        }
    }
}

extension JSONObject {
    /// Cópia com `key` inserida na posição `index` (ou no fim). Se já existe, só troca o valor.
    func inserting(_ key: String, _ value: JSONValue, at index: Int?) -> JSONObject {
        var pairs = members.map { ($0.key, $0.value) }
        if let i = pairs.firstIndex(where: { $0.0 == key }) { pairs[i].1 = value } else { pairs.insert((key, value), at: min(max(0, index ?? pairs.count), pairs.count)) }
        return JSONObject(pairs)
    }
}

// MARK: - Serialização (live edit, histórico em disco)

extension EditCommand {
    public static let protocolVersion = 1

    public var json: JSONValue {
        func o(_ op: String, _ rest: [(String, JSONValue)]) -> JSONValue { .object(JSONObject([("op", .string(op))] + rest)) }
        func opt(_ s: String?) -> JSONValue { s.map { .string($0) } ?? .null }
        switch self {
        case .setField(let e, let c, let f, let v): return o("setField", [("entity", .string(e)), ("component", .string(c)), ("field", .string(f))] + (v.map { [("value", $0)] } ?? []))
        case .replaceComponent(let e, let c, let d): return o("replaceComponent", [("entity", .string(e)), ("component", .string(c)), ("data", .object(d))])
        case .setComponents(let e, let c): return o("setComponents", [("entity", .string(e)), ("components", .object(c))])
        case .addComponent(let e, let c, let d, let i):
            let index: [(String, JSONValue)] = i.map { [("index", .int(Int64($0)))] } ?? []
            return o("addComponent", [("entity", .string(e)), ("component", .string(c)), ("data", .object(d))] + index)
        case .removeComponent(let e, let c): return o("removeComponent", [("entity", .string(e)), ("component", .string(c))])
        case .setMeta(let e, let n, let x): return o("setMeta", [("entity", .string(e)), ("name", opt(n)), ("extra", .object(x))])
        case .spawn(let r, let i): return o("spawn", [("record", Self.recordJSON(r))] + (i.map { [("index", .int(Int64($0)))] } ?? []))
        case .restore(let rs, let i): return o("restore", [("records", .array(rs.map(Self.recordJSON))), ("index", .int(Int64(i)))])
        case .destroy(let e): return o("destroy", [("entity", .string(e))])
        case .reparent(let e, let p, let a): return o("reparent", [("entity", .string(e)), ("parent", opt(p)), ("after", opt(a))])
        case .rename(let e, let n): return o("rename", [("entity", .string(e)), ("to", .string(n))])
        case .setHeader(let h):
            return o("setHeader", [("kind", .string(h.kind)), ("version", .int(Int64(h.version))), ("uid", opt(h.uid)), ("name", opt(h.name)),
                                   ("dependencies", .array(h.dependencies.map(\.json))), ("extra", .object(h.extra))])
        case .batch(let l): return o("batch", [("ops", .array(l.map(\.json)))])
        }
    }

    static func recordJSON(_ r: EntityRecord) -> JSONValue {
        .object(JSONObject([("id", .string(r.id)), ("name", r.name.map { .string($0) } ?? .null), ("parent", r.parent.map { .string($0) } ?? .null),
                            ("extra", .object(r.extra)), ("components", .object(r.components))]))
    }

    public init(json: JSONValue) throws {
        guard case .object(let o) = json, case .string(let op)? = o["op"] else { throw Failure.malformed("comando sem `op`") }
        func str(_ k: String) throws -> String { guard case .string(let s)? = o[k] else { throw Failure.malformed("\(op): falta `\(k)`") }; return s }
        func optStr(_ k: String) throws -> String? {
            switch o[k] { case nil, .null?: return nil; case .string(let s)?: return s; default: throw Failure.malformed("\(op): `\(k)` precisa ser texto ou null") }
        }
        func obj(_ k: String) throws -> JSONObject { guard case .object(let x)? = o[k] else { throw Failure.malformed("\(op): falta `\(k)` (objeto)") }; return x }
        func idx(_ k: String) throws -> Int? {
            switch o[k] {
            case nil: return nil
            case .number(let n)?:
                guard let i = n.int64, let v = Int(exactly: i) else { fallthrough }
                return v
            default: throw Failure.malformed("\(op): `\(k)` precisa ser inteiro")
            }
        }
        func record(_ j: JSONValue) throws -> EntityRecord {
            guard case .object(let r) = j, case .string(let id)? = r["id"],
                  case .object(let comps)? = r["components"], case .object(let extra)? = r["extra"] else {
                throw Failure.malformed("\(op): registro inválido")
            }
            var rec = EntityRecord(id: id, extra: extra, components: comps)
            if case .string(let n)? = r["name"] { rec.name = n }
            if case .string(let p)? = r["parent"] { rec.parent = p }
            return rec
        }
        switch op {
        case "setField": self = .setField(entity: try str("entity"), component: try str("component"), field: try str("field"), value: o["value"])
        case "replaceComponent": self = .replaceComponent(entity: try str("entity"), component: try str("component"), data: try obj("data"))
        case "setComponents": self = .setComponents(entity: try str("entity"), try obj("components"))
        case "addComponent": self = .addComponent(entity: try str("entity"), component: try str("component"), data: try obj("data"), index: try idx("index"))
        case "removeComponent": self = .removeComponent(entity: try str("entity"), component: try str("component"))
        case "setMeta": self = .setMeta(entity: try str("entity"), name: try optStr("name"), extra: try obj("extra"))
        case "spawn": guard let r = o["record"] else { throw Failure.malformed("spawn: falta `record`") }; self = .spawn(try record(r), index: try idx("index"))
        case "restore":
            guard case .array(let l)? = o["records"], let i = try idx("index") else { throw Failure.malformed("restore: faltam `records`/`index`") }
            self = .restore(try l.map(record), index: i)
        case "destroy": self = .destroy(entity: try str("entity"))
        case "reparent": self = .reparent(entity: try str("entity"), parent: try optStr("parent"), after: try optStr("after"))
        case "rename": self = .rename(entity: try str("entity"), to: try str("to"))
        case "setHeader":
            guard case .number(let v)? = o["version"], let ver = v.int64.flatMap({ Int(exactly: $0) }), case .array(let ds)? = o["dependencies"] else { throw Failure.malformed("setHeader inválido") }
            let deps = try ds.map { j -> AssetRef in guard let a = AssetRef(json: j) else { throw Failure.malformed("setHeader: dependência inválida") }; return a }
            var h = SceneHeader(SceneFile())
            h.kind = try str("kind"); h.version = ver; h.uid = try optStr("uid"); h.name = try optStr("name"); h.dependencies = deps; h.extra = try obj("extra")
            self = .setHeader(h)
        case "batch":
            guard case .array(let l)? = o["ops"] else { throw Failure.malformed("batch: falta `ops`") }
            self = .batch(try l.map { try EditCommand(json: $0) })
        default: throw Failure.malformed("`op` desconhecida: \(op)")
        }
    }
}
