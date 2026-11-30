// Copyright © 2026 Luan Aiezza.

/// Pai de uma entidade na hierarquia.
public struct Parent: Component, Equatable {
    public var entity: Entity
    public init(_ entity: Entity) { self.entity = entity }
}

/// Posição da entidade entre os irmãos. Tê-lo é o que coloca a entidade **na árvore**: entidades sem
/// `ChildOrder` ficam fora da lista de processamento ordenada. Raízes (sem `Parent`) também a têm.
public struct ChildOrder: Component, Equatable {
    public var index: Int
    public init(index: Int) { self.index = index }
}

/// Marcador: o `ready` desta entidade já executou (acontece **uma única vez**, como `_ready`).
public struct Ready: Component {
    public init() {}
}

/// Cache da hierarquia, reconstruído sob demanda quando `hierarchyVersion` muda.
struct HierarchyCache {
    var version: UInt64
    var roots: [Entity] = []
    var children: [Entity: [Entity]] = [:]
    /// Lista em pré-ordem (pai antes dos filhos, irmãos na ordem). `nil` = precisa recalcular.
    var preOrder: [Entity]?
}

// MARK: - Hierarquia

extension World {
    /// `false` enquanto uma propagação (`enterTree`) está em curso: mutar a hierarquia nesse momento
    /// é erro de programação (como `add_child` com o pai ocupado no Godot, `node.cpp:1721`).
    public var canMutateHierarchy: Bool { hierarchyLockDepth == 0 }

    /// Pai declarado da entidade, ou `nil` se for raiz ou estiver fora da árvore.
    public func parent(of entity: Entity) -> Entity? {
        get(Parent.self, for: entity)?.entity
    }

    /// Filhos de `entity` na ordem dos irmãos. `nil` devolve as raízes.
    public mutating func children(of entity: Entity?) -> [Entity] {
        ensureHierarchy()
        guard let entity else { return hierarchyCache?.roots ?? [] }
        return hierarchyCache?.children[entity] ?? []
    }

    /// Todas as entidades da árvore em **pré-ordem**: o pai antes dos filhos e os irmãos na ordem
    /// em que valem. É a ordem de processamento dos sistemas sensíveis a ordem (seguir alvo,
    /// propagar transform, desenhar). Mantida em cache; só é recalculada se a hierarquia mudou.
    public mutating func treeOrder() -> [Entity] {
        ensureHierarchy()
        if let cached = hierarchyCache?.preOrder { return cached }
        let order = preOrder(startingAt: hierarchyCache?.roots ?? [])
        hierarchyCache?.preOrder = order
        return order
    }

    /// `true` se `ancestor` é pai, avô… de `entity`.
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

    /// Coloca `child` na árvore sob `newParent` (`nil` = raiz) na posição `index` entre os irmãos
    /// (`nil` = no fim). Cria o `ChildOrder` de quem ainda não o tem. Custa O(irmãos).
    ///
    /// - Precondition: a hierarquia não está travada; `child` e `newParent` existem; sem ciclos.
    public mutating func setParent(_ child: Entity, to newParent: Entity?, at index: Int? = nil) {
        precondition(canMutateHierarchy, "setParent durante a propagação da hierarquia")
        precondition(isAlive(child), "setParent: entidade inexistente")
        if let newParent {
            precondition(isAlive(newParent), "setParent: pai inexistente")
            precondition(newParent != child && !isAncestor(child, of: newParent), "setParent: ciclo na hierarquia")
        }

        ensureHierarchy()
        if let newParent { ensureInTree(newParent) }
        ensureInTree(child)
        ensureHierarchy()

        // Pega o cache para mutar sem copiar (referência única).
        var cache = hierarchyCache ?? HierarchyCache(version: hierarchyVersion)
        hierarchyCache = nil

        // Lista de irmãos atual do filho (a única que contém o filho).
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

    /// Propaga o ciclo de vida de uma subárvore, na ordem do Godot (`node.cpp:323-389`):
    /// `enter` em **pré-ordem** (pai antes dos filhos) e depois `ready` em **pós-ordem** (filhos
    /// antes do pai), este **uma única vez** por entidade. A hierarquia fica travada durante os
    /// callbacks: `setParent` e `destroy` de entidades da árvore viram erro de programação.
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

    // MARK: - Interno

    /// Reconstrói o cache se a versão mudou.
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

    /// Dá `ChildOrder` à entidade (como raiz) se ainda não tiver. Exige o cache válido.
    private mutating func ensureInTree(_ entity: Entity) {
        if has(ChildOrder.self, entity) { return }
        writableStorage(ChildOrder.self).insert(ChildOrder(index: Int.max), for: entity)
        if has(Parent.self, entity) {
            // Tinha `Parent` declarado por fora da API: reconstruir é o caminho seguro.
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

    /// Filhos antes do pai, irmãos na ordem.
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

    /// Retira a subárvore destruída do cache sem reconstruir tudo.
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
