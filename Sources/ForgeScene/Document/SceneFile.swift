// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Entidade como está no arquivo: dados em JSON, **nada se perde** (componentes e chaves desconhecidos ficam).
public struct EntityRecord: Equatable, Sendable {
    public var id: String
    public var name: String?
    public var parent: String?
    /// Chaves desconhecidas da entidade (ex.: `prefab`, `editor`), na ordem do arquivo.
    public var extra: JSONObject
    /// `nome do componente → objeto de campos`, na ordem do arquivo.
    public var components: JSONObject

    public init(id: String, name: String? = nil, parent: String? = nil, extra: JSONObject = JSONObject(), components: JSONObject = JSONObject()) {
        self.id = id; self.name = name; self.parent = parent; self.extra = extra; self.components = components
    }
}

/// O documento do editor (ADR 0012): lista plana em pré-ordem, índice por ID, `revision` que sobe a cada mutação.
public struct SceneFile: Equatable, Sendable {
    public static let knownKinds: Set<String> = ["scene", "resource", "project"]

    public var kind: String
    public var version: Int
    public var uid: String?
    public var name: String?
    public var dependencies: [AssetRef]
    /// Chaves do topo que o Forge não conhece (`editor`, `resources`…), na ordem do arquivo.
    public var extra: JSONObject
    public private(set) var entities: [EntityRecord]
    public private(set) var revision = 0
    private var index: [String: Int]

    public init(kind: String = "scene", version: Int = SceneFormat.currentVersion, uid: String? = nil, name: String? = nil,
                dependencies: [AssetRef] = [], extra: JSONObject = JSONObject(), entities: [EntityRecord] = []) {
        self.kind = kind; self.version = version; self.uid = uid; self.name = name
        self.dependencies = dependencies; self.extra = extra; self.entities = entities
        index = [:]
        reindex()
    }

    /// `revision` não faz parte da igualdade: duas cenas com o mesmo conteúdo são iguais.
    public static func == (a: SceneFile, b: SceneFile) -> Bool {
        a.kind == b.kind && a.version == b.version && a.uid == b.uid && a.name == b.name && a.dependencies == b.dependencies
            && a.extra == b.extra && a.entities == b.entities
    }

    private mutating func reindex() {
        index = [:]
        index.reserveCapacity(entities.count)
        for (i, e) in entities.enumerated() { index[e.id] = i }   // com ID duplicado vale o último; o validador reclama
    }

    // MARK: consulta

    public func indexOf(_ id: String) -> Int? { index[id] }
    public func entity(_ id: String) -> EntityRecord? { index[id].map { entities[$0] } }
    public func contains(_ id: String) -> Bool { index[id] != nil }

    /// IDs dos filhos diretos, na ordem dos irmãos.
    public func children(of id: String?) -> [String] { entities.filter { $0.parent == id }.map(\.id) }

    /// IDs da subárvore (o próprio `id` primeiro), em pré-ordem.
    public func subtree(of id: String) -> [String] {
        var childrenByParent: [String: [String]] = [:]
        for e in entities { if let p = e.parent { childrenByParent[p, default: []].append(e.id) } }
        var out: [String] = [], stack = [id], seen: Set<String> = []
        while let cur = stack.popLast() {
            guard seen.insert(cur).inserted else { continue }   // ciclo: não entra em laço
            out.append(cur)
            stack.append(contentsOf: (childrenByParent[cur] ?? []).reversed())
        }
        return out
    }

    // MARK: mutação (cada uma sobe `revision`)

    public enum EditError: Error, Equatable {
        case duplicateID(String), unknownEntity(String), unknownParent(String), cycle(String), indexOutOfRange(Int)
    }

