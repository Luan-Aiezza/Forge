// Copyright © 2026 Luan Aiezza.

import ForgeCore

/// Para que serve o campo (ADR 0010; espelha `PROPERTY_USAGE_*` do Godot).
public enum FieldUsage: String, Sendable {
    case persisted      // vai para o arquivo e aparece no inspetor
    case runtimeOnly    // estado de execução: não é salvo
    case editorOnly     // metadado do editor
    case readOnly       // aparece, mas não se edita
}

/// Dicas do campo. O macro `@Field(...)` repassa os argumentos para cá.
public struct FieldOptions: Sendable {
    public var min: Double?
    public var max: Double?
    public var step: Double?
    public var multiline = false
    public var assetKind: String?
    public var usage: FieldUsage = .persisted
    public var animatable = false
    public var angle = false

    public init(min: Double? = nil, max: Double? = nil, step: Double? = nil, multiline: Bool = false,
                assetKind: String? = nil, usage: FieldUsage = .persisted, animatable: Bool = false, angle: Bool = false) {
        self.min = min; self.max = max; self.step = step; self.multiline = multiline
        self.assetKind = assetKind; self.usage = usage; self.animatable = animatable; self.angle = angle
    }
}

public struct FieldDescriptor: Sendable {
    public let name: String
    public let type: FieldType
    public let defaultValue: FieldValue
    public let options: FieldOptions
    public let enumCases: [String]
}

public struct ComponentDescriptor: Sendable {
    public let name: String
    public let version: Int
    public let aliases: [String]
    public let fields: [FieldDescriptor]
    public let swiftType: String

    let readField: @Sendable (World, Entity, Int) -> FieldValue?
    let writeField: @Sendable (inout World, Entity, Int, FieldValue) -> Bool
    let hasComponent: @Sendable (World, Entity) -> Bool
    let addDefault: @Sendable (inout World, Entity) -> Void
    let removeComponent: @Sendable (inout World, Entity) -> Bool

    public func fieldIndex(_ name: String) -> Int? { fields.firstIndex { $0.name == name } }
}

/// Um campo declarado pelo macro, ligado ao `WritableKeyPath` do componente.
public struct Field<C: RegisteredComponent>: Sendable {
    let name: String
    let type: FieldType
    let options: FieldOptions
    let enumCases: [String]
    let defaultValue: FieldValue
    let get: @Sendable (C) -> FieldValue
    let set: @Sendable (inout C, FieldValue) -> Bool

    public init<V: FieldConvertible>(_ name: String, _ keyPath: WritableKeyPath<C, V> & Sendable, options: FieldOptions = .init()) {
        self.init(name, keyPath, options: options, enumCases: [])
    }

    public init<V: FieldEnum>(_ name: String, _ keyPath: WritableKeyPath<C, V> & Sendable, options: FieldOptions = .init()) {
        self.init(name, keyPath, options: options, enumCases: V.allCases.map(\.rawValue))
    }

    private init<V: FieldConvertible>(_ name: String, _ keyPath: WritableKeyPath<C, V> & Sendable,
                                      options: FieldOptions, enumCases: [String]) {
        self.name = name
        self.type = V.fieldType
        self.options = options
        self.defaultValue = C()[keyPath: keyPath].fieldValue
        self.enumCases = enumCases
        self.get = { $0[keyPath: keyPath].fieldValue }
        self.set = { c, value in
            guard let v = V(fieldValue: value) else { return false }
            c[keyPath: keyPath] = v
            return true
        }
    }
}
