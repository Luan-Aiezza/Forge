// Copyright © 2026 Luan Aiezza.

/// Mudanças estruturais adiadas: registre durante uma iteração e aplique no ponto de flush.
///
/// As **destruições** ficam numa fila separada: no Godot `queue_free` roda depois dos timers e
/// tweens (`_flush_delete_queue`), então a entidade continua ativa até o fim do estágio `late`.
public struct Commands: Sendable {
    private var operations: [@Sendable (inout World) -> Void] = []
    private var destroyQueue: [Entity] = []

    public init() {}

    public var isEmpty: Bool { operations.isEmpty && destroyQueue.isEmpty }

    /// Destruição adiada. Sempre recursiva (destrói a subárvore), como `queue_free`.
    public mutating func destroy(_ entity: Entity) {
        destroyQueue.append(entity)
    }

    public mutating func insert<C: Component>(_ component: C, to entity: Entity) {
        operations.append { $0.insert(component, to: entity) }
    }

    public mutating func remove<C: Component>(_ type: C.Type, from entity: Entity) {
        operations.append { $0.remove(type, from: entity) }
    }

    public mutating func spawn<C: Component>(_ component: C) {
        operations.append { $0.spawn(component) }
    }

    /// Aplica tudo que não é destruição, na ordem em que foi registrado.
    public mutating func applyOperations(to world: inout World) {
        let pending = operations
        operations.removeAll(keepingCapacity: true)
        for op in pending { op(&world) }
    }

    /// Aplica as destruições adiadas, na ordem em que foram pedidas.
    public mutating func applyDestroys(to world: inout World) {
        let pending = destroyQueue
        destroyQueue.removeAll(keepingCapacity: true)
        for entity in pending { world.destroy(entity) }
    }

    /// Aplica operações e depois destruições.
    public mutating func apply(to world: inout World) {
        applyOperations(to: &world)
        applyDestroys(to: &world)
    }
}
