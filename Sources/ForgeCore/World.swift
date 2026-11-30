// Copyright © 2026 Luan Aiezza.

/// ECS world: entities plus one dense array per component type.
///
/// **Value semantics.** `World` is a struct; copying it is O(1) and yields an immutable snapshot
/// (copy-on-write per component type, on first write). This is how rendering receives a frame's
/// state while the simulation moves on to the next one.
///
/// **Mutation during iteration.** `update` closures get `inout` straight into the dense arrays, so
/// creating/destroying entities or adding/removing components from inside them violates access
/// exclusivity (the runtime reports it). Collect the changes and apply them afterwards, e.g. with
/// `Commands`.
public struct World: @unchecked Sendable {
    // @unchecked Sendable: `StorageBase` is a class, but it is only mutated after `writableStorage`
    // ensures this `World` is the sole owner (isKnownUniquelyReferenced), cloning if needed.

    private var generations: [UInt32] = []
    private var alive: [Bool] = []
    private var freeList: [UInt32] = []
    private var storages: [ObjectIdentifier: StorageBase] = [:]

    /// Number of live entities.
    public private(set) var entityCount = 0

    /// Limit of live or recyclable entities: the storages' sparse index is `Int32`.
    public static let maxEntities = Int(Int32.max)

    // Hierarchy state (see `Hierarchy.swift`). The version bumps on every change to `Parent` or
    // `ChildOrder`; the pre-order cache is rebuilt only when the version does not match.
    var hierarchyVersion: UInt64 = 0
    var hierarchyCache: HierarchyCache?
    var hierarchyLockDepth = 0

    public init() {}

    // MARK: - Entities

    @discardableResult
    public mutating func spawn() -> Entity {
        entityCount += 1
        if let index = freeList.popLast() {
            alive[Int(index)] = true
            return Entity(index: index, generation: generations[Int(index)])
        }
        precondition(generations.count < World.maxEntities, "World: limit of \(World.maxEntities) entities reached")
        let index = UInt32(generations.count)
        generations.append(0)
        alive.append(true)
        return Entity(index: index, generation: 0)
    }

    /// Creates an entity with components already attached: `world.spawn(Transform(), Sprite())`.
    @discardableResult
    public mutating func spawn<each C: Component>(_ components: repeat each C) -> Entity {
        let entity = spawn()
        repeat insert(each components, to: entity)
        return entity
    }

    public func isAlive(_ entity: Entity) -> Bool {
        let i = Int(entity.index)
        return i < generations.count && alive[i] && generations[i] == entity.generation
    }

    /// Destroys the entity, **its whole subtree** and all components (like `queue_free`, which
    /// frees children from last to first). Old handles become invalid.
    /// Returns `false` if the entity no longer existed.
    ///
    /// - Precondition: if the entity is in the tree, the hierarchy must not be locked.
    @discardableResult
    public mutating func destroy(_ entity: Entity) -> Bool {
        guard isAlive(entity) else { return false }
        guard has(ChildOrder.self, entity) else {
            // Outside the tree: fast path, without touching the cache.
            if has(Parent.self, entity) { hierarchyVersion &+= 1 }
            destroyOne(entity)
            return true
        }
        precondition(canMutateHierarchy, "destroy of a tree entity during hierarchy propagation")
        ensureHierarchy()
        let doomed = subtreePostOrder(of: entity)   // children before parent
        dropFromHierarchyCache(root: entity, subtree: doomed)
        for victim in doomed { destroyOne(victim) }
        hierarchyVersion &+= 1
        hierarchyCache?.version = hierarchyVersion
        return true
    }

    /// Destroys a single entity (no cascade, without touching the hierarchy cache).
    mutating func destroyOne(_ entity: Entity) {
        for key in Array(storages.keys) {
            writableStorage(key: key).remove(entity)
        }
        let i = Int(entity.index)
        alive[i] = false
        generations[i] &+= 1
        freeList.append(entity.index)
        entityCount -= 1
    }

    /// Iterates live entities in index order.
    public func forEachEntity(_ body: (Entity) throws -> Void) rethrows {
        for i in generations.indices where alive[i] {
            try body(Entity(index: UInt32(i), generation: generations[i]))
        }
    }

    // MARK: - Components

    /// Adds the component, or replaces the existing one of the same type. Ignored if the entity does not exist.
    public mutating func insert<C: Component>(_ component: C, to entity: Entity) {
        guard isAlive(entity) else { return }
        noteChange(to: C.self)
        writableStorage(C.self).insert(component, for: entity)
    }

    @discardableResult
    public mutating func remove<C: Component>(_ type: C.Type, from entity: Entity) -> Bool {
        guard isAlive(entity), readStorage(type)?.slot(of: entity) != nil else { return false }
        noteChange(to: type)
        writableStorage(type).remove(entity)
        return true
    }

