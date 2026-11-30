// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Prefabs, overrides and scene inheritance, all built on a single "base + delta" model.
///
/// An entity with `"prefab": {uid, path}` is the instance root (it carries the instance id); the other
/// prefab entities get the id `instance/local`. A child's identity is the pair
/// `(instance id, local id)`, never a path. A scene may have a top-level `"base": {uid, path}` and
/// `"overrides": [...]`: same machinery, with the base as the first layer.
public struct PrefabResolver: Sendable {
    public typealias Loader = @Sendable (AssetRef) throws -> SceneFile

    public var registry: ComponentRegistry
    public var load: Loader
    public var strict = false
    public var maxDepth = 8

    public init(registry: ComponentRegistry, strict: Bool = false, load: @escaping Loader) {
        self.registry = registry; self.strict = strict; self.load = load
    }

    public struct Result: Sendable { public var scene: SceneFile; public var diagnostics: [Diagnostic] }

    /// Expands instances and inheritance into a flat scene (no unresolved `prefab`/`base`).
    /// Problems become diagnostics and never crash (cycle, depth, missing prefab or target).
    public func flatten(_ scene: SceneFile) -> Result {
        var diags: [Diagnostic] = []
        let entities = expand(scene, stack: [], depth: 0, diags: &diags)
        var out = scene
        out.extra["base"] = nil; out.extra["overrides"] = nil
        var flat = SceneFile(kind: out.kind, version: out.version, uid: out.uid, name: out.name, dependencies: out.dependencies, extra: out.extra)
        for e in entities { do { try flat.insert(e) } catch { diags.append(.init(.error, e.id, "could not insert into the flattened scene: \(error)")) } }
        return Result(scene: flat, diagnostics: diags)
    }

    // MARK: Expansion

    private func expand(_ scene: SceneFile, stack: [String], depth: Int, diags: inout [Diagnostic]) -> [EntityRecord] {
        var out: [EntityRecord] = []
        // Inheritance: the base is the first layer; top-level overrides act on it
        if let baseJSON = scene.extra["base"] {
            if let ref = AssetRef(json: baseJSON), let local = loadExpanded(ref, stack: stack, depth: depth, owner: "$.base", diags: &diags) {
                out = local
                if case .array(let ops)? = scene.extra["overrides"] { out = apply(ops, to: out, owner: "$", diags: &diags) }
            } else if AssetRef(json: baseJSON) == nil {
                diags.append(.init(.error, "$.base", "`base` must be { \"uid\", \"path\" }"))
            }
        }
        for r in scene.entities {
            guard let prefabJSON = r.extra["prefab"] else { out.append(r); continue }
            guard let ref = AssetRef(json: prefabJSON) else {
                diags.append(.init(.error, "\(r.id)/prefab", "must be { \"uid\", \"path\" }")); out.append(r); continue
            }
            guard var local = loadExpanded(ref, stack: stack, depth: depth, owner: r.id, diags: &diags), !local.isEmpty else {
                out.append(r); continue   // MissingPrefab: the entity stays and keeps `prefab` and `overrides`
            }
            if case .array(let ops)? = r.extra["overrides"] { local = apply(ops, to: local, owner: r.id, diags: &diags) }
            // Root: the instance's own components and name override the prefab root's
            local[0].name = r.name ?? local[0].name
            for (cn, data) in r.components.members {
                guard case .object(let inst) = data else { continue }
                if case .object(var cur)? = local[0].components[cn] { for (k, v) in inst.members { cur[k] = v }; local[0].components[cn] = .object(cur) } else { local[0].components[cn] = data }
            }
            for (k, v) in r.extra.members where k != "prefab" && k != "overrides" { local[0].extra[k] = v }
            out += rename(local, instance: r.id, parent: r.parent)
        }
        return out
    }

    private func loadExpanded(_ ref: AssetRef, stack: [String], depth: Int, owner: String, diags: inout [Diagnostic]) -> [EntityRecord]? {
        let sev: Severity = strict ? .error : .warning
        if stack.contains(ref.path) {
            diags.append(.init(.error, owner, "prefab cycle: \((stack + [ref.path]).joined(separator: " → "))")); return nil
        }
        if depth >= maxDepth { diags.append(.init(.error, owner, "nested prefabs exceed the limit of \(maxDepth)")); return nil }
        let prefab: SceneFile
        do { prefab = try load(ref) } catch {
            diags.append(.init(sev, owner, "MissingPrefab: \"\(ref.path)\" (\(error))")); return nil
        }
        return expand(prefab, stack: stack + [ref.path], depth: depth + 1, diags: &diags)
    }

