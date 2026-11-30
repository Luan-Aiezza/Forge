// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeScene

/// A prebuilt entity (or subtree) with the right components, like a Godot node type.
/// Underneath it is still ECS (entity + components); the template only adds a name, icon, category and shortcut.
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
    /// Display name.
    public var name: String
    public var category: String
    /// Godot equivalent, also searchable: "Sprite2D", "RigidBody2D"...
    public var godotName: String?
    /// SF Symbol name.
    public var icon: String
    public var summary: String
    public var tags: [String]
    /// Default name of a new entity ("Sprite", "Body"...).
    public var baseName: String
    public var components: [(String, JSONObject)]
    public var children: [Child]
    /// Components an entity must have to be recognized as this type.
    public var signature: [String]
    /// Field values that narrow recognition (e.g. `collider.isTrigger == true` is an `Area2D`).
    public var signatureValues: [(component: String, field: String, value: JSONValue)]
    /// `false` for project-defined templates, which win over built-ins when recognizing entities.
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

    // MARK: Search

    /// Lowercased text with diacritics removed.
    static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }

    /// Like Godot's "Create New Node" dialog: every term must appear in the name, Godot name, tags, category or summary.
    /// Results are ranked by relevance (exact name > prefix > contains) and stable.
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

    // MARK: Recognition

    /// The template that best describes the entity (for the tree icon and label). Without `transform` or anything recognizable: "Node".
    public func kind(of entity: EntityRecord, registry: ComponentRegistry = .standard()) -> NodeTemplate {
        var names = Set<String>()
        for key in entity.components.keys { names.insert(registry.descriptor(named: key)?.name ?? key) }
        var best: (Int, NodeTemplate)?
        for t in templates where !t.signature.isEmpty && t.signature.allSatisfy({ names.contains($0) }) {
            var score = t.signature.count * 10 + (t.isBuiltIn ? 0 : 1000)   // a project template that recognizes the entity beats a built-in one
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
