// Copyright © 2026 Luan Aiezza.

import Foundation

/// Desfazer/refazer por documento. Arrastes se fundem: `setField` no mesmo alvo dentro da janela vira um
/// passo só (o inverso guardado é o do primeiro; o "para frente" é o do último). Relógio injetável.
public struct EditHistory: Sendable {
    public struct Step: Sendable { public var forward: EditCommand; public var inverse: EditCommand; var time: Double }

    public var mergeWindow: Double = 0.8
    public private(set) var undoStack: [Step] = []
    public private(set) var redoStack: [Step] = []
    public var maxSteps = 1000

    public init() {}
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    @discardableResult
    public mutating func perform(_ command: EditCommand, on scene: inout SceneFile, registry: ComponentRegistry? = nil, now: Double) throws -> EditCommand {
        let inverse = try command.apply(to: &scene, registry: registry)
        redoStack.removeAll()
        if let last = undoStack.last, now - last.time <= mergeWindow, let key = Self.mergeKey(command), key == Self.mergeKey(last.forward) {
            undoStack[undoStack.count - 1] = Step(forward: command, inverse: last.inverse, time: now)
        } else {
            undoStack.append(Step(forward: command, inverse: inverse, time: now))
            if undoStack.count > maxSteps { undoStack.removeFirst(undoStack.count - maxSteps) }
        }
        return inverse
    }

    public mutating func undo(on scene: inout SceneFile, registry: ComponentRegistry? = nil) throws {
        guard let step = undoStack.last else { return }
        let redo = try step.inverse.apply(to: &scene, registry: registry)
        undoStack.removeLast()
        redoStack.append(Step(forward: step.inverse, inverse: step.forward, time: step.time))
        _ = redo
    }

    public mutating func redo(on scene: inout SceneFile, registry: ComponentRegistry? = nil) throws {
        guard let step = redoStack.last else { return }
        // `forward` do passo de refazer é o inverso do original; o comando original está em `inverse`
        _ = try step.inverse.apply(to: &scene, registry: registry)
        redoStack.removeLast()
        undoStack.append(Step(forward: step.inverse, inverse: step.forward, time: step.time - 1e9))   // não funde com o próximo
    }

    /// `setField` no mesmo alvo funde; um `batch` só de `setField` (arraste de várias entidades) funde se tocar os mesmos alvos.
    private static func mergeKey(_ c: EditCommand) -> String? {
        switch c {
        // remover o campo ("restaurar padrão") é uma ação deliberada: nunca se funde com a edição anterior
        case .setField(let e, let comp, let f, let v) where v != nil: return "\(e)\u{0}\(comp)\u{0}\(f)"
        case .batch(let list) where !list.isEmpty:
            var keys: [String] = []
            for item in list { guard case .setField(let e, let comp, let f, let v) = item, v != nil else { return nil }; keys.append("\(e)\u{0}\(comp)\u{0}\(f)") }
            return keys.joined(separator: "\u{1}")
        default: return nil
        }
    }
}
