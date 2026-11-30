// Copyright © 2026 Luan Aiezza.

/// Type-erased storage for one component type.
class StorageBase {
    func clone() -> StorageBase { fatalError("abstract") }
    func remove(_ entity: Entity) { fatalError("abstract") }
}

/// Sparse set: `dense`/`owners` are contiguous arrays (fast iteration, no holes);
/// `sparse[entity.index]` points to the dense slot or -1. Removal is O(1) swap-with-last.
final class ComponentStorage<C: Component>: StorageBase {
    var dense: [C] = []
    var owners: [Entity] = []
    var sparse: [Int32] = []

    var count: Int { dense.count }

    @inline(__always)
    func slot(of entity: Entity) -> Int? {
        let i = Int(entity.index)
        guard i < sparse.count else { return nil }
        let s = Int(sparse[i])
        // Comparing the whole Entity rejects stale-generation handles.
        guard s >= 0, owners[s] == entity else { return nil }
        return s
    }

    func insert(_ component: C, for entity: Entity) {
        if let s = slot(of: entity) {
            dense[s] = component
            return
        }
        let i = Int(entity.index)
        if i >= sparse.count {
            sparse.append(contentsOf: repeatElement(-1, count: i + 1 - sparse.count))
        }
        sparse[i] = Int32(dense.count)
        dense.append(component)
        owners.append(entity)
    }

    override func remove(_ entity: Entity) {
        guard let s = slot(of: entity) else { return }
        let last = dense.count - 1
        if s != last {
            dense[s] = dense[last]
            owners[s] = owners[last]
            sparse[Int(owners[s].index)] = Int32(s)
        }
        dense.removeLast()
        owners.removeLast()
        sparse[Int(entity.index)] = -1
    }

    override func clone() -> StorageBase {
        let copy = ComponentStorage<C>()
        copy.dense = dense
        copy.owners = owners
        copy.sparse = sparse
        return copy
    }
}
