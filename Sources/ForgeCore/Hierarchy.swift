// Copyright © 2026 Luan Aiezza.

/// Parent of an entity in the hierarchy.
public struct Parent: Component, Equatable {
    public var entity: Entity
    public init(_ entity: Entity) { self.entity = entity }
}

/// Position among siblings. Having it is what puts an entity **in the tree**: entities without
/// `ChildOrder` are left out of the ordered processing list. Roots (no `Parent`) have it too.
public struct ChildOrder: Component, Equatable {
    public var index: Int
    public init(index: Int) { self.index = index }
}

/// Marker: this entity's `ready` already ran (it happens **once**, like `_ready`).
public struct Ready: Component {
    public init() {}
}

/// Hierarchy cache, rebuilt on demand when `hierarchyVersion` changes.
struct HierarchyCache {
    var version: UInt64
    var roots: [Entity] = []
    var children: [Entity: [Entity]] = [:]
    /// Pre-order list (parent before children, siblings in order). `nil` = needs recomputing.
    var preOrder: [Entity]?
}

extension World {
    /// `false` while a propagation (`enterTree`) is running: mutating the hierarchy then is a
    /// programmer error (like `add_child` on a busy parent in Godot, `node.cpp:1721`).
    public var canMutateHierarchy: Bool { hierarchyLockDepth == 0 }

    /// Declared parent of the entity, or `nil` if it is a root or outside the tree.
    public func parent(of entity: Entity) -> Entity? {
        get(Parent.self, for: entity)?.entity
    }

    /// Children of `entity` in sibling order. `nil` returns the roots.
    public mutating func children(of entity: Entity?) -> [Entity] {
        ensureHierarchy()
        guard let entity else { return hierarchyCache?.roots ?? [] }
        return hierarchyCache?.children[entity] ?? []
    }

    /// All entities in the tree in **pre-order**: parent before children, siblings in their order.
    /// This is the processing order for order-sensitive systems (follow target, propagate
    /// transform, draw). Cached; only recomputed when the hierarchy changed.
    public mutating func treeOrder() -> [Entity] {
        ensureHierarchy()
        if let cached = hierarchyCache?.preOrder { return cached }
        let order = preOrder(startingAt: hierarchyCache?.roots ?? [])
        hierarchyCache?.preOrder = order
        return order
    }

    /// `true` if `ancestor` is a parent, grandparent, ... of `entity`.
    public func isAncestor(_ ancestor: Entity, of entity: Entity) -> Bool {
        var current = parent(of: entity)
        var hops = 0
        while let p = current, hops <= entityCount {
            if p == ancestor { return true }
            current = parent(of: p)
            hops += 1
        }
        return false
    }

    /// Puts `child` in the tree under `newParent` (`nil` = root) at position `index` among the
    /// siblings (`nil` = at the end). Creates `ChildOrder` for entities that lack it. O(siblings).
    ///
    /// - Precondition: the hierarchy is not locked; `child` and `newParent` exist; no cycles.
    public mutating func setParent(_ child: Entity, to newParent: Entity?, at index: Int? = nil) {
        precondition(canMutateHierarchy, "setParent during hierarchy propagation")
        precondition(isAlive(child), "setParent: entity does not exist")
        if let newParent {
            precondition(isAlive(newParent), "setParent: parent does not exist")
            precondition(newParent != child && !isAncestor(child, of: newParent), "setParent: hierarchy cycle")
        }

        ensureHierarchy()
        if let newParent { ensureInTree(newParent) }
        ensureInTree(child)
        ensureHierarchy()

        // Take the cache out so it can be mutated without copying (unique reference).
        var cache = hierarchyCache ?? HierarchyCache(version: hierarchyVersion)
        hierarchyCache = nil

        // Current sibling list of the child (the only one that contains it).
        let declared = get(Parent.self, for: child)?.entity
        let oldKey: Entity? = (declared != nil && cache.children[declared!]?.contains(child) == true) ? declared : nil
        var oldList = Self.list(in: cache, of: oldKey)
        oldList.removeAll { $0 == child }

        var newList = oldKey == newParent ? oldList : Self.list(in: cache, of: newParent)
        let position = min(max(index ?? newList.count, 0), newList.count)
        newList.insert(child, at: position)

        if oldKey == newParent {
            Self.setList(&cache, of: newParent, newList)
            writeIndices(newList)
        } else {
            Self.setList(&cache, of: oldKey, oldList)
            Self.setList(&cache, of: newParent, newList)
            writeIndices(oldList)
            writeIndices(newList)
        }

        if let newParent {
            writableStorage(Parent.self).insert(Parent(newParent), for: child)
        } else {
            writableStorage(Parent.self).remove(child)
        }

        cache.preOrder = nil
        hierarchyVersion &+= 1
        cache.version = hierarchyVersion
        hierarchyCache = cache
    }

