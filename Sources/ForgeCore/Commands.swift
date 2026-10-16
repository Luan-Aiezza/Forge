/// Mudanças estruturais adiadas: registre durante uma iteração e aplique depois com `apply(to:)`.
public struct Commands: Sendable {
    private var operations: [@Sendable (inout World) -> Void] = []

    public init() {}

    public var isEmpty: Bool { operations.isEmpty }

    public mutating func destroy(_ entity: Entity) {
        operations.append { $0.destroy(entity) }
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

    public mutating func apply(to world: inout World) {
        let pending = operations
        operations.removeAll(keepingCapacity: true)
        for op in pending { op(&world) }
    }
}
