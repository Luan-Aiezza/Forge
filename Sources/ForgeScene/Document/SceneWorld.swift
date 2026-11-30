// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeJSON

/// Authoring identity of an entity in the game world (stable file ID plus display name).
public struct SceneIdentity: Component, Equatable {
    public var id: String
    public var name: String?
    public init(id: String, name: String? = nil) { self.id = id; self.name = name }
}

/// Result of instantiating a scene: the ID to `Entity` maps and whatever could not be applied.
public struct LoadedScene: Sendable {
    public var entityByID: [String: Entity] = [:]
    public var idByEntity: [Entity: String] = [:]
    public var roots: [Entity] = []
    public var diagnostics: [Diagnostic] = []
}

public enum SceneInstantiator {
    /// `SceneFile` to `World`. Never fails: anything that cannot be applied (unknown component, invalid value,
    /// missing reference) becomes a diagnostic and the entity is still created. Unknown components are not
    /// put in the `World`; they stay in the `SceneFile`, which is the document.
    public static func instantiate(_ scene: SceneFile, registry: ComponentRegistry, into world: inout World) -> LoadedScene {
        var loaded = LoadedScene()
        // First pass: entities, hierarchy and plain fields
        var pendingRefs: [(entity: Entity, path: FieldPath, target: JSONValue, owner: String)] = []
        for rec in scene.entities {
            guard loaded.entityByID[rec.id] == nil else {
                loaded.diagnostics.append(.init(.error, rec.id, "duplicate id: entity ignored")); continue
            }
            let e = world.spawn(SceneIdentity(id: rec.id, name: rec.name))
            loaded.entityByID[rec.id] = e
            loaded.idByEntity[e] = rec.id
            if let p = rec.parent, let pe = loaded.entityByID[p] {
                world.setParent(e, to: pe)
            } else {
                if let p = rec.parent { loaded.diagnostics.append(.init(.error, rec.id, "parent \"\(p)\" does not exist or comes later: entity becomes a root")) }
                loaded.roots.append(e)
            }
            for (cname, data) in rec.components.members {
                guard let d = registry.descriptor(named: cname) else {
                    loaded.diagnostics.append(.init(.warning, "\(rec.id)/\(cname)", "unknown component: not added to the world (preserved in the file)")); continue
                }
                guard case .object(let fields) = data else { continue }
                d.addDefault(&world, e)
                for (fname, raw) in fields.members {
                    let path = "\(rec.id)/\(d.name)/\(fname)"
                    guard let fi = d.fieldIndex(fname) else {
                        loaded.diagnostics.append(.init(.warning, path, "unknown field ignored")); continue
                    }
                    let f = d.fields[fi]
                    if f.type == .entityRef { if raw != .null { pendingRefs.append((e, FieldPath(component: d.name, field: fname), raw, rec.id)) }; continue }
                    guard let v = f.parse(raw) else { loaded.diagnostics.append(.init(.error, path, "invalid value (expected \(f.type.rawValue)): field keeps its default")); continue }
                    if f.options.usage == .readOnly { continue }
                    do { try registry.set(FieldPath(component: d.name, field: fname), of: e, in: &world, to: v) } catch { loaded.diagnostics.append(.init(.error, path, "\(error)")) }
                }
            }
        }
        // Second pass: references between entities
        for ref in pendingRefs {
            let path = "\(ref.owner)/\(ref.path.component)/\(ref.path.field)"
            guard case .string(let id) = ref.target else {
                loaded.diagnostics.append(.init(.warning, path, "prefab instance references are not yet supported in the world")); continue
            }
            guard let target = loaded.entityByID[id] else {
                loaded.diagnostics.append(.init(.warning, path, "MissingRef: \"\(id)\" does not exist; left empty")); continue
            }
            try? registry.set(ref.path, of: ref.entity, in: &world, to: .entityRef(target))
        }
        return loaded
    }
}

public enum SceneSnapshot {
    /// `World` to a runtime (non-authoring) `SceneFile`: registered components, in hierarchy order.
    /// Lossy by design: prefabs/overrides, unknown components, editor metadata and the original key order
    /// are dropped. IDs come from `SceneIdentity`; without it, generates `e_` + base-36 index (deterministic).
    public static func capture(_ world: World, registry: ComponentRegistry, name: String? = nil) -> SceneFile {
        var world = world
        var ids: [Entity: String] = [:]
        var order: [Entity] = world.treeOrder()
        let inTree = Set(order)
        world.forEachEntity { if !inTree.contains($0) { order.append($0) } }
        var used: Set<String> = []
        for e in order {
            var id = world.get(SceneIdentity.self, for: e)?.id ?? "e_" + String(e.index, radix: 36).leftPadded(to: 8)
            while !used.insert(id).inserted { id += "_" }
            ids[e] = id
        }
        var scene = SceneFile(name: name)
        for e in order {
            var rec = EntityRecord(id: ids[e]!)
            rec.name = world.get(SceneIdentity.self, for: e)?.name
            if let p = world.parent(of: e), let pid = ids[p] { rec.parent = pid }
            for d in registry.descriptors where d.hasComponent(world, e) {
                var fields = JSONObject()
                for (i, f) in d.fields.enumerated() where f.options.usage != .runtimeOnly && f.options.usage != .editorOnly {
                    guard let v = d.readField(world, e, i) else { continue }
                    if case .entityRef(let target) = v {
                        if let t = target, let tid = ids[t] { fields[f.name] = .string(tid) }
                    } else {
                        fields[f.name] = v.json
                    }
                }
                rec.components[d.name] = .object(fields)
            }
            try? scene.insert(rec)
        }
        return scene
    }
}

extension String {
    fileprivate func leftPadded(to n: Int) -> String { count >= n ? self : String(repeating: "0", count: n - count) + self }
}
