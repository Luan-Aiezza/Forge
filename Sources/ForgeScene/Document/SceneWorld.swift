// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeJSON

/// Identidade de autoria da entidade no mundo de jogo (ID estável do arquivo + nome de exibição).
public struct SceneIdentity: Component, Equatable {
    public var id: String
    public var name: String?
    public init(id: String, name: String? = nil) { self.id = id; self.name = name }
}

/// Resultado de instanciar uma cena: o mapa ID ⇄ `Entity` (1.8) e o que não pôde ser aplicado.
public struct LoadedScene: Sendable {
    public var entityByID: [String: Entity] = [:]
    public var idByEntity: [Entity: String] = [:]
    public var roots: [Entity] = []
    public var diagnostics: [Diagnostic] = []
}

public enum SceneInstantiator {
    /// `SceneFile` → `World`. Nunca falha: o que não se aplica vira diagnóstico (componente desconhecido,
    /// valor inválido, referência ausente) e a entidade é criada mesmo assim. Componentes desconhecidos
    /// **não** vão para o `World`: ficam no `SceneFile` (que é o documento).
    public static func instantiate(_ scene: SceneFile, registry: ComponentRegistry, into world: inout World) -> LoadedScene {
        var loaded = LoadedScene()
        // 1ª passada: entidades, hierarquia e campos comuns
        var pendingRefs: [(entity: Entity, path: FieldPath, target: JSONValue, owner: String)] = []
        for rec in scene.entities {
            guard loaded.entityByID[rec.id] == nil else {
                loaded.diagnostics.append(.init(.error, rec.id, "id duplicado: entidade ignorada")); continue
            }
            let e = world.spawn(SceneIdentity(id: rec.id, name: rec.name))
            loaded.entityByID[rec.id] = e
            loaded.idByEntity[e] = rec.id
            if let p = rec.parent, let pe = loaded.entityByID[p] {
                world.setParent(e, to: pe)
            } else {
                if let p = rec.parent { loaded.diagnostics.append(.init(.error, rec.id, "pai \"\(p)\" não existe ou vem depois: entidade vira raiz")) }
                loaded.roots.append(e)
            }
            for (cname, data) in rec.components.members {
                guard let d = registry.descriptor(named: cname) else {
                    loaded.diagnostics.append(.init(.warning, "\(rec.id)/\(cname)", "componente desconhecido: não entra no mundo (preservado no arquivo)")); continue
                }
                guard case .object(let fields) = data else { continue }
                d.addDefault(&world, e)
                for (fname, raw) in fields.members {
                    let path = "\(rec.id)/\(d.name)/\(fname)"
                    guard let fi = d.fieldIndex(fname) else {
                        loaded.diagnostics.append(.init(.warning, path, "campo desconhecido ignorado")); continue
                    }
                    let f = d.fields[fi]
                    if f.type == .entityRef { if raw != .null { pendingRefs.append((e, FieldPath(component: d.name, field: fname), raw, rec.id)) }; continue }
                    guard let v = f.parse(raw) else { loaded.diagnostics.append(.init(.error, path, "valor inválido (esperado \(f.type.rawValue)): campo fica com o padrão")); continue }
                    if f.options.usage == .readOnly { continue }
                    do { try registry.set(FieldPath(component: d.name, field: fname), of: e, in: &world, to: v) } catch { loaded.diagnostics.append(.init(.error, path, "\(error)")) }
                }
            }
        }
        // 2ª passada: referências entre entidades
        for ref in pendingRefs {
            let path = "\(ref.owner)/\(ref.path.component)/\(ref.path.field)"
            guard case .string(let id) = ref.target else {
                loaded.diagnostics.append(.init(.warning, path, "referência de instância de prefab ainda não suportada no mundo")); continue
            }
            guard let target = loaded.entityByID[id] else {
                loaded.diagnostics.append(.init(.warning, path, "MissingRef: \"\(id)\" não existe; fica vazio")); continue
            }
            try? registry.set(ref.path, of: ref.entity, in: &world, to: .entityRef(target))
        }
        return loaded
    }
}

public enum SceneSnapshot {
    /// `World` → `SceneFile` de **jogo** (sem autoria): componentes registrados, na ordem da hierarquia.
    /// Perde, por definição: prefabs/overrides, componentes desconhecidos, metadados de editor e a ordem
    /// de chaves original. IDs vêm de `SceneIdentity`; sem ele, gera `e_` + índice em base 36 (determinístico).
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
