// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeJSON

/// Componente registrável: o macro `@Component` gera `componentName`, `fields` etc.
public protocol RegisteredComponent: Component {
    /// Todos os campos precisam ter valor padrão: `C()` é a fonte dos defaults.
    init()
    static var componentName: String { get }
    static var componentVersion: Int { get }
    static var componentAliases: [String] { get }
    static var fields: [Field<Self>] { get }
    /// Chamado depois de cada `set` pelo registro (invalidar caches, etc.).
    mutating func didMutate(field: String)
}

extension RegisteredComponent {
    public static var componentVersion: Int { 1 }
    public static var componentAliases: [String] { [] }
    public mutating func didMutate(field: String) {}
}

public enum RegistryError: Error, Equatable {
    case unknownComponent(String)
    case unknownField(component: String, field: String)
    case unknownSubfield(FieldPath)
    case missingComponent(entity: Entity, component: String)
    case typeMismatch(path: FieldPath, expected: FieldType, got: FieldType)
    case readOnly(FieldPath)
    case duplicateName(String)
}

public struct ComponentRegistry: Sendable {
    public private(set) var descriptors: [ComponentDescriptor] = []
    private var byName: [String: Int] = [:]   // nomes e aliases

    public init() {}

    public mutating func register<C: RegisteredComponent>(_ type: C.Type) throws {
        let names = [C.componentName] + C.componentAliases
        if let clash = names.first(where: { byName[$0] != nil }) { throw RegistryError.duplicateName(clash) }
        let fields = C.fields
        let descriptor = ComponentDescriptor(
            name: C.componentName, version: C.componentVersion, aliases: C.componentAliases,
            fields: fields.map { FieldDescriptor(name: $0.name, type: $0.type, defaultValue: $0.defaultValue,
                                                 options: $0.options, enumCases: $0.enumCases) },
            swiftType: String(describing: C.self),
            readField: { world, entity, i in world.get(C.self, for: entity).map { fields[i].get($0) } },
            writeField: { world, entity, i, value in
                guard var c = world.get(C.self, for: entity), fields[i].set(&c, value) else { return false }
                c.didMutate(field: fields[i].name)
                world.insert(c, to: entity)
                return true
            },
            hasComponent: { world, entity in world.has(C.self, entity) },
            addDefault: { world, entity in world.insert(C(), to: entity) },
            removeComponent: { world, entity in world.remove(C.self, from: entity) }
        )
        for n in names { byName[n] = descriptors.count }
        descriptors.append(descriptor)
    }

    public func descriptor(named name: String) -> ComponentDescriptor? { byName[name].map { descriptors[$0] } }

    private func resolve(_ path: FieldPath) throws -> (ComponentDescriptor, Int) {
        guard let d = descriptor(named: path.component) else { throw RegistryError.unknownComponent(path.component) }
        guard let i = d.fieldIndex(path.field) else { throw RegistryError.unknownField(component: d.name, field: path.field) }
        return (d, i)
    }

    public func get(_ path: FieldPath, of entity: Entity, in world: World) throws -> FieldValue {
        let (d, i) = try resolve(path)
        guard let v = d.readField(world, entity, i) else { throw RegistryError.missingComponent(entity: entity, component: d.name) }
        guard let sub = path.sub else { return v }
        guard let s = v.sub(sub) else { throw RegistryError.unknownSubfield(path) }
        return s
    }

    public func set(_ path: FieldPath, of entity: Entity, in world: inout World, to value: FieldValue) throws {
        let (d, i) = try resolve(path)
        let field = d.fields[i]
        guard field.options.usage != .readOnly else { throw RegistryError.readOnly(path) }
        guard let current = d.readField(world, entity, i) else { throw RegistryError.missingComponent(entity: entity, component: d.name) }
        var newValue = value
        if let sub = path.sub {
            guard let merged = current.setting(sub: sub, to: value) else {
                if current.sub(sub) == nil { throw RegistryError.unknownSubfield(path) }
                throw RegistryError.typeMismatch(path: path, expected: .float, got: value.type)
            }
            newValue = merged
        }
        guard d.writeField(&world, entity, i, newValue) else {
            throw RegistryError.typeMismatch(path: path, expected: field.type, got: value.type)
        }
    }

    public func has(_ component: String, _ entity: Entity, in world: World) throws -> Bool {
        guard let d = descriptor(named: component) else { throw RegistryError.unknownComponent(component) }
        return d.hasComponent(world, entity)
    }

    public func add(_ component: String, to entity: Entity, in world: inout World) throws {
        guard let d = descriptor(named: component) else { throw RegistryError.unknownComponent(component) }
        d.addDefault(&world, entity)
    }

    @discardableResult
    public func remove(_ component: String, from entity: Entity, in world: inout World) throws -> Bool {
        guard let d = descriptor(named: component) else { throw RegistryError.unknownComponent(component) }
        return d.removeComponent(&world, entity)
    }
}

// MARK: - `forge export-schema` (ADR 0011)

extension ComponentRegistry {
    /// Schema determinístico: componentes ordenados por nome; campos na ordem de declaração.
    public func exportSchema() -> JSONValue {
        func jsonValue(_ v: FieldValue) -> JSONValue { v.json }
        let comps = descriptors.sorted { $0.name < $1.name }.map { d -> JSONValue in
            let fields = d.fields.map { f -> JSONValue in
                var o: [(String, JSONValue)] = [("name", .string(f.name)), ("type", .string(f.type.rawValue)),
                                                ("default", jsonValue(f.defaultValue))]
                if let m = f.options.min { o.append(("min", .float(Float(m)))) }
                if let m = f.options.max { o.append(("max", .float(Float(m)))) }
                if let s = f.options.step { o.append(("step", .float(Float(s)))) }
                if f.options.multiline { o.append(("multiline", .bool(true))) }
                if let k = f.options.assetKind { o.append(("assetKind", .string(k))) }
                if f.options.usage != .persisted { o.append(("usage", .string(f.options.usage.rawValue))) }
                if f.options.animatable { o.append(("animatable", .bool(true))) }
                if f.options.angle { o.append(("angle", .bool(true))) }
                if !f.enumCases.isEmpty { o.append(("cases", .array(f.enumCases.map { .string($0) }))) }
                return .object(JSONObject(o))
            }
            var o: [(String, JSONValue)] = [("name", .string(d.name)), ("version", .int(Int64(d.version)))]
            if !d.aliases.isEmpty { o.append(("aliases", .array(d.aliases.map { .string($0) }))) }
            o.append(("fields", .array(fields)))
            return .object(JSONObject(o))
        }
        return .object(JSONObject([("schemaVersion", .int(1)), ("components", .array(comps))]))
    }
}
