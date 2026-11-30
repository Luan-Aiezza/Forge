// Copyright © 2026 Luan Aiezza.

import Foundation

public struct JSONError: Error, Equatable, CustomStringConvertible {
    public var message: String
    /// Caminho do valor, ex.: `$.entities[3].position[1]`.
    public var path: String
    public var line: Int
    public var column: Int
    public var description: String { "\(line):\(column) em \(path): \(message)" }
}

/// Leitor estrito (RFC 8259): sem comentários, sem vírgula final, sem zeros à esquerda, sem BOM, sem chave
/// repetida, sem substituto UTF-16 solto. Inteiros literais acima de ±2⁵³ são **erro** (ADR 0002).
public struct JSONParser {
    public static let maxDepth = 256
    public static let maxSafeInteger: Int64 = 1 << 53

    private let bytes: [UInt8]
    private var pos = 0

    public static func parse(_ bytes: [UInt8]) throws -> JSONValue {
        var parser = JSONParser(bytes: bytes)
        return try parser.document()
    }

    public static func parse(_ text: String) throws -> JSONValue { try parse(Array(text.utf8)) }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    // MARK: erros

    private func fail(_ message: String, _ path: String, at offset: Int? = nil) -> JSONError {
        let target = min(offset ?? pos, bytes.count)
        var line = 1, column = 1
        for i in 0..<target {
            if bytes[i] == 0x0A { line += 1; column = 1 } else if bytes[i] & 0xC0 != 0x80 { column += 1 }
        }
        return JSONError(message: message, path: path, line: line, column: column)
    }

    // MARK: gramática

    private mutating func document() throws -> JSONValue {
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { throw fail("BOM não é permitido", "$", at: 0) }
        skipWhitespace()
        let value = try parseValue(path: "$", depth: 0)
        skipWhitespace()
        if pos < bytes.count { throw fail("conteúdo depois do valor", "$") }
        return value
    }

