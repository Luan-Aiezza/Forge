// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Collects every problem in the file, each reported with a stable-ID path.
public struct SceneValidator: Sendable {
    public var registry: ComponentRegistry
    /// In strict mode unknown components and fields are errors; otherwise warnings (and they are preserved).
    public var strict = false
    public var limits = SceneLimits.default

    public init(registry: ComponentRegistry, strict: Bool = false) { self.registry = registry; self.strict = strict }

    // swiftlint:disable:next cyclomatic_complexity
    public func validate(_ scene: SceneFile) -> [Diagnostic] {
        var out: [Diagnostic] = []
        let unknown: Severity = strict ? .error : .warning

        if let uid = scene.uid, !AssetRef.isValidUID(uid) { out.append(.init(.error, "$.uid", "invalid UID: \"\(uid)\" (expected uid:// + 10 characters a-z0-9)")) }
        for (i, d) in scene.dependencies.enumerated() {
            if let uid = d.uid, !AssetRef.isValidUID(uid) { out.append(.init(.error, "$.dependencies[\(i)]", "invalid UID: \"\(uid)\"")) }
            if !AssetRef.isValidPath(d.path) { out.append(.init(.error, "$.dependencies[\(i)]", "invalid path: \"\(d.path)\" (must be root-relative, no `..`)")) }
        }
        if scene.entities.count > limits.maxEntities { out.append(.init(.error, "$.entities", "more than \(limits.maxEntities) entities")) }

        // Unique IDs
        var seen: [String: Int] = [:]
        for (i, e) in scene.entities.enumerated() {
            if let first = seen[e.id] { out.append(.init(.error, e.id, "duplicate id (positions \(first) and \(i))")) } else { seen[e.id] = i }
        }
        // Parent exists, parent comes before child (pre-order), no cycles
        for (i, e) in scene.entities.enumerated() {
            guard let p = e.parent else { continue }
            if p == e.id { out.append(.init(.error, e.id, "is its own parent")); continue }
            guard let pi = seen[p] else { out.append(.init(.error, e.id, "parent \"\(p)\" does not exist")); continue }
            if pi > i { out.append(.init(.error, e.id, "parent \"\(p)\" appears after its child (the list must be in pre-order)")) }
        }
        out += cycles(scene, seen)
        // Unique names among siblings
        var names: [String: String] = [:]
        for e in scene.entities {
            guard let n = e.name else { continue }
            let key = (e.parent ?? "\u{0}") + "\u{1}" + n
            if let other = names[key] { out.append(.init(.warning, e.id, "name \"\(n)\" duplicates the name of \"\(other)\" among siblings")) } else { names[key] = e.id }
        }
        // Components and fields
        for e in scene.entities {
            for (cname, data) in e.components.members {
                let cpath = "\(e.id)/\(cname)"
                guard let d = registry.descriptor(named: cname) else {
                    out.append(.init(unknown, cpath, "unknown component (preserved, but not validated)")); continue
                }
                if cname != d.name { out.append(.init(.info, cpath, "old name; the current name is \"\(d.name)\" (will be rewritten)")) }
                guard case .object(let fields) = data else { out.append(.init(.error, cpath, "component must be an object")); continue }
                for (fname, raw) in fields.members {
                    let fpath = "\(cpath)/\(fname)"
                    guard let fi = d.fieldIndex(fname) else { out.append(.init(unknown, fpath, "unknown field")); continue }
                    let f = d.fields[fi]
                    guard let parsed = f.parse(raw) else {
                        out.append(.init(.error, fpath, "value is not \(f.type.rawValue)\(f.type == .enumeration ? " (cases: \(f.enumCases.joined(separator: ", ")))" : "")")); continue
                    }
                    if f.type == .entityRef, case .string = parsed { out += entityRefDiagnostics(raw, at: fpath, seen: seen) }
                    if f.type == .assetRef, case .assetRef(let a) = parsed, !a.isNone {
                        if !AssetRef.isValidPath(a.path) { out.append(.init(.error, fpath, "invalid asset path: \"\(a.path)\"")) }
                        if let u = a.uid, !AssetRef.isValidUID(u) { out.append(.init(.error, fpath, "invalid asset UID: \"\(u)\"")) }
                    }
                    if case .float(let v) = parsed {
                        if let lo = f.options.min, Double(v) < lo { out.append(.init(.warning, fpath, "\(v) below minimum \(lo)")) }
                        if let hi = f.options.max, Double(v) > hi { out.append(.init(.warning, fpath, "\(v) above maximum \(hi)")) }
                    }
                }
            }
        }
        return out
    }

    private func entityRefDiagnostics(_ raw: JSONValue, at path: String, seen: [String: Int]) -> [Diagnostic] {
        switch raw {
        case .string(let id): return seen[id] == nil ? [.init(.error, path, "reference to \"\(id)\", which does not exist (MissingRef)")] : []
        case .object(let o):
            guard case .string(let inst)? = o["instance"], case .string? = o["entity"] else {
                return [.init(.error, path, "prefab reference needs { \"instance\", \"entity\" }")]
            }
            return seen[inst] == nil ? [.init(.error, path, "instance \"\(inst)\" does not exist")] : []
        default: return []
        }
    }

    private func cycles(_ scene: SceneFile, _ seen: [String: Int]) -> [Diagnostic] {
        var out: [Diagnostic] = []
        var state: [String: Int] = [:]   // 1 = visiting, 2 = done
        for e in scene.entities {
            var chain: [String] = []
            var cur: String? = e.id
            while let c = cur, state[c] != 2 {
                if state[c] == 1 {
                    if let start = chain.firstIndex(of: c) { out.append(.init(.error, c, "hierarchy cycle: \((chain[start...] + [c]).joined(separator: " → "))")) }
                    break
                }
                state[c] = 1; chain.append(c)
                cur = seen[c].flatMap { scene.entities[$0].parent }
                if let p = cur, p == c { break }
            }
            for c in chain { state[c] = 2 }
        }
        return out
    }
}
