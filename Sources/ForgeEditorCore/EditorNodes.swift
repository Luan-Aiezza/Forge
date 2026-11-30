// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// "Adicionar nó" e "mudar tipo" (a experiência de nós do Godot sobre entidades e componentes).
extension EditorDocument {
    /// Cria a entidade (e os filhos do modelo) como **um** passo de desfazer, seleciona a raiz e devolve o id.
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

    /// Tipo reconhecido da entidade (ícone e rótulo da árvore).
    public func nodeKind(of id: String) -> NodeTemplate? { scene.entity(id).map { catalog.kind(of: $0, registry: registry) } }

    /// "Mudar tipo": acrescenta os componentes do modelo que a entidade ainda não tem (nunca remove nem altera os que existem).
    /// Devolve os nomes dos componentes acrescentados.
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