    /// Local ids to global ones: the root becomes the instance; the rest become `instance/local`. Internal references follow.
    private func rename(_ local: [EntityRecord], instance: String, parent: String?) -> [EntityRecord] {
        let rootID = local[0].id
        func g(_ id: String) -> String { id == rootID ? instance : "\(instance)/\(id)" }
        return local.enumerated().map { i, e in
            var n = e
            n.id = g(e.id)
            n.parent = i == 0 ? parent : (e.parent.map(g) ?? instance)   // other prefab roots go under the instance
            for (cn, data) in e.components.members {
                guard let d = registry.descriptor(named: cn), case .object(var fields) = data else { continue }
                for f in d.fields where f.type == .entityRef {
                    if case .string(let s)? = fields[f.name] { fields[f.name] = .string(g(s)) }
                }
                n.components[cn] = .object(fields)
            }
            return n
        }
    }

    // MARK: Overrides to commands

    /// Target `{ "entity": "x" }` or `{ "instance": "i", "entity": "x" }` to a local id (`i/x` for a nested prefab).
    static func targetID(_ j: JSONValue?) -> String? {
        guard case .object(let o)? = j, case .string(let e)? = o["entity"] else { return nil }
        if case .string(let i)? = o["instance"] { return "\(i)/\(e)" }
        return e
    }

    private func apply(_ ops: [JSONValue], to local: [EntityRecord], owner: String, diags: inout [Diagnostic]) -> [EntityRecord] {
        let sev: Severity = strict ? .error : .warning
        var scene = SceneFile(entities: local)
        for (i, op) in ops.enumerated() {
            let here = "\(owner)/overrides[\(i)]"
            do {
                for cmd in try Self.commands(for: op, in: scene) { try cmd.apply(to: &scene, registry: registry) }
            } catch let e as OverrideError {
                diags.append(.init(e.isMissingTarget ? sev : .error, "\(owner)/\(e.target)", e.message + (e.isMissingTarget ? " (override preserved)" : "")))
            } catch {
                diags.append(.init(sev, here, "override not applied: \(error)"))
            }
        }
        return scene.entities
    }

    struct OverrideError: Error { var target: String; var message: String; var isMissingTarget = false }

    static func commands(for op: JSONValue, in scene: SceneFile) throws -> [EditCommand] {
        guard case .object(let o) = op, case .string(let kind)? = o["op"] else { throw OverrideError(target: "?", message: "override without `op`") }
        func target() throws -> String {
            guard let t = targetID(o["target"]) else { throw OverrideError(target: kind, message: "`target` must be { \"entity\": … }") }
            guard scene.contains(t) else { throw OverrideError(target: t, message: "override target does not exist in the prefab (MissingEntity)", isMissingTarget: true) }
            return t
        }
        func str(_ k: String) throws -> String { guard case .string(let s)? = o[k] else { throw OverrideError(target: kind, message: "missing `\(k)`") }; return s }
        switch kind {
        case "set", "unset":
            let t = try target()
            guard let p = FieldPath(try str("path")) else { throw OverrideError(target: t, message: "invalid `path`") }
            guard case .object(var fields)? = scene.entity(t)?.components[p.component] else {
                throw OverrideError(target: "\(t)/\(p.component)", message: "the component does not exist on the target", isMissingTarget: true)
            }
            var value: JSONValue? = kind == "set" ? o["value"] : nil
            if kind == "set", value == nil { throw OverrideError(target: t, message: "`set` needs `value`") }
            if let sub = p.sub {   // subfield: replaces one vector element
                guard case .array(var arr)? = fields[p.field], let idx = ["x": 0, "y": 1, "r": 0, "g": 1, "b": 2, "a": 3][sub], idx < arr.count, let v = value else {
                    throw OverrideError(target: "\(t)/\(p.component)/\(p.field)", message: "subfield \"\(sub)\" not applicable")
                }
                arr[idx] = v; value = .array(arr)
            }
            fields[p.field] = value
            return [.setField(entity: t, component: p.component, field: p.field, value: value)]
        case "addComponent":
            let t = try target()
            guard case .object(let data)? = o["value"] ?? .object(JSONObject()) else { throw OverrideError(target: t, message: "`value` must be an object") }
            return [.addComponent(entity: t, component: try str("component"), data: data, index: nil)]
        case "removeComponent": return [.removeComponent(entity: try target(), component: try str("component"))]
        case "addEntity":
            guard case .object(var rec)? = o["entity"], case .string(let id)? = rec["id"] else { throw OverrideError(target: kind, message: "`entity` needs an `id`") }
            let parent = targetID(o["parent"])
            if let p = parent, !scene.contains(p) { throw OverrideError(target: p, message: "addEntity parent does not exist (MissingEntity)", isMissingTarget: true) }
            rec["parent"] = nil
            var r = EntityRecord(id: id, parent: parent)
            if case .string(let n)? = rec["name"] { r.name = n }
            if case .object(let c)? = rec["components"] { r.components = c }
            return [.spawn(r, index: nil)]
        case "removeEntity": return [.destroy(entity: try target())]
        case "reorder":
            let t = try target()
            guard case .number(let n)? = o["index"], let idx = n.int64.flatMap({ Int(exactly: $0) }), idx >= 0 else { throw OverrideError(target: t, message: "`index` must be an integer ≥ 0") }
            let parent = o["parent"] != nil ? targetID(o["parent"]) : scene.entity(t)?.parent
            let sibs = scene.children(of: parent).filter { $0 != t }
            return [.reparent(entity: t, parent: parent, after: idx == 0 || sibs.isEmpty ? nil : sibs[min(idx, sibs.count) - 1])]
        case "setTags":
            let t = try target()
            guard case .array? = o["tags"] else { throw OverrideError(target: t, message: "`tags` must be an array") }
            var extra = scene.entity(t)?.extra ?? JSONObject()
            extra["tags"] = o["tags"]
            return [.setMeta(entity: t, name: scene.entity(t)?.name, extra: extra)]
        default: throw OverrideError(target: kind, message: "unknown operation: \(kind)")
        }
    }

