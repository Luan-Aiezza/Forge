// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// Node templates stored as files (`<project>/.forge/nodes/*.node.json`): the project adds to or **overrides** (same `id`)
/// the built-in templates. Format:
///
/// ```json
/// {"kind": "resource", "version": 1, "type": "nodeTemplate", "name": "Enemy",
///  "data": {"id": "enemy", "category": "My Nodes", "icon": "ant", "summary": "…", "godot": "CharacterBody2D", "tags": ["evil"],
///           "baseName": "Enemy", "components": {"transform": {}, "collider": {}, "characterBody": {}},
///           "children": [{"name": "Sprite", "components": {"transform": {}, "sprite": {}}}],
///           "signature": ["characterBody"]}}
/// ```
extension NodeCatalog {
    public static let projectFolder = ".forge/nodes"
    static let maxNodes = 256, maxDepth = 8

    /// Parses a template file. Errors are thrown as `SceneError`; warnings go to `diagnostics`.
    public static func parse(_ bytes: [UInt8], registry: ComponentRegistry = .standard()) throws -> (template: NodeTemplate, diagnostics: [Diagnostic]) {
        let file = try SceneFile.read(bytes)
        guard file.kind == "resource", case .string("nodeTemplate")? = file.extra["type"], case .object(let d)? = file.extra["data"] else {
            throw SceneError(path: "$", message: "not a node template (expected kind resource, type nodeTemplate)")
        }
        var diags: [Diagnostic] = []
        func str(_ k: String) -> String? { if case .string(let s)? = d[k], !s.isEmpty { s } else { nil } }
        guard let id = str("id"), id.count <= 64, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else {
            throw SceneError(path: "$.data.id", message: "`id` is required: ASCII letters, digits, `_` or `-` (up to 64)")
        }
        let name = file.name ?? str("name") ?? id
        func comps(_ v: JSONValue?, at path: String) throws -> [(String, JSONObject)] {
            guard let v else { return [] }
            guard case .object(let o) = v else { throw SceneError(path: path, message: "`components` must be an object") }
            return try o.members.map { k, val in
                guard case .object(let fields) = val else { throw SceneError(path: "\(path).\(k)", message: "a component must be an object of fields") }
                if registry.descriptor(named: k) == nil { diags.append(.init(.warning, "\(path).\(k)", "component unknown to this registry (preserved)")) }
                return (k, fields)
            }
        }
        var count = 0
        func child(_ v: JSONValue, path: String, depth: Int) throws -> NodeTemplate.Child {
            guard depth <= maxDepth else { throw SceneError(path: path, message: "children nested deeper than \(maxDepth) levels") }
            count += 1
            guard count <= maxNodes, case .object(let o) = v else { throw SceneError(path: path, message: "invalid child or template with more than \(maxNodes) nodes") }
            let n: String = { if case .string(let s)? = o["name"], !s.isEmpty { s } else { "Node" } }()
            var kids: [NodeTemplate.Child] = []
            if case .array(let a)? = o["children"] { kids = try a.enumerated().map { try child($0.element, path: "\(path).children[\($0.offset)]", depth: depth + 1) } }
            return NodeTemplate.Child(name: n, components: try comps(o["components"], at: path + ".components"), children: kids)
        }
        var children: [NodeTemplate.Child] = []
        if case .array(let a)? = d["children"] { children = try a.enumerated().map { try child($0.element, path: "$.data.children[\($0.offset)]", depth: 1) } }
        var tags: [String] = []
        if case .array(let a)? = d["tags"] { tags = a.compactMap { if case .string(let s) = $0 { s } else { nil } } }
        var signature: [String] = []
        if case .array(let a)? = d["signature"] { signature = a.compactMap { if case .string(let s) = $0 { s } else { nil } } }
        var t = NodeTemplate(id: id, name: name, category: str("category") ?? "Project", godotName: str("godot"), icon: str("icon") ?? "cube.transparent",
                             summary: str("summary") ?? "", tags: tags, baseName: str("baseName") ?? name, components: try comps(d["components"], at: "$.data.components"),
                             children: children, signature: signature)
        t.isBuiltIn = false
        // Validate with the scene validator (field types, ranges...): errors reject the template.
        var probe = SceneFile()
        func add(_ comps: [(String, JSONObject)], _ n: String, parent: String?, _ serial: inout Int) -> String {
            serial += 1
            let rec = EntityRecord(id: "n\(serial)", name: n, parent: parent, components: JSONObject(comps.map { ($0.0, .object($0.1)) }))
            try? probe.insert(rec)
            return rec.id
        }
        var serial = 0
        func walk(_ c: NodeTemplate.Child, parent: String) { let me = add(c.components, c.name, parent: parent, &serial); c.children.forEach { walk($0, parent: me) } }
        let root = add(t.components, t.baseName, parent: nil, &serial)
        t.children.forEach { walk($0, parent: root) }
        let problems = SceneValidator(registry: registry).validate(probe).filter { $0.severity == .error }
        if let first = problems.first { throw SceneError(path: first.path, message: "invalid template: \(first.message)") }
        return (t, diags)
    }

    /// Built-in catalog plus the project's templates. An unreadable or invalid file becomes a diagnostic and is skipped; on an `id`
    /// clash with a built-in or another file, the project's wins (the last file in alphabetical order).
    public static func load(projectRoot: URL, registry: ComponentRegistry = .standard()) -> NodeCatalog {
        var catalog = NodeCatalog()
        let dir = projectRoot.appendingPathComponent(projectFolder)
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasSuffix(".node.json") }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        for f in files {
            let rel = "\(projectFolder)/\(f.lastPathComponent)"
            guard let data = try? Data(contentsOf: f), data.count <= 1 << 20 else { catalog.diagnostics.append(.init(.error, rel, "unreadable or too large")); continue }
            do {
                let (t, diags) = try parse(Array(data), registry: registry)
                catalog.diagnostics += diags.map { Diagnostic($0.severity, "\(rel) \($0.path)", $0.message) }
                if let i = catalog.templates.firstIndex(where: { $0.id == t.id }) {
                    catalog.diagnostics.append(.init(.info, rel, "replaces template \"\(catalog.templates[i].name)\" (`\(t.id)`)"))
                    catalog.templates[i] = t
                } else {
                    catalog.templates.append(t)
                }
            } catch {
                catalog.diagnostics.append(.init(.error, rel, "\(error)"))
            }
        }
        return catalog
    }
}
