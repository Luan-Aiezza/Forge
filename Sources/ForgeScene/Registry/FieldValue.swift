// Copyright © 2026 Luan Aiezza.

import ForgeCore

/// A field value without a static type; what the inspector, animation and live edit exchange with the registry.
public enum FieldValue: Equatable, Sendable {
    case bool(Bool)
    case int(Int64)
    case float(Float)
    case string(String)
    case vec2(SIMD2<Float>)
    case color(SIMD4<Float>)
    case entityRef(Entity?)
    /// An empty path means no asset (`null` in the file).
    case assetRef(AssetRef)

    public var type: FieldType {
        switch self {
        case .bool: .bool
        case .int: .int
        case .float: .float
        case .string: .string
        case .vec2: .vec2
        case .color: .color
        case .entityRef: .entityRef
        case .assetRef: .assetRef
        }
    }
}

/// Field types (closed set). `enumeration` carries its cases in the descriptor.
public enum FieldType: String, Sendable, CaseIterable {
    case bool, int, float, string, vec2, color, entityRef, assetRef, enumeration
}

/// A Swift type that converts to and from `FieldValue`.
public protocol FieldConvertible: Sendable {
    static var fieldType: FieldType { get }
    var fieldValue: FieldValue { get }
    init?(fieldValue: FieldValue)
}

extension Bool: FieldConvertible {
    public static var fieldType: FieldType { .bool }
    public var fieldValue: FieldValue { .bool(self) }
    public init?(fieldValue: FieldValue) { guard case .bool(let v) = fieldValue else { return nil }; self = v }
}

extension Int: FieldConvertible {
    public static var fieldType: FieldType { .int }
    public var fieldValue: FieldValue { .int(Int64(self)) }
    public init?(fieldValue: FieldValue) {
        switch fieldValue {
        case .int(let v): guard let i = Int(exactly: v) else { return nil }; self = i
        default: return nil
        }
    }
}

extension Float: FieldConvertible {
    public static var fieldType: FieldType { .float }
    public var fieldValue: FieldValue { .float(self) }
    public init?(fieldValue: FieldValue) {
        switch fieldValue {
        case .float(let v): self = v
        case .int(let v): self = Float(v)   // an integer is accepted as a float (inspector, JSON `1`)
        default: return nil
        }
    }
}

extension String: FieldConvertible {
    public static var fieldType: FieldType { .string }
    public var fieldValue: FieldValue { .string(self) }
    public init?(fieldValue: FieldValue) { guard case .string(let v) = fieldValue else { return nil }; self = v }
}

extension SIMD2<Float>: FieldConvertible {
    public static var fieldType: FieldType { .vec2 }
    public var fieldValue: FieldValue { .vec2(self) }
    public init?(fieldValue: FieldValue) { guard case .vec2(let v) = fieldValue else { return nil }; self = v }
}

extension SIMD4<Float>: FieldConvertible {
    public static var fieldType: FieldType { .color }
    public var fieldValue: FieldValue { .color(self) }
    public init?(fieldValue: FieldValue) { guard case .color(let v) = fieldValue else { return nil }; self = v }
}

extension Optional: FieldConvertible where Wrapped == Entity {
    public static var fieldType: FieldType { .entityRef }
    public var fieldValue: FieldValue { .entityRef(self) }
    public init?(fieldValue: FieldValue) { guard case .entityRef(let v) = fieldValue else { return nil }; self = v }
}

extension AssetRef: FieldConvertible {
    public static var fieldType: FieldType { .assetRef }
    public var fieldValue: FieldValue { .assetRef(self) }
    public init?(fieldValue: FieldValue) { guard case .assetRef(let v) = fieldValue else { return nil }; self = v }
    public var isNone: Bool { path.isEmpty }
}

/// String enum: the case is a string in the file and a dropdown in the inspector.
public protocol FieldEnum: FieldConvertible, RawRepresentable, CaseIterable where RawValue == String {}
extension FieldEnum {
    public static var fieldType: FieldType { .enumeration }
    public var fieldValue: FieldValue { .string(rawValue) }
    public init?(fieldValue: FieldValue) {
        guard case .string(let s) = fieldValue, let v = Self(rawValue: s) else { return nil }
        self = v
    }
}

/// Subfields (`tint.a`, `position.x`), used by animation and the inspector.
extension FieldValue {
    static let vec2Names = ["x", "y"]
    static let colorNames = ["r", "g", "b", "a"]

    public func sub(_ name: String) -> FieldValue? {
        switch self {
        case .vec2(let v): FieldValue.vec2Names.firstIndex(of: name).map { .float(v[$0]) }
        case .color(let v): FieldValue.colorNames.firstIndex(of: name).map { .float(v[$0]) }
        default: nil
        }
    }

    public func setting(sub name: String, to value: FieldValue) -> FieldValue? {
        guard case .float(let f) = (value.type == .int ? Float(fieldValue: value).map(FieldValue.float) : value) else { return nil }
        switch self {
        case .vec2(var v):
            guard let i = FieldValue.vec2Names.firstIndex(of: name) else { return nil }
            v[i] = f; return .vec2(v)
        case .color(var v):
            guard let i = FieldValue.colorNames.firstIndex(of: name) else { return nil }
            v[i] = f; return .color(v)
        default: return nil
        }
    }
}