    // MARK: Delta to overrides (the editor saves only what differs from the base)

    /// `base` and `edited` use prefab-local ids. Applying the result to `base` reproduces `edited`
    /// (key order inside components is not significant).
    public func makeOverrides(from base: SceneFile, to edited: SceneFile) -> [JSONValue] {
        func tgt(_ id: String) -> JSONValue { .object(JSONObject([("entity", .string(id))])) }
        var ops: [JSONValue] = []
        func op(_ kind: String, _ rest: [(String, JSONValue)]) { ops.append(.object(JSONObject([("op", .string(kind))] + rest))) }
        var cur = base
        for cmd in SceneFile.diff(from: base, to: edited) {
            switch cmd {
            case .setField(let e, let c, let f, let v):
                if let v { op("set", [("target", tgt(e)), ("path", .string("\(c).\(f)")), ("value", v)]) } else { op("unset", [("target", tgt(e)), ("path", .string("\(c).\(f)"))]) }
            case .replaceComponent(let e, let c, let data): ops += componentOps(e, c, old: cur.entity(e)?.components[c], new: .object(data))
            case .setComponents(let e, let comps):
                let old = cur.entity(e)?.components ?? JSONObject()
                for (name, _) in old.members where comps[name] == nil { op("removeComponent", [("target", tgt(e)), ("component", .string(name))]) }
                for (name, data) in comps.members { ops += componentOps(e, name, old: old[name], new: data) }
            case .addComponent(let e, let c, let d, _): op("addComponent", [("target", tgt(e)), ("component", .string(c)), ("value", .object(d))])
            case .removeComponent(let e, let c): op("removeComponent", [("target", tgt(e)), ("component", .string(c))])
            case .setMeta(let e, _, let extra): if let t = extra["tags"] { op("setTags", [("target", tgt(e)), ("tags", t)]) }
            case .spawn(let r, _):
                var ent = JSONObject([("id", .string(r.id))])
                if let n = r.name { ent["name"] = .string(n) }
                if r.components.count > 0 { ent["components"] = .object(r.components) }
                var rest: [(String, JSONValue)] = []
                if let p = r.parent { rest.append(("parent", tgt(p))) }
                op("addEntity", rest + [("entity", .object(ent))])
            case .destroy(let e): op("removeEntity", [("target", tgt(e))])
            case .reparent(let e, let p, let after):
                let sibs = (try? { () -> [String] in var t = cur; try cmd.apply(to: &t); return t.children(of: p) }()) ?? []
                var rest: [(String, JSONValue)] = [("target", tgt(e)), ("index", .int(Int64(sibs.firstIndex(of: e) ?? 0)))]
                if let p { rest.append(("parent", tgt(p))) }
                _ = after
                op("reorder", rest)
            default: break
            }
            _ = try? cmd.apply(to: &cur)
        }
        return ops
    }

    private func componentOps(_ e: String, _ c: String, old: JSONValue?, new: JSONValue) -> [JSONValue] {
        func tgt() -> JSONValue { .object(JSONObject([("entity", .string(e))])) }
        func mk(_ kind: String, _ rest: [(String, JSONValue)]) -> JSONValue { .object(JSONObject([("op", .string(kind))] + rest)) }
        guard case .object(let nf) = new else { return [] }
        guard case .object(let of)? = old else { return [mk("addComponent", [("target", tgt()), ("component", .string(c)), ("value", new)])] }
        var ops: [JSONValue] = []
        for k in of.keys where nf[k] == nil { ops.append(mk("unset", [("target", tgt()), ("path", .string("\(c).\(k)"))])) }
        for (k, v) in nf.members where of[k] != v { ops.append(mk("set", [("target", tgt()), ("path", .string("\(c).\(k)")), ("value", v)])) }
        return ops
    }
}
