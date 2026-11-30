// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// Operações do painel de hierarquia (E.3): criar, apagar, duplicar, reparentar, renomear, reordenar.
extension EditorDocument {
    /// Id novo, único no documento: `e_` + 8 caracteres.
    public func makeID() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        while true {
            let id = "e_" + String((0..<8).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
            if !scene.contains(id) { return id }
        }
    }

    /// `"Nome"`, ou `"Nome 2"`, `"Nome 3"`… se já existe entre os irmãos (como o Godot ao adicionar um nó).
    public func uniqueName(_ base: String, under parent: String?, excluding id: String? = nil) -> String {
        let taken = Set(scene.entities.filter { $0.parent == parent && $0.id != id }.compactMap(\.name))
        if !taken.contains(base) { return base }
        var n = 2
        while taken.contains("\(base) \(n)") { n += 1 }
        return "\(base) \(n)"
    }

    /// Cria uma entidade como último filho de `parent` (ou raiz) com os componentes dados (nome → campos).
    @discardableResult
    public func addEntity(name: String = "Entidade", parent: String? = nil, components: [(String, JSONObject)] = []) throws -> String {
        let id = makeID()
        let rec = EntityRecord(id: id, name: uniqueName(name, under: parent), parent: parent, components: JSONObject(components.map { ($0.0, .object($0.1)) }))
        try perform(.spawn(rec, index: nil))
        select([id])
        return id
    }

    /// Apaga a seleção (cada subárvore inteira) num único passo de desfazer.
    public func deleteSelection() throws {
        let roots = selectionRoots
        guard !roots.isEmpty else { return }
        try perform(roots.count == 1 ? .destroy(entity: roots[0]) : .batch(roots.map { .destroy(entity: $0) }))
        select([])
    }

    /// Duplica as subárvores selecionadas logo depois de cada original, com ids novos. Referências entre entidades
    /// **dentro** da cópia são remapeadas; as que apontam para fora continuam apontando para fora (como `duplicate` do Godot).
    @discardableResult
    public func duplicateSelection() throws -> [String] {
        var created: [String] = []
        var commands: [EditCommand] = []
        var working = scene
        for root in selectionRoots {
            let ids = working.subtree(of: root)
            var map: [String: String] = [:]
            for id in ids {
                var new = "e_" + String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(8))
                while working.contains(new) || map.values.contains(new) { new += "x" }
                map[id] = new
            }
            var copies: [EntityRecord] = []
            for id in ids {
                guard var rec = working.entity(id) else { continue }
                rec.id = map[id]!
                if id == root { rec.name = rec.name.map { uniqueName($0, under: rec.parent) } } else { rec.parent = rec.parent.flatMap { map[$0] } }
                rec.components = remapRefs(rec.components, map)
                copies.append(rec)
            }
            let at = (working.indexOf(root) ?? 0) + ids.count
            let cmd = EditCommand.restore(copies, index: at)
            try cmd.apply(to: &working, registry: registry)
            commands.append(cmd)
            created.append(map[root]!)
        }
        guard !commands.isEmpty else { return [] }
        // o `working` já recebeu as cópias; aplica no documento real como um passo só
        try perform(.batch(commands))
        select(created)
        return created
    }

    private func remapRefs(_ comps: JSONObject, _ map: [String: String]) -> JSONObject {
        var out = comps
        for (name, data) in comps.members {
            guard let d = registry.descriptor(named: name), case .object(var fields) = data else { continue }
            for f in d.fields where f.type == .entityRef {
                if case .string(let s)? = fields[f.name], let new = map[s] { fields[f.name] = .string(new) }
            }
            out[name] = .object(fields)
        }
        return out
    }

    public enum DropPosition: Equatable { case inside, before, after }

    /// Regra do arrastar-e-soltar: dá para soltar `ids` em `target` na posição pedida? (não pode soltar uma entidade
    /// dentro de si mesma nem de um descendente, nem ao lado de si mesma como alvo único.)
    public func canDrop(_ ids: [String], on target: String, _ position: DropPosition) -> Bool {
        let roots = ids.filter { scene.contains($0) }
        guard !roots.isEmpty, scene.contains(target) else { return false }
        for id in roots {
            if id == target { return false }
            if scene.subtree(of: id).contains(target) { return false }
        }
        return true
    }

    /// Solta `ids` (as raízes, na ordem atual do documento) em `target`: dentro (último filho), antes ou depois dele.
    /// Tudo num passo só de desfazer; uma entidade que já está no lugar certo não gera comando.
    public func drop(_ ids: [String], on target: String, _ position: DropPosition) throws {
        guard canDrop(ids, on: target, position) else { throw EditorError.invalidValue(path: "drop", expected: "alvo válido") }
        let set = Set(ids)
        let roots = scene.entities.map(\.id).filter { id in
            guard set.contains(id) else { return false }
            var p = scene.entity(id)?.parent
            while let cur = p { if set.contains(cur) { return false }; p = scene.entity(cur)?.parent }
            return true
        }
        var work = scene
        var commands: [EditCommand] = []
        var anchor: String?   // irmão depois do qual vai a próxima entidade (mantém a ordem relativa do grupo)
        for id in roots {
            let cmd: EditCommand
            switch position {
            case .inside:
                let last = work.children(of: target).last { $0 != id }
                cmd = .reparent(entity: id, parent: target, after: anchor ?? last)
            case .after:
                cmd = .reparent(entity: id, parent: work.entity(target)?.parent, after: anchor ?? target)
            case .before:
                let parent = work.entity(target)?.parent
                let sibs = work.children(of: parent).filter { $0 != id }
                let idx = sibs.firstIndex(of: target) ?? 0
                cmd = .reparent(entity: id, parent: parent, after: anchor ?? (idx == 0 ? nil : sibs[idx - 1]))
            }
            try cmd.apply(to: &work, registry: registry)
            commands.append(cmd)
            anchor = id
        }
        guard !commands.isEmpty else { return }
        try perform(commands.count == 1 ? commands[0] : .batch(commands))
    }

    public func reparent(_ id: String, to parent: String?, after sibling: String? = nil) throws {
        try perform(.reparent(entity: id, parent: parent, after: sibling))
    }

    /// Move a entidade uma posição entre os irmãos (`-1` sobe, `+1` desce). Nada acontece nas pontas.
    public func nudge(_ id: String, by delta: Int) throws {
        guard let e = scene.entity(id) else { return }
        let sibs = scene.children(of: e.parent)
        guard let i = sibs.firstIndex(of: id) else { return }
        let target = i + delta
        guard target >= 0, target < sibs.count else { return }
        // vira o `after` do irmão que ficará imediatamente antes
        let without = sibs.filter { $0 != id }
        try perform(.reparent(entity: id, parent: e.parent, after: target == 0 ? nil : without[target - 1]))
    }

    /// Renomeia (nome de exibição; o `id` não muda), garantindo unicidade entre irmãos.
    public func rename(_ id: String, to name: String) throws {
        guard let e = scene.entity(id) else { return }
        let unique = uniqueName(name, under: e.parent, excluding: id)
        try perform(.setMeta(entity: id, name: unique, extra: e.extra))
    }
}