    /// Sem `position`, entra como **último filho** do pai (ou no fim, se for raiz), mantendo a pré-ordem.
    public mutating func insert(_ entity: EntityRecord, at position: Int? = nil) throws {
        guard index[entity.id] == nil else { throw EditError.duplicateID(entity.id) }
        if let p = entity.parent, index[p] == nil { throw EditError.unknownParent(p) }
        // sem posição: último filho do pai (depois do último descendente), para manter a subárvore contígua (ADR 0006)
        let at: Int
        if let position { at = position } else if let p = entity.parent, let pi = index[p] { at = pi + subtree(of: p).count } else { at = entities.count }
        guard (0...entities.count).contains(at) else { throw EditError.indexOutOfRange(at) }
        entities.insert(entity, at: at)
        reindex(); revision += 1
    }

    /// Remove só a entidade (os filhos ficam órfãos: use `removeSubtree`). Devolve a posição onde estava.
    @discardableResult
    public mutating func remove(_ id: String) throws -> (entity: EntityRecord, position: Int) {
        guard let i = index[id] else { throw EditError.unknownEntity(id) }
        let e = entities.remove(at: i)
        reindex(); revision += 1
        return (e, i)
    }

    /// Remove a entidade e todos os descendentes; devolve-os em pré-ordem com a posição do primeiro.
    public mutating func removeSubtree(_ id: String) throws -> (entities: [EntityRecord], position: Int) {
        guard let first = index[id] else { throw EditError.unknownEntity(id) }
        let ids = Set(subtree(of: id))
        let removed = entities.filter { ids.contains($0.id) }
        entities.removeAll { ids.contains($0.id) }
        reindex(); revision += 1
        return (removed, first)
    }

    /// Altera uma entidade no lugar. O `id` não pode mudar por aqui (use `rename`).
    public mutating func update(_ id: String, _ body: (inout EntityRecord) throws -> Void) throws {
        guard let i = index[id] else { throw EditError.unknownEntity(id) }
        var e = entities[i]
        try body(&e)
        precondition(e.id == id, "o id não muda por update(_:)")
        entities[i] = e
        revision += 1
    }

    /// Muda o pai e a posição entre os irmãos: coloca a entidade (e a subárvore) logo depois do
    /// `sibling` indicado (ou como primeira filha se `after == nil`), mantendo a pré-ordem.
    public mutating func move(_ id: String, toParent parent: String?, after sibling: String?) throws {
        guard index[id] != nil else { throw EditError.unknownEntity(id) }
        if let p = parent {
            guard index[p] != nil else { throw EditError.unknownParent(p) }
            if subtree(of: id).contains(p) { throw EditError.cycle(id) }
        }
        if let s = sibling, entity(s)?.parent != parent { throw EditError.unknownEntity(s) }
        let ids = subtree(of: id)
        let idSet = Set(ids)
        let moving = entities.filter { idSet.contains($0.id) }
        entities.removeAll { idSet.contains($0.id) }
        reindex()
        var m = moving
        m[0].parent = parent
        // posição de inserção: depois do último descendente do irmão (ou logo depois do pai / início)
        var at: Int
        if let s = sibling, let si = index[s] {
            at = si + subtree(of: s).count
        } else if let p = parent, let pi = index[p] {
            at = pi + 1
        } else {
            at = 0
        }
        at = min(at, entities.count)
        entities.insert(contentsOf: m, at: at)
        reindex(); revision += 1
    }

    /// Reescreve o ID de uma entidade e todas as referências a ele em `parent`.
    /// (Referências `EntityRef` dentro de componentes são tratadas pela camada de registro.)
    public mutating func rename(_ id: String, to newID: String) throws {
        guard let i = index[id] else { throw EditError.unknownEntity(id) }
        guard index[newID] == nil else { throw EditError.duplicateID(newID) }
        entities[i].id = newID
        for k in entities.indices where entities[k].parent == id { entities[k].parent = newID }
        reindex(); revision += 1
    }

    public mutating func setHeader(_ body: (inout SceneFile) -> Void) {
        let r = revision
        body(&self)
        revision = r + 1
    }
}
