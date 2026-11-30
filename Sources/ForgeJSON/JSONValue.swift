// Copyright © 2026 Luan Aiezza.

import Foundation

/// Número JSON guardado como **texto**: nada é perdido na leitura e cada campo pode ser interpretado como
/// `Int64`, `Double` ou `Float` direto do texto (sem arredondar duas vezes).
public struct JSONNumber: Equatable, Sendable {
    public let text: String

    public init(text: String) { self.text = text }
    public init(int: Int64) { text = String(int) }
    public init(double: Double) { text = NumberFormat.canonical(double) }
    public init(float: Float) { text = NumberFormat.canonical(float) }

    /// Só literais inteiros (sem `.`, `e`, `E`) dentro de ±2⁵³.
    public var int64: Int64? {
        guard !text.contains(where: { ".eE".contains($0) }), let v = Int64(text) else { return nil }
        return v
    }
    public var double: Double? { Double(text) }
    /// Direto do texto: `Float("0.1")`, não `Float(Double("0.1"))`.
    public var float: Float? { Float(text) }
}

/// Objeto com a **ordem das chaves preservada**.
public struct JSONObject: Equatable, Sendable {
    public private(set) var keys: [String] = []
    public private(set) var values: [JSONValue] = []

    public init() {}
    public init(_ pairs: [(String, JSONValue)]) {
        for (k, v) in pairs { self[k] = v }
    }

    public var count: Int { keys.count }
    public var members: [(key: String, value: JSONValue)] { zip(keys, values).map { ($0, $1) } }

    public subscript(key: String) -> JSONValue? {
        get { keys.firstIndex(of: key).map { values[$0] } }
        set {
            if let i = keys.firstIndex(of: key) {
                if let newValue { values[i] = newValue } else { keys.remove(at: i); values.remove(at: i) }
            } else if let newValue {
                keys.append(key); values.append(newValue)
            }
        }
    }

    /// Para o leitor: acrescenta sem procurar (o chamador já garantiu chave única).
    mutating func appendUnchecked(_ key: String, _ value: JSONValue) { keys.append(key); values.append(value) }
}

public indirect enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(JSONNumber)
    case string(String)
    case array([JSONValue])
    case object(JSONObject)

    public static func int(_ v: Int64) -> JSONValue { .number(JSONNumber(int: v)) }
    public static func float(_ v: Float) -> JSONValue { .number(JSONNumber(float: v)) }
    public static func double(_ v: Double) -> JSONValue { .number(JSONNumber(double: v)) }
}