    public func get<C: Component>(_ type: C.Type, for entity: Entity) -> C? {
        guard let storage = readStorage(type), let s = storage.slot(of: entity) else { return nil }
        return storage.dense[s]
    }

    public func has<C: Component>(_ type: C.Type, _ entity: Entity) -> Bool {
        readStorage(type)?.slot(of: entity) != nil
    }

    /// Subscript access; assigning `nil` removes the component.
    public subscript<C: Component>(entity: Entity, type: C.Type) -> C? {
        get { get(type, for: entity) }
        set {
            if let newValue { insert(newValue, to: entity) } else { remove(type, from: entity) }
        }
    }

    /// Number of entities that have the component.
    public func count<C: Component>(of type: C.Type) -> Int { readStorage(type)?.count ?? 0 }

    // MARK: - Queries (read-only)

    public func forEach<A: Component>(
        _ a: A.Type, _ body: (Entity, A) throws -> Void
    ) rethrows {
        guard let sa = readStorage(a) else { return }
        try sa.dense.withUnsafeBufferPointer { pa in
            for i in 0..<pa.count { try body(sa.owners[i], pa[i]) }
        }
    }

    public func forEach<A: Component, B: Component>(
        _ a: A.Type, _ b: B.Type, _ body: (Entity, A, B) throws -> Void
    ) rethrows {
        guard let sa = readStorage(a), let sb = readStorage(b) else { return }
        // Iterate the smaller set and look up in the larger.
        try sa.dense.withUnsafeBufferPointer { pa in
            try sb.dense.withUnsafeBufferPointer { pb in
                if pa.count <= pb.count {
                    for i in 0..<pa.count {
                        let e = sa.owners[i]
                        if let j = sb.slot(of: e) { try body(e, pa[i], pb[j]) }
                    }
                } else {
                    for j in 0..<pb.count {
                        let e = sb.owners[j]
                        if let i = sa.slot(of: e) { try body(e, pa[i], pb[j]) }
                    }
                }
            }
        }
    }

    // MARK: - Queries (mutable)

    public mutating func update<A: Component>(
        _ a: A.Type, _ body: (Entity, inout A) throws -> Void
    ) rethrows {
        guard readStorage(a) != nil else { return }
        noteChange(to: a)
        let sa = writableStorage(a)
        // Pointer obtained once: avoids exclusivity/uniqueness checks on the array for each element.
        try sa.dense.withUnsafeMutableBufferPointer { pa in
            for i in 0..<pa.count { try body(sa.owners[i], &pa[i]) }
        }
    }

    public mutating func update<A: Component, B: Component>(
        _ a: A.Type, _ b: B.Type, _ body: (Entity, inout A, inout B) throws -> Void
    ) rethrows {
        precondition(ObjectIdentifier(a) != ObjectIdentifier(b), "update(A, A): types must be different")
        guard readStorage(a) != nil, readStorage(b) != nil else { return }
        noteChange(to: a)
        noteChange(to: b)
        let sa = writableStorage(a)
        let sb = writableStorage(b)
        try sa.dense.withUnsafeMutableBufferPointer { pa in
            try sb.dense.withUnsafeMutableBufferPointer { pb in
                if pa.count <= pb.count {
                    for i in 0..<pa.count {
                        let e = sa.owners[i]
                        if let j = sb.slot(of: e) { try body(e, &pa[i], &pb[j]) }
                    }
                } else {
                    for j in 0..<pb.count {
                        let e = sb.owners[j]
                        if let i = sa.slot(of: e) { try body(e, &pa[i], &pb[j]) }
                    }
                }
            }
        }
    }

    /// Invalidates the hierarchy cache when `Parent` or `ChildOrder` are changed outside
    /// `setParent`. Costs one type comparison per call (never per entity).
    @inline(__always)
    private mutating func noteChange<C: Component>(to type: C.Type) {
        if type == Parent.self || type == ChildOrder.self { hierarchyVersion &+= 1 }
    }

    // MARK: - Internal storage

    func readStorage<C: Component>(_ type: C.Type) -> ComponentStorage<C>? {
        guard let box = storages[ObjectIdentifier(type)] else { return nil }
        return unsafeDowncast(box, to: ComponentStorage<C>.self)
    }

    /// Returns the storage ensuring this `World` is the sole owner (clones if a snapshot shares it).
    mutating func writableStorage<C: Component>(_ type: C.Type) -> ComponentStorage<C> {
        let key = ObjectIdentifier(type)
        guard storages[key] != nil else {
            let created = ComponentStorage<C>()
            storages[key] = created
            return created
        }
        return unsafeDowncast(writableStorage(key: key), to: ComponentStorage<C>.self)
    }

    mutating func writableStorage(key: ObjectIdentifier) -> StorageBase {
        var box = storages.removeValue(forKey: key)!
        if !isKnownUniquelyReferenced(&box) { box = box.clone() }
        storages[key] = box
        return box
    }
}
