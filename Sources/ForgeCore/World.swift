// Copyright © 2026 Luan Aiezza.

/// Mundo do ECS: entidades + um array denso por tipo de componente.
///
/// **Semântica de valor.** `World` é um `struct`; copiá-lo é O(1) e produz um snapshot imutável
/// (copy-on-write por tipo de componente, na primeira escrita). É assim que o render recebe o estado
/// de um quadro enquanto a simulação continua no próximo.
///
/// **Mutação durante iteração.** Os closures de `update` recebem `inout` direto nos arrays densos, então
/// criar/destruir entidades ou adicionar/remover componentes de dentro deles viola a exclusividade
/// de acesso (o runtime acusa). Colete as mudanças e aplique depois, por exemplo com `Commands`.
public struct World: @unchecked Sendable {
    // @unchecked Sendable: `StorageBase` é classe, mas só é mutada depois de `writableStorage`
    // garantir que este `World` é o único dono (isKnownUniquelyReferenced), clonando se preciso.

    private var generations: [UInt32] = []
    private var alive: [Bool] = []
    private var freeList: [UInt32] = []
    private var storages: [ObjectIdentifier: StorageBase] = [:]

    /// Quantidade de entidades vivas.
    public private(set) var entityCount = 0

    /// Limite de entidades vivas ou recicláveis: o índice esparso dos storages é `Int32`.
    public static let maxEntities = Int(Int32.max)

    // Estado da hierarquia (ver `Hierarchy.swift`). A versão sobe a cada mudança em `Parent` ou
    // `ChildOrder`; o cache de pré-ordem é refeito só quando a versão não bate.
    var hierarchyVersion: UInt64 = 0
    var hierarchyCache: HierarchyCache?
    var hierarchyLockDepth = 0

    public init() {}

    // MARK: - Entidades

    @discardableResult
    public mutating func spawn() -> Entity {
        entityCount += 1
        if let index = freeList.popLast() {
            alive[Int(index)] = true
            return Entity(index: index, generation: generations[Int(index)])
        }
        precondition(generations.count < World.maxEntities, "World: limite de \(World.maxEntities) entidades atingido")
        let index = UInt32(generations.count)
        generations.append(0)
        alive.append(true)
        return Entity(index: index, generation: 0)
    }

    /// Cria uma entidade já com componentes: `world.spawn(Transform(), Sprite())`.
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

    /// Destrói a entidade, **toda a sua subárvore** e todos os componentes (como `queue_free`, que
    /// libera os filhos do último ao primeiro). Handles antigos passam a ser inválidos.
    /// Retorna `false` se a entidade já não existia.
    ///
    /// - Precondition: se a entidade está na árvore, a hierarquia não pode estar travada.
    @discardableResult
    public mutating func destroy(_ entity: Entity) -> Bool {
        guard isAlive(entity) else { return false }
        guard has(ChildOrder.self, entity) else {
            // Fora da árvore: caminho rápido, sem tocar no cache.
            if has(Parent.self, entity) { hierarchyVersion &+= 1 }
            destroyOne(entity)
            return true
        }
        precondition(canMutateHierarchy, "destroy de entidade da árvore durante a propagação da hierarquia")
        ensureHierarchy()
        let doomed = subtreePostOrder(of: entity)   // filhos antes do pai
        dropFromHierarchyCache(root: entity, subtree: doomed)
        for victim in doomed { destroyOne(victim) }
        hierarchyVersion &+= 1
        hierarchyCache?.version = hierarchyVersion
        return true
    }

    /// Destrói uma única entidade (sem cascata e sem mexer no cache da hierarquia).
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

    /// Itera as entidades vivas, em ordem de índice.
    public func forEachEntity(_ body: (Entity) throws -> Void) rethrows {
        for i in generations.indices where alive[i] {
            try body(Entity(index: UInt32(i), generation: generations[i]))
        }
    }

    // MARK: - Componentes

    /// Adiciona o componente, ou substitui o existente do mesmo tipo. Ignorado se a entidade não existe.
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

    /// Acesso por subscript; atribuir `nil` remove o componente.
    public subscript<C: Component>(entity: Entity, type: C.Type) -> C? {
        get { get(type, for: entity) }
        set {
            if let newValue { insert(newValue, to: entity) } else { remove(type, from: entity) }
        }
    }

    /// Quantidade de entidades que têm o componente.
    public func count<C: Component>(of type: C.Type) -> Int { readStorage(type)?.count ?? 0 }

    // MARK: - Consultas (somente leitura)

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
        // Itera o menor conjunto e procura no maior.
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

    // MARK: - Consultas (mutáveis)

    public mutating func update<A: Component>(
        _ a: A.Type, _ body: (Entity, inout A) throws -> Void
    ) rethrows {
        guard readStorage(a) != nil else { return }
        noteChange(to: a)
        let sa = writableStorage(a)
        // Ponteiro obtido uma vez: evita checagem de exclusividade/unicidade do array a cada elemento.
        try sa.dense.withUnsafeMutableBufferPointer { pa in
            for i in 0..<pa.count { try body(sa.owners[i], &pa[i]) }
        }
    }

    public mutating func update<A: Component, B: Component>(
        _ a: A.Type, _ b: B.Type, _ body: (Entity, inout A, inout B) throws -> Void
    ) rethrows {
        precondition(ObjectIdentifier(a) != ObjectIdentifier(b), "update(A, A): os tipos devem ser diferentes")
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

    /// Invalida o cache da hierarquia quando `Parent` ou `ChildOrder` são alterados por fora de
    /// `setParent`. Custa uma comparação de tipos por chamada (nunca por entidade).
    @inline(__always)
    private mutating func noteChange<C: Component>(to type: C.Type) {
        if type == Parent.self || type == ChildOrder.self { hierarchyVersion &+= 1 }
    }

    // MARK: - Armazenamento interno

    func readStorage<C: Component>(_ type: C.Type) -> ComponentStorage<C>? {
        guard let box = storages[ObjectIdentifier(type)] else { return nil }
        return unsafeDowncast(box, to: ComponentStorage<C>.self)
    }

    /// Devolve o storage garantindo que este `World` é o único dono (clona se houver snapshot compartilhando).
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
