// Copyright © 2026 Luan Aiezza.

import Foundation

/// When an object/array goes on a single line.
public enum InlinePolicy: Equatable, Sendable {
    /// Never (one element per line; empty `[]` and `{}` stay inline).
    case never
    /// If the compact form fits in `width` characters.
    case width(Int)
    /// Only if the **field name** is in the set (coming from the component registry).
    case hinted(Set<String>)
    /// If the name is in the set, or it holds only scalars and the compact form fits in `width`.
    case hybrid(Set<String>, width: Int)
    /// If the name is in the set, or it holds only scalars and at most `maxScalars` elements.
    /// **Independent of text length**: lengthening a string never reflows lines.
    case hybridCount(Set<String>, maxScalars: Int)
}

/// Canonical writer: key order preserved, 2 spaces, LF, trailing newline, UTF-8 NFC, numbers in minimal
/// form (`NumberFormat`). Pure function of the value: the same value yields the same bytes.
public struct JSONWriter {
    public var policy: InlinePolicy = .width(80)
    public init(policy: InlinePolicy = .width(80)) { self.policy = policy }

    public static func write(_ value: JSONValue, policy: InlinePolicy = .width(80)) -> [UInt8] {
        Array(JSONWriter(policy: policy).text(value).utf8)
    }

    public func text(_ value: JSONValue) -> String {
        var out = ""
        write(value, key: nil, indent: 0, into: &out)
        out += "\n"
        return out
    }

    // MARK: writing

    private func write(_ value: JSONValue, key: String?, indent: Int, into out: inout String) {
        switch value {
        case .array(let items) where !items.isEmpty:
            if inline(value, key: key) { out += compact(value); return }
            out += "[\n"
            for (i, item) in items.enumerated() {
                out += String(repeating: " ", count: indent + 2)
                write(item, key: nil, indent: indent + 2, into: &out)
                out += i == items.count - 1 ? "\n" : ",\n"
            }
            out += String(repeating: " ", count: indent) + "]"
        case .object(let object) where object.count > 0:
            if inline(value, key: key) { out += compact(value); return }
            out += "{\n"
            let members = object.members
            for (i, member) in members.enumerated() {
                out += String(repeating: " ", count: indent + 2) + Self.quote(member.key) + ": "
                write(member.value, key: member.key, indent: indent + 2, into: &out)
                out += i == members.count - 1 ? "\n" : ",\n"
            }
            out += String(repeating: " ", count: indent) + "}"
        default:
            out += compact(value)
        }
    }

    private func inline(_ value: JSONValue, key: String?) -> Bool {
        switch policy {
        case .never: return false
        case .width(let w): return fits(value, within: w)
        case .hinted(let keys): return key.map(keys.contains) ?? false
        case .hybrid(let keys, let w):
            if let key, keys.contains(key) { return true }
            return Self.holdsOnlyScalars(value) && fits(value, within: w)
        case .hybridCount(let keys, let n):
            if let key, keys.contains(key) { return true }
            return Self.holdsOnlyScalars(value) && Self.elementCount(value) <= n
        }
    }

    /// `compact(value).count <= limit` without building the whole text: gives up as soon as it passes the limit
    /// (otherwise each level would rewrite the whole document: quadratic cost in depth).
    private func fits(_ value: JSONValue, within limit: Int) -> Bool {
        var budget = limit
        return consume(value, &budget)
    }

    private func consume(_ value: JSONValue, _ budget: inout Int) -> Bool {
        switch value {
        case .array(let items):
            budget -= 2
            for (i, item) in items.enumerated() {
                if i > 0 { budget -= 2 }
                if budget < 0 || !consume(item, &budget) { return false }
            }
        case .object(let o):
            budget -= 2
            for (i, member) in o.members.enumerated() {
                if i > 0 { budget -= 2 }
                budget -= Self.quote(member.key).unicodeScalars.count + 2
                if budget < 0 || !consume(member.value, &budget) { return false }
            }
        default:
            budget -= compact(value).unicodeScalars.count
        }
        return budget >= 0
    }

    private static func elementCount(_ value: JSONValue) -> Int {
        switch value {
        case .array(let items): return items.count
        case .object(let o): return o.count
        default: return 1
        }
    }

    private static func holdsOnlyScalars(_ value: JSONValue) -> Bool {
        switch value {
        case .array(let items): return items.allSatisfy { if case .array = $0 { false } else if case .object = $0 { false } else { true } }
        case .object(let o): return o.values.allSatisfy { if case .array = $0 { false } else if case .object = $0 { false } else { true } }
        default: return true
        }
    }

    /// Single-line form: `{"a": 1, "b": [1, 2]}`.
    public func compact(_ value: JSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return NumberFormat.canonical(text: n.text)
        case .string(let s): return Self.quote(s)
        case .array(let items): return "[" + items.map(compact).joined(separator: ", ") + "]"
        case .object(let o):
            return "{" + o.members.map { Self.quote($0.key) + ": " + compact($0.value) }.joined(separator: ", ") + "}"
        }
    }

    /// Fixed minimal escapes: `\" \\ \b \f \n \r \t`, the rest of U+0000-U+001F as lowercase `\u00xx`;
    /// `/`, DEL, U+2028/2029 and everything else are written as UTF-8, normalized to NFC.
    public static func quote(_ s: String) -> String {
        var out = "\""
        for scalar in s.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{00}"..."\u{1F}": out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}
