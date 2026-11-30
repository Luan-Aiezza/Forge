// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// "Add node" and "change type": Godot's node workflow on top of entities and components.
extension EditorDocument {
    /// Creates the entity (and the template's children) as **one** undo step, selects the root and returns its id.
    @discardableResult
    public func addNode(_ template: NodeTemplate, parent: String? = nil, name: String? = nil) throws -> String {
        guard parent == nil || scene.contains(parent!) else { throw SceneFile.EditError.unknownParent(parent ?? "") }
        var commands: [EditCommand] = []
        var taken = Set<String>()
        func fresh() -> String { var id = makeID(); while taken.contains(id) { id = makeID() }; taken.insert(id); return id }
        let rootID = fresh()
        commands.append(.spawn(EntityRecord(id: rootID, name: uniqueName(name ?? template.baseName, under: parent), parent: parent,
                                            components: JSONObject(template.components.map { ($0.0, .object($0.1)) })), index: nil))
        func add(_ c: NodeTemplate.Child, parent: String) {
            let id = fresh()
            commands.append(.spawn(EntityRecord(id: id, name: c.name, parent: parent, components: JSONObject(c.components.map { ($0.0, .object($0.1)) })), index: nil))
            c.children.forEach { add($0, parent: id) }
        }
        template.children.forEach { add($0, parent: rootID) }
        try perform(commands.count == 1 ? commands[0] : .batch(commands))
        select([rootID])
        return rootID
    }

    /// The recognized type of the entity (tree icon and label).
    public func nodeKind(of id: String) -> NodeTemplate? { scene.entity(id).map { catalog.kind(of: $0, registry: registry) } }

    /// "Change type": adds the template's components the entity lacks (never removes or alters existing ones).
    /// Returns the names of the added components.
    @discardableResult
    public func applyTemplate(_ template: NodeTemplate, to id: String) throws -> [String] {
        guard let e = scene.entity(id) else { throw EditorError.unknownEntity(id) }
        let have = Set(e.components.keys.map { registry.descriptor(named: $0)?.name ?? $0 })
        let missing = template.components.filter { !have.contains(registry.descriptor(named: $0.0)?.name ?? $0.0) }
        guard !missing.isEmpty else { return [] }
        let cmds = missing.map { EditCommand.addComponent(entity: id, component: $0.0, data: $0.1, index: nil) }
        try perform(cmds.count == 1 ? cmds[0] : .batch(cmds))
        return missing.map(\.0)
    }
}
