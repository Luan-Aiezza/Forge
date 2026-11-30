// Copyright © 2026 Luan Aiezza.

import ForgeCore

/// Entidade que sobrevive à troca de cena (HUD, música, estado de jogo), como um nó "autoload" do Godot.
public struct Persistent: Component, Equatable { public init() {} }

/// `SceneManager` mínimo (3.7): carregar, trocar e recarregar a cena corrente num `World`.
public struct SceneManager {
    public private(set) var current: SceneFile?
    public private(set) var loaded = LoadedScene()
    public var registry: ComponentRegistry

    public init(registry: ComponentRegistry = .standard()) { self.registry = registry }

    /// Troca de cena: destrói tudo que não é `Persistent` (a subárvore inteira de quem não é) e instancia a nova.
    /// Devolve os diagnósticos da instanciação.
    @discardableResult
    public mutating func change(to scene: SceneFile, in world: inout World) -> [Diagnostic] {
        var doomed: [Entity] = []
        world.forEachEntity { if !world.has(Persistent.self, $0) { doomed.append($0) } }
        for e in doomed where world.isAlive(e) { world.destroy(e) }
        current = scene
        loaded = SceneInstantiator.instantiate(scene, registry: registry, into: &world)
        return loaded.diagnostics
    }

    /// Recarrega a cena corrente do zero (estado de jogo não persistente se perde).
    @discardableResult
    public mutating func reload(in world: inout World) -> [Diagnostic] {
        guard let scene = current else { return [] }
        return change(to: scene, in: &world)
    }

    public func entity(_ id: String) -> Entity? { loaded.entityByID[id] }
}
