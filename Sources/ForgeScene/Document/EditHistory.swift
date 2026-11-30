// Copyright © 2026 Luan Aiezza.

import Foundation

/// Per-document undo/redo. Drags merge: `setField` on the same target within the window becomes a single
/// step (the stored inverse is the first one's; the forward command is the last one's). The clock is injected via `now`.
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
        // The redo step's `forward` is the original's inverse; the original command is in `inverse`
        _ = try step.inverse.apply(to: &scene, registry: registry)
        redoStack.removeLast()
        undoStack.append(Step(forward: step.inverse, inverse: step.forward, time: step.time - 1e9))   // Backdated so it never merges with the next edit
    }

    /// `setField` on the same target merges; a `batch` made only of `setField`s (multi-entity drag) merges if it touches the same targets.
    private static func mergeKey(_ c: EditCommand) -> String? {
        switch c {
        // Removing the field ("reset to default") is deliberate: never merges with the previous edit
        case .setField(let e, let comp, let f, let v) where v != nil: return "\(e)\u{0}\(comp)\u{0}\(f)"
        case .batch(let list) where !list.isEmpty:
            var keys: [String] = []
            for item in list { guard case .setField(let e, let comp, let f, let v) = item, v != nil else { return nil }; keys.append("\(e)\u{0}\(comp)\u{0}\(f)") }
            return keys.joined(separator: "\u{1}")
        default: return nil
        }
    }
}
