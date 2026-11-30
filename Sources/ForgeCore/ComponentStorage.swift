// Copyright © 2026 Luan Aiezza.

/// Armazenamento type-erased de um tipo de componente (conjunto esparso).
class StorageBase {
    func clone() -> StorageBase { fatalError("abstract") }
    func remove(_ entity: Entity) { fatalError("abstract") }
}

/// Conjunto esparso: `dense`/`owners` são arrays contíguos (iteração rápida, sem buracos);
/// `sparse[entity.index]` aponta para o slot denso ou -1. Remoção por swap-with-last, O(1).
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
        // Comparar o Entity inteiro rejeita handles de geração antiga.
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
