// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene

/// A document open in the editor. The `SceneFile` is the source of truth; every change goes through an
/// `EditCommand`, so it enters the history and can be pushed to the running game (live edit).
public final class EditorDocument {
    public private(set) var scene: SceneFile
    public private(set) var history = EditHistory()
    public var registry: ComponentRegistry
    /// Node templates (built-in + the project's `.forge/nodes`); reload with `NodeCatalog.load(projectRoot:)`.
    public var catalog = NodeCatalog()
    public private(set) var selection: [String] = []
    public private(set) var fileURL: URL?
    /// Number of changes since the last save (0 = clean).
    public private(set) var changeCount = 0
    /// Called for every applied, undone or redone command, with the **effective** forward command.
    public var onCommand: ((EditCommand) -> Void)?
    /// Injectable clock (used to coalesce drags in the history).
    public var now: () -> Double = { Date.timeIntervalSinceReferenceDate }

    public init(scene: SceneFile = SceneFile(), registry: ComponentRegistry = .standard()) { self.scene = scene; self.registry = registry }

    public var isDirty: Bool { changeCount != 0 }

    // MARK: Open and save

    public static func open(_ url: URL, registry: ComponentRegistry = .standard()) throws -> EditorDocument {
        let d = EditorDocument(scene: try SceneFile.read(contentsOf: url), registry: registry)
        d.fileURL = url
        if let project = ProjectSettings.find(from: url.deletingLastPathComponent()) { d.catalog = NodeCatalog.load(projectRoot: project.deletingLastPathComponent(), registry: registry) }
        return d
    }

    /// Writes atomically in the canonical format (minimal diffs in git).
    public func save(to url: URL? = nil) throws {
        guard let target = url ?? fileURL else { throw CocoaError(.fileNoSuchFile) }
        try Data(scene.write(registry: registry)).write(to: target, options: .atomic)
        fileURL = target
        changeCount = 0
    }

    // MARK: Commands and history

    @discardableResult
    public func perform(_ command: EditCommand) throws -> EditCommand {
        let inverse = try history.perform(command, on: &scene, registry: registry, now: now())
        changeCount += 1
        onCommand?(command)
        pruneSelection()
        return inverse
    }

    public var canUndo: Bool { history.canUndo }
    public var canRedo: Bool { history.canRedo }

    public func undo() throws {
        guard let step = history.undoStack.last else { return }
        try history.undo(on: &scene, registry: registry)
        changeCount -= 1
        onCommand?(step.inverse)
        pruneSelection()
    }

    public func redo() throws {
        guard let step = history.redoStack.last else { return }
        try history.redo(on: &scene, registry: registry)
        changeCount += 1
        onCommand?(step.inverse)   // the redo step's `inverse` is the original command
        pruneSelection()
    }

    private func pruneSelection() { selection = selection.filter { scene.contains($0) } }

    // MARK: Selection

    public func select(_ ids: [String], extend: Bool = false) {
        let valid = ids.filter { scene.contains($0) }
        if extend { for id in valid where !selection.contains(id) { selection.append(id) } } else { selection = valid }
    }

    public func toggleSelection(_ id: String) {
        guard scene.contains(id) else { return }
        if let i = selection.firstIndex(of: id) { selection.remove(at: i) } else { selection.append(id) }
    }

    /// Only the top-most selected entities: if a parent and its child are selected, just the parent.
    public var selectionRoots: [String] {
        let set = Set(selection)
        return selection.filter { id in
            var p = scene.entity(id)?.parent
            while let cur = p { if set.contains(cur) { return false }; p = scene.entity(cur)?.parent }
            return true
        }
    }
}
