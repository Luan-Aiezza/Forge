// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// Modelo de nó: uma entidade (ou subárvore) pré-montada com os componentes certos, como os tipos de nó do Godot.
/// O Forge continua sendo ECS por baixo (entidade + componentes); o modelo só dá nome, ícone, categoria e atalho.
public struct NodeTemplate: Equatable, Identifiable, Sendable {
    public struct Child: Equatable, Sendable {
        public var name: String
        public var components: [(String, JSONObject)]
        public var children: [Child]
        public init(name: String, components: [(String, JSONObject)] = [], children: [Child] = []) { self.name = name; self.components = components; self.children = children }
        public static func == (a: Child, b: Child) -> Bool {
            a.name == b.name && a.children == b.children && a.components.count == b.components.count
                && zip(a.components, b.components).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        }
    }

    public var id: String
    /// Nome exibido (português).
    public var name: String
    public var category: String
    /// Nome do equivalente no Godot (também entra na busca): "Sprite2D", "RigidBody2D"…
    public var godotName: String?
    /// Nome de um SF Symbol para a UI.
    public var icon: String
    public var summary: String
    public var tags: [String]
    /// Nome-base da entidade nova ("Sprite", "Corpo"…).
    public var baseName: String
    public var components: [(String, JSONObject)]
    public var children: [Child]
    /// Componentes que a entidade precisa ter para ser **reconhecida** como deste tipo.
    public var signature: [String]
    /// Valores que reforçam o reconhecimento (ex.: `collider.isTrigger == true` é uma `Area2D`).
    public var signatureValues: [(component: String, field: String, value: JSONValue)]
    /// Só reconhece, não aparece em "adicionar nó" (ex.: tipos derivados).
    public var isBuiltIn = true

    public init(id: String, name: String, category: String, godotName: String? = nil, icon: String = "circle", summary: String = "", tags: [String] = [],
                baseName: String? = nil, components: [(String, JSONObject)] = [], children: [Child] = [], signature: [String]? = nil,
                signatureValues: [(component: String, field: String, value: JSONValue)] = []) {
        self.id = id; self.name = name; self.category = category; self.godotName = godotName; self.icon = icon; self.summary = summary; self.tags = tags
        self.baseName = baseName ?? name; self.components = components; self.children = children
        self.signature = signature ?? components.map(\.0)
        self.signatureValues = signatureValues
    }

    public static func == (a: NodeTemplate, b: NodeTemplate) -> Bool {
        a.id == b.id && a.name == b.name && a.category == b.category && a.godotName == b.godotName && a.icon == b.icon && a.summary == b.summary
            && a.tags == b.tags && a.baseName == b.baseName && a.signature == b.signature && a.children == b.children
            && a.components.count == b.components.count && zip(a.components, b.components).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
    }
}

public struct NodeCatalog: Sendable {
    public internal(set) var templates: [NodeTemplate]
    public var diagnostics: [Diagnostic] = []

    public init(templates: [NodeTemplate] = NodeCatalog.builtIn) { self.templates = templates }

    public func template(id: String) -> NodeTemplate? { templates.first { $0.id == id } }
    public var categories: [String] {
        var seen: [String] = []
        for t in templates where !seen.contains(t.category) { seen.append(t.category) }
        return seen
    }
    public func templates(in category: String) -> [NodeTemplate] { templates.filter { $0.category == category } }

    // MARK: busca

    /// Texto sem acento, minúsculo e sem espaços repetidos.
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    /// Busca como o diálogo "Create New Node": vários termos (todos precisam aparecer) em nome, nome do Godot, etiquetas,
    /// categoria e resumo. Resultados por relevância (nome exato > prefixo > contém), estável.
    public func search(_ query: String) -> [NodeTemplate] {
        let terms = Self.fold(query).split(separator: " ").map(String.init)
        guard !terms.isEmpty else { return templates }
        var scored: [(Int, Int, NodeTemplate)] = []
        for (i, t) in templates.enumerated() {
            let names = [t.name, t.godotName ?? "", t.id].map(Self.fold)
            let haystack = (names + t.tags.map(Self.fold) + [Self.fold(t.category), Self.fold(t.summary)]).joined(separator: " ")
            guard terms.allSatisfy({ haystack.contains($0) }) else { continue }
            var score = 0
            for term in terms {
                if names.contains(term) {
                    score += 100
                } else if names.contains(where: { $0.hasPrefix(term) }) {
                    score += 60
                } else if names.contains(where: { $0.contains(term) }) {
                    score += 40
                } else {
                    score += 10
                }
            }
            scored.append((score, i, t))
        }
        return scored.sorted { ($1.0, $0.1) < ($0.0, $1.1) }.map(\.2)
    }

    // MARK: reconhecimento

    /// O tipo que melhor descreve a entidade (para ícone e rótulo na árvore). Sem `transform` e sem nada reconhecível: "Nó".
    public func kind(of entity: EntityRecord, registry: ComponentRegistry = .standard()) -> NodeTemplate {
        var names = Set<String>()
        for key in entity.components.keys { names.insert(registry.descriptor(named: key)?.name ?? key) }
        var best: (Int, NodeTemplate)?
        for t in templates where !t.signature.isEmpty && t.signature.allSatisfy({ names.contains($0) }) {
            var score = t.signature.count * 10 + (t.isBuiltIn ? 0 : 1000)   // o modelo do projeto, se reconhece a entidade, vence o do código
            for v in t.signatureValues {
                guard case .object(let fields)? = entity.components[v.component] ?? entity.components.members.first(where: { registry.descriptor(named: $0.key)?.name == v.component })?.value,
                      let current = fields[v.field], Self.sameValue(current, v.value, registry: registry, component: v.component, field: v.field) else { score = -1; break }
                score += 5
            }
            if score > 0, best == nil || score > best!.0 { best = (score, t) }
        }
        if let best { return best.1 }
        return template(id: names.isEmpty ? "node" : "node2d") ?? NodeCatalog.builtIn[0]
    }

    private static func sameValue(_ a: JSONValue, _ b: JSONValue, registry: ComponentRegistry, component: String, field: String) -> Bool {
        if a == b { return true }
        guard let d = registry.descriptor(named: component), let i = d.fieldIndex(field) else { return false }
        return d.fields[i].parse(a) != nil && d.fields[i].parse(a) == d.fields[i].parse(b)
    }
}
