// Copyright © 2026 Luan Aiezza.

/// Deferred structural changes: record during an iteration, apply at the flush point.
///
/// Destroys use a separate queue: in Godot `queue_free` runs after timers and tweens
/// (`_flush_delete_queue`), so the entity stays alive until the end of the `late` stage.
public struct Commands: Sendable {
    private var operations: [@Sendable (inout World) -> Void] = []
    private var destroyQueue: [Entity] = []

    public init() {}

    public var isEmpty: Bool { operations.isEmpty && destroyQueue.isEmpty }

    /// Deferred destroy. Always recursive (destroys the subtree), like `queue_free`.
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

    /// Applies everything except destroys, in recorded order.
    public mutating func applyOperations(to world: inout World) {
        let pending = operations
        operations.removeAll(keepingCapacity: true)
        for op in pending { op(&world) }
    }

    /// Applies deferred destroys in request order.
    public mutating func applyDestroys(to world: inout World) {
        let pending = destroyQueue
        destroyQueue.removeAll(keepingCapacity: true)
        for entity in pending { world.destroy(entity) }
    }

    public mutating func apply(to world: inout World) {
        applyOperations(to: &world)
        applyDestroys(to: &world)
    }
}
