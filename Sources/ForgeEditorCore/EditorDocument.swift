// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene

/// Documento aberto no editor (E.1): o `SceneFile` é a fonte da verdade (ADR 0012); toda mudança passa por
/// `EditCommand` e, portanto, entra no histórico e pode ser enviada ao jogo em execução (live edit).
public final class EditorDocument {
    public private(set) var scene: SceneFile
    public private(set) var history = EditHistory()
    public var registry: ComponentRegistry
    /// Modelos de nó (código + `.forge/nodes` do projeto): recarregue com `NodeCatalog.load(projectRoot:)`.
    public var catalog = NodeCatalog()
    public private(set) var selection: [String] = []
    public private(set) var fileURL: URL?
    /// Quantas mudanças desde o último salvamento (0 = limpo).
    public private(set) var changeCount = 0
    /// Chamado a cada comando aplicado, desfeito ou refeito (live edit, redesenho). Recebe o comando "para frente" **efetivo**.
    public var onCommand: ((EditCommand) -> Void)?
    /// Relógio injetável (agrupamento de arraste no histórico).
    public var now: () -> Double = { Date.timeIntervalSinceReferenceDate }

    public init(scene: SceneFile = SceneFile(), registry: ComponentRegistry = .standard()) { self.scene = scene; self.registry = registry }

    public var isDirty: Bool { changeCount != 0 }

    // MARK: abrir e salvar

    public static func open(_ url: URL, registry: ComponentRegistry = .standard()) throws -> EditorDocument {
        let d = EditorDocument(scene: try SceneFile.read(contentsOf: url), registry: registry)
        d.fileURL = url
        if let project = ProjectSettings.find(from: url.deletingLastPathComponent()) { d.catalog = NodeCatalog.load(projectRoot: project.deletingLastPathComponent(), registry: registry) }
        return d
    }

    /// Grava no formato canônico (diff mínimo no git), de forma atômica.
    public func save(to url: URL? = nil) throws {
        guard let target = url ?? fileURL else { throw CocoaError(.fileNoSuchFile) }
        try Data(scene.write(registry: registry)).write(to: target, options: .atomic)
        fileURL = target
        changeCount = 0
    }

    // MARK: comandos e histórico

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
        onCommand?(step.inverse)   // o `inverse` do passo de refazer é o comando original
        pruneSelection()
    }

    private func pruneSelection() { selection = selection.filter { scene.contains($0) } }

    // MARK: seleção

    public func select(_ ids: [String], extend: Bool = false) {
        let valid = ids.filter { scene.contains($0) }
        if extend { for id in valid where !selection.contains(id) { selection.append(id) } } else { selection = valid }
    }

    public func toggleSelection(_ id: String) {
        guard scene.contains(id) else { return }
        if let i = selection.firstIndex(of: id) { selection.remove(at: i) } else { selection.append(id) }
    }

    /// Só os "topos" da seleção: se um pai e o filho estão selecionados, só o pai (mover o pai já move o filho).
    public var selectionRoots: [String] {
        let set = Set(selection)
        return selection.filter { id in
            var p = scene.entity(id)?.parent
            while let cur = p { if set.contains(cur) { return false }; p = scene.entity(cur)?.parent }
            return true
        }
    }
}
