// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// An entity as stored in the file: raw JSON data, nothing is lost (unknown components and keys are kept).
public struct EntityRecord: Equatable, Sendable {
    public var id: String
    public var name: String?
    public var parent: String?
    /// Unknown entity keys (e.g. `prefab`, `editor`), in file order.
    public var extra: JSONObject
    /// Component name to field object, in file order.
    public var components: JSONObject

    public init(id: String, name: String? = nil, parent: String? = nil, extra: JSONObject = JSONObject(), components: JSONObject = JSONObject()) {
        self.id = id; self.name = name; self.parent = parent; self.extra = extra; self.components = components
    }
}

/// The editor document: a flat pre-order list, an ID index, and a `revision` bumped on every mutation.
public struct SceneFile: Equatable, Sendable {
    public static let knownKinds: Set<String> = ["scene", "resource", "project"]

    public var kind: String
    public var version: Int
    public var uid: String?
    public var name: String?
    public var dependencies: [AssetRef]
    /// Top-level keys Forge does not know (`editor`, `resources`, ...), in file order.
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

    /// `revision` is not part of equality: two scenes with the same content are equal.
    public static func == (a: SceneFile, b: SceneFile) -> Bool {
        a.kind == b.kind && a.version == b.version && a.uid == b.uid && a.name == b.name && a.dependencies == b.dependencies
            && a.extra == b.extra && a.entities == b.entities
    }

    private mutating func reindex() {
        index = [:]
        index.reserveCapacity(entities.count)
        for (i, e) in entities.enumerated() { index[e.id] = i }   // with duplicate IDs the last one wins; the validator reports it
    }

    // MARK: Queries

    public func indexOf(_ id: String) -> Int? { index[id] }
    public func entity(_ id: String) -> EntityRecord? { index[id].map { entities[$0] } }
    public func contains(_ id: String) -> Bool { index[id] != nil }

    /// IDs of the direct children, in sibling order.
    public func children(of id: String?) -> [String] { entities.filter { $0.parent == id }.map(\.id) }

    /// IDs of the subtree (`id` first), in pre-order.
    public func subtree(of id: String) -> [String] {
        var childrenByParent: [String: [String]] = [:]
        for e in entities { if let p = e.parent { childrenByParent[p, default: []].append(e.id) } }
        var out: [String] = [], stack = [id], seen: Set<String> = []
        while let cur = stack.popLast() {
            guard seen.insert(cur).inserted else { continue }   // cycle guard
            out.append(cur)
            stack.append(contentsOf: (childrenByParent[cur] ?? []).reversed())
        }
        return out
    }

    // MARK: Mutation (each bumps `revision`)

    public enum EditError: Error, Equatable {
        case duplicateID(String), unknownEntity(String), unknownParent(String), cycle(String), indexOutOfRange(Int)
    }

    /// Without `position`, inserts as the last child of the parent (or at the end for a root), keeping pre-order.
    public mutating func insert(_ entity: EntityRecord, at position: Int? = nil) throws {
        guard index[entity.id] == nil else { throw EditError.duplicateID(entity.id) }
        if let p = entity.parent, index[p] == nil { throw EditError.unknownParent(p) }
        // Keeping the subtree contiguous: the last child goes after the parent's last descendant
        let at: Int
        if let position { at = position } else if let p = entity.parent, let pi = index[p] { at = pi + subtree(of: p).count } else { at = entities.count }
        guard (0...entities.count).contains(at) else { throw EditError.indexOutOfRange(at) }
        entities.insert(entity, at: at)
        reindex(); revision += 1
    }

    /// Removes only the entity (children are orphaned; use `removeSubtree`). Returns its former position.
    @discardableResult
    public mutating func remove(_ id: String) throws -> (entity: EntityRecord, position: Int) {
        guard let i = index[id] else { throw EditError.unknownEntity(id) }
        let e = entities.remove(at: i)
        reindex(); revision += 1
        return (e, i)
    }

    /// Removes the entity and all descendants; returns them in pre-order with the position of the first.
    public mutating func removeSubtree(_ id: String) throws -> (entities: [EntityRecord], position: Int) {
        guard let first = index[id] else { throw EditError.unknownEntity(id) }
        let ids = Set(subtree(of: id))
        let removed = entities.filter { ids.contains($0.id) }
        entities.removeAll { ids.contains($0.id) }
        reindex(); revision += 1
        return (removed, first)
    }

    /// Mutates an entity in place. The `id` cannot change here (use `rename`).
    public mutating func update(_ id: String, _ body: (inout EntityRecord) throws -> Void) throws {
        guard let i = index[id] else { throw EditError.unknownEntity(id) }
        var e = entities[i]
        try body(&e)
        precondition(e.id == id, "update(_:) must not change the id")
        entities[i] = e
        revision += 1
    }

    /// Reparents and repositions among siblings: places the entity (and its subtree) right after
    /// `sibling` (or as the first child when `after == nil`), keeping pre-order.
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
        // Insert after the sibling's last descendant (or right after the parent / at the start)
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

    /// Rewrites an entity ID and every `parent` reference to it.
    /// `EntityRef` fields inside components are handled by the registry layer.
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