    private mutating func skipWhitespace() {
        while pos < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[pos]) { pos += 1 }
    }

    private mutating func parseValue(path: String, depth: Int) throws -> JSONValue {
        guard depth < Self.maxDepth else { throw fail("aninhamento acima de \(Self.maxDepth)", path) }
        guard pos < bytes.count else { throw fail("fim inesperado", path) }
        switch bytes[pos] {
        case UInt8(ascii: "{"): return try parseObject(path: path, depth: depth)
        case UInt8(ascii: "["): return try parseArray(path: path, depth: depth)
        case UInt8(ascii: "\""): return .string(try parseString(path: path))
        case UInt8(ascii: "t"): try expect("true", path); return .bool(true)
        case UInt8(ascii: "f"): try expect("false", path); return .bool(false)
        case UInt8(ascii: "n"): try expect("null", path); return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return .number(try parseNumber(path: path))
        default: throw fail("caractere inesperado '\(Character(UnicodeScalar(bytes[pos])))'", path)
        }
    }

    private mutating func expect(_ word: String, _ path: String) throws {
        let w = Array(word.utf8)
        guard bytes[pos...].starts(with: w) else { throw fail("esperava \(word)", path) }
        pos += w.count
    }

    private mutating func parseObject(path: String, depth: Int) throws -> JSONValue {
        pos += 1
        var object = JSONObject()
        var seen = Set<String>()
        skipWhitespace()
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "}") { pos += 1; return .object(object) }
        while true {
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == UInt8(ascii: "\"") else { throw fail("esperava chave entre aspas", path) }
            let keyOffset = pos
            let key = try parseString(path: path)
            // `Set<String>` do Swift compara por equivalência canônica: "é" (NFC) e "é" (NFD) são a mesma chave.
            guard seen.insert(key).inserted else { throw fail("chave repetida \"\(key)\"", path, at: keyOffset) }
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == UInt8(ascii: ":") else { throw fail("esperava ':'", "\(path).\(key)") }
            pos += 1
            skipWhitespace()
            object.appendUnchecked(key, try parseValue(path: "\(path).\(key)", depth: depth + 1))
            skipWhitespace()
            guard pos < bytes.count else { throw fail("fim inesperado", path) }
            if bytes[pos] == UInt8(ascii: ",") { pos += 1; continue }
            if bytes[pos] == UInt8(ascii: "}") { pos += 1; return .object(object) }
            throw fail("esperava ',' ou '}'", path)
        }
    }

    private mutating func parseArray(path: String, depth: Int) throws -> JSONValue {
        pos += 1
        var items: [JSONValue] = []
        skipWhitespace()
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "]") { pos += 1; return .array(items) }
        while true {
            skipWhitespace()
            items.append(try parseValue(path: "\(path)[\(items.count)]", depth: depth + 1))
            skipWhitespace()
            guard pos < bytes.count else { throw fail("fim inesperado", path) }
            if bytes[pos] == UInt8(ascii: ",") { pos += 1; continue }
            if bytes[pos] == UInt8(ascii: "]") { pos += 1; return .array(items) }
            throw fail("esperava ',' ou ']'", path)
        }
    }

    private mutating func parseNumber(path: String) throws -> JSONNumber {
        let start = pos
        func digits(_ p: inout Int) -> Int {
            let s = p
            while p < bytes.count, (0x30...0x39).contains(bytes[p]) { p += 1 }
            return p - s
        }
        var p = pos
        if bytes[p] == UInt8(ascii: "-") { p += 1 }
        guard p < bytes.count, (0x30...0x39).contains(bytes[p]) else { throw fail("número inválido", path, at: start) }
        if bytes[p] == UInt8(ascii: "0") {
            p += 1
            if p < bytes.count, (0x30...0x39).contains(bytes[p]) { throw fail("zero à esquerda", path, at: start) }
        } else { _ = digits(&p) }
        var integral = true
        if p < bytes.count, bytes[p] == UInt8(ascii: ".") {
            integral = false
            p += 1
            guard digits(&p) > 0 else { throw fail("faltam dígitos depois do ponto", path, at: start) }
        }
        if p < bytes.count, bytes[p] == UInt8(ascii: "e") || bytes[p] == UInt8(ascii: "E") {
            integral = false
            p += 1
            if p < bytes.count, bytes[p] == UInt8(ascii: "+") || bytes[p] == UInt8(ascii: "-") { p += 1 }
            guard digits(&p) > 0 else { throw fail("faltam dígitos no expoente", path, at: start) }
        }
        let text = String(decoding: bytes[start..<p], as: UTF8.self)
        pos = p
        if integral {
            guard let v = Int64(text), v.magnitude <= UInt64(Self.maxSafeInteger) else {
                throw fail("inteiro acima de 2^53: grave identificadores grandes como string (ADR 0002)", path, at: start)
            }
        } else {
            guard let d = Double(text), d.isFinite else { throw fail("número fora do intervalo de double", path, at: start) }
        }
        return JSONNumber(text: text)
    }

    private mutating func parseString(path: String) throws -> String {
        let start = pos
        pos += 1
        var out: [UInt8] = []
        while true {
            guard pos < bytes.count else { throw fail("string sem fechar", path, at: start) }
            let b = bytes[pos]
            switch b {
            case UInt8(ascii: "\""):
                pos += 1
                guard let s = String(bytes: out, encoding: .utf8) else { throw fail("UTF-8 inválido", path, at: start) }
                return s
            case 0..<0x20:
                throw fail("caractere de controle sem escape (U+\(String(format: "%04X", b)))", path)
            case UInt8(ascii: "\\"):
                pos += 1
                guard pos < bytes.count else { throw fail("escape incompleto", path) }
                let e = bytes[pos]
                pos += 1
                switch e {
                case UInt8(ascii: "\""): out.append(0x22)
                case UInt8(ascii: "\\"): out.append(0x5C)
                case UInt8(ascii: "/"): out.append(0x2F)
                case UInt8(ascii: "b"): out.append(0x08)
                case UInt8(ascii: "f"): out.append(0x0C)
                case UInt8(ascii: "n"): out.append(0x0A)
                case UInt8(ascii: "r"): out.append(0x0D)
                case UInt8(ascii: "t"): out.append(0x09)
                case UInt8(ascii: "u"):
                    var unit = try hex4(path)
                    if (0xD800..<0xDC00).contains(unit) {
                        guard pos + 1 < bytes.count, bytes[pos] == UInt8(ascii: "\\"), bytes[pos + 1] == UInt8(ascii: "u") else {
                            throw fail("substituto alto sem o baixo", path)
                        }
                        pos += 2
                        let low = try hex4(path)
                        guard (0xDC00..<0xE000).contains(low) else { throw fail("substituto baixo inválido", path) }
                        unit = 0x10000 + ((unit - 0xD800) << 10) + (low - 0xDC00)
                    } else if (0xDC00..<0xE000).contains(unit) {
                        throw fail("substituto baixo solto", path)
                    }
                    out.append(contentsOf: Array(String(UnicodeScalar(unit)!).utf8))
                default: throw fail("escape inválido '\\\(Character(UnicodeScalar(e)))'", path)
                }
            default:
                out.append(b)
                pos += 1
            }
        }
    }

    private mutating func hex4(_ path: String) throws -> UInt32 {
        guard pos + 4 <= bytes.count else { throw fail("\\u incompleto", path) }
        var v: UInt32 = 0
        for _ in 0..<4 {
            let c = bytes[pos]
            let d: UInt32
            switch c {
            case 0x30...0x39: d = UInt32(c - 0x30)
            case 0x41...0x46: d = UInt32(c - 0x41 + 10)
            case 0x61...0x66: d = UInt32(c - 0x61 + 10)
            default: throw fail("dígito hexadecimal inválido", path)
            }
            v = v << 4 | d
            pos += 1
        }
        return v
    }
}
