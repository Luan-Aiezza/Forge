/// Lógica que roda a cada quadro sobre o `World`.
public protocol System {
    mutating func update(_ world: inout World, dt: Double)
}

/// Lista ordenada de sistemas, executados na ordem em que foram adicionados.
public struct Schedule {
    private var systems: [any System] = []

    public init() {}

    public mutating func add(_ system: some System) { systems.append(system) }

    public mutating func run(_ world: inout World, dt: Double) {
        for i in systems.indices { systems[i].update(&world, dt: dt) }
    }
}