    /// Propagates the lifecycle of a subtree in Godot's order (`node.cpp:323-389`): `enter` in
    /// **pre-order** (parent before children), then `ready` in **post-order** (children before
    /// parent), the latter **once** per entity. The hierarchy is locked during the callbacks:
    /// `setParent` and `destroy` on tree entities are programmer errors.
    public mutating func enterTree(
        _ root: Entity,
        enter: (inout World, Entity) -> Void,
        ready: (inout World, Entity) -> Void
    ) {
        ensureHierarchy()
        guard has(ChildOrder.self, root) else { return }
        let pre = subtreePreOrder(of: root)
        let post = subtreePostOrder(of: root)
        hierarchyLockDepth += 1
        defer { hierarchyLockDepth -= 1 }
        for entity in pre { enter(&self, entity) }
        for entity in post where !has(Ready.self, entity) {
            ready(&self, entity)
            insert(Ready(), to: entity)
        }
    }

    // MARK: - Internal

    /// Rebuilds the cache if the version changed.
    mutating func ensureHierarchy() {
        if let cache = hierarchyCache, cache.version == hierarchyVersion { return }
        var cache = HierarchyCache(version: hierarchyVersion)
        hierarchyCache = nil
        if let orders = readStorage(ChildOrder.self) {
            var roots: [(index: Int, entity: Entity)] = []
            var kids: [Entity: [(index: Int, entity: Entity)]] = [:]
            for i in 0..<orders.count {
                let entity = orders.owners[i]
                let index = orders.dense[i].index
                if let p = get(Parent.self, for: entity)?.entity, p != entity, isAlive(p), has(ChildOrder.self, p) {
                    kids[p, default: []].append((index, entity))
                } else {
                    roots.append((index, entity))
                }
            }
            let sorted: ([(index: Int, entity: Entity)]) -> [Entity] = { list in
                list.sorted { $0.index != $1.index ? $0.index < $1.index : $0.entity.index < $1.entity.index }
                    .map(\.entity)
            }
            cache.roots = sorted(roots)
            cache.children = kids.mapValues(sorted)
        }
        hierarchyCache = cache
    }

    /// Gives the entity a `ChildOrder` (as a root) if it has none. Requires a valid cache.
    private mutating func ensureInTree(_ entity: Entity) {
        if has(ChildOrder.self, entity) { return }
        writableStorage(ChildOrder.self).insert(ChildOrder(index: Int.max), for: entity)
        if has(Parent.self, entity) {
            // `Parent` was declared outside the API: rebuilding is the safe path.
            hierarchyVersion &+= 1
            hierarchyCache = nil
        } else {
            hierarchyCache?.roots.append(entity)
            hierarchyCache?.preOrder = nil
        }
    }

    private mutating func writeIndices(_ list: [Entity]) {
        let storage = writableStorage(ChildOrder.self)
        for (i, entity) in list.enumerated() { storage.insert(ChildOrder(index: i), for: entity) }
    }

    private static func list(in cache: HierarchyCache, of parent: Entity?) -> [Entity] {
        parent.map { cache.children[$0] ?? [] } ?? cache.roots
    }

    private static func setList(_ cache: inout HierarchyCache, of parent: Entity?, _ list: [Entity]) {
        if let parent {
            cache.children[parent] = list.isEmpty ? nil : list
        } else {
            cache.roots = list
        }
    }

    private func preOrder(startingAt roots: [Entity]) -> [Entity] {
        var out: [Entity] = []
        out.reserveCapacity(entityCount)
        var stack = Array(roots.reversed())
        while let entity = stack.popLast() {
            out.append(entity)
            if let kids = hierarchyCache?.children[entity] { stack.append(contentsOf: kids.reversed()) }
        }
        return out
    }

    func subtreePreOrder(of root: Entity) -> [Entity] {
        var out: [Entity] = []
        var stack = [root]
        while let entity = stack.popLast() {
            out.append(entity)
            if let kids = hierarchyCache?.children[entity] { stack.append(contentsOf: kids.reversed()) }
        }
        return out
    }

    /// Children before parent, siblings in order.
    func subtreePostOrder(of root: Entity) -> [Entity] {
        var out: [Entity] = []
        var stack: [(entity: Entity, expanded: Bool)] = [(root, false)]
        while let (entity, expanded) = stack.popLast() {
            if expanded {
                out.append(entity)
            } else {
                stack.append((entity, true))
                if let kids = hierarchyCache?.children[entity] {
                    for kid in kids.reversed() { stack.append((kid, false)) }
                }
            }
        }
        return out
    }

    /// Removes the destroyed subtree from the cache without rebuilding everything.
    mutating func dropFromHierarchyCache(root: Entity, subtree: [Entity]) {
        guard var cache = hierarchyCache else { return }
        hierarchyCache = nil
        let declared = get(Parent.self, for: root)?.entity
        if let declared, var siblings = cache.children[declared] {
            siblings.removeAll { $0 == root }
            cache.children[declared] = siblings.isEmpty ? nil : siblings
        }
        cache.roots.removeAll { $0 == root }
        for entity in subtree { cache.children[entity] = nil }
        cache.preOrder = nil
        hierarchyCache = cache
    }
}
