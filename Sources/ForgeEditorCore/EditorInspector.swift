// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene

public enum EditorError: Error, Equatable {
    case unknownEntity(String), unknownComponent(String), unknownField(String), invalidValue(path: String, expected: String), componentExists(String)
    case readOnly(String)
}

/// Campo do inspetor, gerado do registro (E.4): o inspetor não conhece componente nenhum de antemão.
public struct InspectorField: Equatable {
    public var name: String
    public var type: FieldType
    /// Valor efetivo (o do arquivo ou o padrão do registro).
    public var value: JSONValue
    public var defaultValue: JSONValue
    /// `false` quando o arquivo não tem o campo (vale o padrão): o inspetor mostra "restaurar" só se `true`.
    public var isOverridden: Bool
    public var enumCases: [String]
    public var min: Double?, max: Double?, step: Double?
    public var multiline: Bool
    public var animatable: Bool
    public var isAngle: Bool
    public var readOnly: Bool
    public var assetKind: String?
    /// `x/y` para vec2, `r/g/b/a` para cor: o inspetor pode editar por componente.
    public var subfields: [String]
}

public struct InspectorSection: Equatable {
    public var component: String
    public var isKnown: Bool
    public var fields: [InspectorField]
    /// Componente desconhecido: JSON cru, somente leitura, preservado.
    public var raw: JSONValue?
}

extension EditorDocument {
    /// Chave do componente como está no arquivo (pode ser um alias).
    private func fileKey(_ component: String, in e: EntityRecord) -> String? {
        if e.components[component] != nil { return component }
        guard let d = registry.descriptor(named: component) else { return nil }
        return e.components.keys.first { registry.descriptor(named: $0)?.name == d.name }
    }

    public func inspector(for id: String) -> [InspectorSection] {
        guard let e = scene.entity(id) else { return [] }
        return e.components.members.map { name, data in
            guard let d = registry.descriptor(named: name), case .object(let fields) = data else {
                return InspectorSection(component: name, isKnown: false, fields: [], raw: data)
            }
            let list = d.fields.filter { $0.options.usage != .runtimeOnly && $0.options.usage != .editorOnly }.map { f -> InspectorField in
                let def = f.defaultValue.json
                let raw = fields[f.name]
                var subs: [String] = []
                if f.type == .vec2 { subs = ["x", "y"] } else if f.type == .color { subs = ["r", "g", "b", "a"] }
                return InspectorField(name: f.name, type: f.type, value: raw ?? def, defaultValue: def, isOverridden: raw != nil && f.parse(raw!) != f.defaultValue,
                                      enumCases: f.enumCases, min: f.options.min, max: f.options.max, step: f.options.step, multiline: f.options.multiline,
                                      animatable: f.options.animatable, isAngle: f.options.angle, readOnly: f.options.usage == .readOnly,
                                      assetKind: f.options.assetKind, subfields: subs)
            }
            return InspectorSection(component: d.name, isKnown: true, fields: list, raw: nil)
        }
    }

    /// Componentes do registro que a entidade ainda não tem (menu "adicionar componente").
    public func availableComponents(for id: String) -> [String] {
        guard let e = scene.entity(id) else { return [] }
        let have = Set(e.components.keys.compactMap { registry.descriptor(named: $0)?.name })
        return registry.descriptors.map(\.name).filter { !have.contains($0) }.sorted()
    }

    public func setField(_ id: String, component: String, field: String, value: JSONValue) throws {
        guard let e = scene.entity(id) else { throw EditorError.unknownEntity(id) }
        guard let d = registry.descriptor(named: component), let fi = d.fieldIndex(field) else {
            throw registry.descriptor(named: component) == nil ? EditorError.unknownComponent(component) : EditorError.unknownField("\(component).\(field)")
        }
        guard let key = fileKey(component, in: e) else { throw EditorError.unknownComponent("\(id)/\(component)") }
        let f = d.fields[fi]
        if f.options.usage == .readOnly { throw EditorError.readOnly("\(component).\(field)") }
        guard f.parse(value) != nil else { throw EditorError.invalidValue(path: "\(component).\(field)", expected: f.type.rawValue) }
        try perform(.setField(entity: id, component: key, field: f.name, value: value))
    }

    /// Edita um subcampo (`position.x`): troca só o elemento do vetor.
    public func setSubfield(_ id: String, component: String, field: String, sub: String, value: Float) throws {
        let section = inspector(for: id).first { $0.component == (registry.descriptor(named: component)?.name ?? component) }
        guard let f = section?.fields.first(where: { $0.name == field }), let idx = f.subfields.firstIndex(of: sub), case .array(var parts) = f.value, idx < parts.count else {
            throw EditorError.unknownField("\(component).\(field).\(sub)")
        }
        parts[idx] = .float(value)
        try setField(id, component: component, field: field, value: .array(parts))
    }

    /// Volta o campo ao padrão (remove do arquivo).
    public func resetField(_ id: String, component: String, field: String) throws {
        guard let e = scene.entity(id), let key = fileKey(component, in: e), case .object(let fields)? = e.components[key], fields[field] != nil else { return }
        try perform(.setField(entity: id, component: key, field: field, value: nil))
    }

    public func addComponent(_ id: String, _ name: String) throws {
        guard let e = scene.entity(id) else { throw EditorError.unknownEntity(id) }
        guard let d = registry.descriptor(named: name) else { throw EditorError.unknownComponent(name) }
        guard fileKey(name, in: e) == nil else { throw EditorError.componentExists(d.name) }
        try perform(.addComponent(entity: id, component: d.name, data: JSONObject(), index: nil))
    }

    public func removeComponent(_ id: String, _ name: String) throws {
        guard let e = scene.entity(id), let key = fileKey(name, in: e) ?? (e.components[name] != nil ? name : nil) else { throw EditorError.unknownComponent(name) }
        try perform(.removeComponent(entity: id, component: key))
    }
}
