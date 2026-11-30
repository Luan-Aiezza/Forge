// Copyright © 2026 Luan Aiezza.

import Foundation

/// Quando um objeto/array vai numa linha só.
public enum InlinePolicy: Equatable, Sendable {
    /// Nunca (um elemento por linha; `[]` e `{}` vazios continuam inline).
    case never
    /// Se a forma compacta couber em `width` caracteres.
    case width(Int)
    /// Só se o **nome do campo** estiver no conjunto (vindo do registro de componentes).
    case hinted(Set<String>)
    /// Se o nome estiver no conjunto, ou se contiver só escalares e a forma compacta couber em `width`.
    case hybrid(Set<String>, width: Int)
    /// Se o nome estiver no conjunto, ou se contiver só escalares e no máximo `maxScalars` elementos.
    /// **Não depende do comprimento do texto**: alongar uma string nunca reflui as linhas.
    case hybridCount(Set<String>, maxScalars: Int)
}

/// Escritor canônico: ordem das chaves preservada, 2 espaços, LF, quebra de linha final, UTF-8 NFC,
/// números no formato mínimo (`NumberFormat`). Função pura do valor: o mesmo valor gera os mesmos bytes.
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

    // MARK: escrita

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

    /// `compact(value).count <= limit` sem montar o texto inteiro: desiste assim que passa do limite
    /// (senão cada nível reescreveria o documento todo: custo quadrático na profundidade).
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

    /// Forma numa linha só: `{"a": 1, "b": [1, 2]}`.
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

    /// Escapes mínimos e fixos: `\" \\ \b \f \n \r \t`, o resto de U+0000–U+001F como `\u00xx` (minúsculo);
    /// `/`, DEL, U+2028/2029 e todo o resto saem como UTF-8, normalizado para NFC.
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
