// Copyright © 2026 Luan Aiezza.

import Foundation

/// JSON number stored as **text**: nothing is lost on read and each field can be interpreted as
/// `Int64`, `Double` or `Float` straight from the text (no double rounding).
public struct JSONNumber: Equatable, Sendable {
    public let text: String

    public init(text: String) { self.text = text }
    public init(int: Int64) { text = String(int) }
    public init(double: Double) { text = NumberFormat.canonical(double) }
    public init(float: Float) { text = NumberFormat.canonical(float) }

    /// Integer literals only (no `.`, `e`, `E`) within +/-2^53.
    public var int64: Int64? {
        guard !text.contains(where: { ".eE".contains($0) }), let v = Int64(text) else { return nil }
        return v
    }
    public var double: Double? { Double(text) }
    /// Straight from the text: `Float("0.1")`, not `Float(Double("0.1"))`.
    public var float: Float? { Float(text) }
}

/// Object that **preserves key order**.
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

    /// For the reader: appends without searching (the caller already guaranteed a unique key).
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
