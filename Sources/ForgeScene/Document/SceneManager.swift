// Copyright © 2026 Luan Aiezza.

import ForgeCore

/// Marks an entity that survives scene changes (HUD, music, game state), like a Godot autoload node.
public struct Persistent: Component, Equatable { public init() {} }

/// Loads, switches and reloads the current scene in a `World`.
public struct SceneManager {
    public private(set) var current: SceneFile?
    public private(set) var loaded = LoadedScene()
    public var registry: ComponentRegistry

    public init(registry: ComponentRegistry = .standard()) { self.registry = registry }

    /// Destroys everything not `Persistent` (including the whole subtree of non-persistent entities), then instantiates the new scene.
    /// Returns the instantiation diagnostics.
    @discardableResult
    public mutating func change(to scene: SceneFile, in world: inout World) -> [Diagnostic] {
        var doomed: [Entity] = []
        world.forEachEntity { if !world.has(Persistent.self, $0) { doomed.append($0) } }
        for e in doomed where world.isAlive(e) { world.destroy(e) }
        current = scene
        loaded = SceneInstantiator.instantiate(scene, registry: registry, into: &world)
        return loaded.diagnostics
    }

    /// Reloads the current scene from scratch; non-persistent game state is lost.
    @discardableResult
    public mutating func reload(in world: inout World) -> [Diagnostic] {
        guard let scene = current else { return [] }
        return change(to: scene, in: &world)
    }

    public func entity(_ id: String) -> Entity? { loaded.entityByID[id] }
}
