// Copyright © 2026 Luan Aiezza.

import Foundation

/// Valor de um plist binário (`bplist00`). UID é um tipo próprio (no Foundation ele é opaco).
public indirect enum PlistValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case real(Double)
    case date(Double)          // segundos desde 2001-01-01
    case data([UInt8])
    case string(String)
    case uid(Int)
    case array([PlistValue])
    case set([PlistValue])
    case dict([(String, PlistValue)])

    public static func == (a: PlistValue, b: PlistValue) -> Bool {
        switch (a, b) {
        case (.null, .null): true
        case (.bool(let x), .bool(let y)): x == y
        case (.int(let x), .int(let y)): x == y
        case (.real(let x), .real(let y)): x == y || (x.isNaN && y.isNaN)
        case (.date(let x), .date(let y)): x == y
        case (.data(let x), .data(let y)): x == y
        case (.string(let x), .string(let y)): x == y
        case (.uid(let x), .uid(let y)): x == y
        case (.array(let x), .array(let y)), (.set(let x), .set(let y)): x == y
        case (.dict(let x), .dict(let y)): x.count == y.count && zip(x, y).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default: false
        }
    }

    public subscript(key: String) -> PlistValue? {
        guard case .dict(let d) = self else { return nil }
        return d.first { $0.0 == key }?.1
    }
}

public struct PlistError: Error, Equatable, CustomStringConvertible {
    public var message: String
    public var offset: Int?
    public var description: String { offset.map { "\(message) (byte \($0))" } ?? message }
    init(_ m: String, at o: Int? = nil) { message = m; offset = o }
}

/// Leitor de `bplist00` com checagem de limites em todo acesso. Entrada hostil devolve erro, nunca trava
/// nem estoura: profundidade, tamanho e referências são validados.
public struct BinaryPlist {
    public static let maxDepth = 256
    public static let maxObjects = 8_000_000

    private let bytes: [UInt8]
    private var offsets: [Int] = []
    private var refSize = 0
    private var cache: [Int: PlistValue] = [:]

    public static func parse(_ bytes: [UInt8]) throws -> PlistValue {
        var p = BinaryPlist(bytes: bytes)
        return try p.run()
    }

    private init(bytes: [UInt8]) { self.bytes = bytes }

    private mutating func run() throws -> PlistValue {
        guard bytes.count >= 8 + 32, bytes.prefix(8).elementsEqual("bplist00".utf8) else { throw PlistError("não é um plist binário (bplist00)") }
        let t = bytes.count - 32
        let offsetSize = Int(bytes[t + 6]), refSize = Int(bytes[t + 7])
        guard (1...8).contains(offsetSize), (1...8).contains(refSize) else { throw PlistError("tamanhos de offset/ref inválidos no rodapé", at: t) }
        let count = try uint(at: t + 8, size: 8), top = try uint(at: t + 16, size: 8), tableStart = try uint(at: t + 24, size: 8)
        guard count > 0, count <= Self.maxObjects, top < count else { throw PlistError("quantidade de objetos ou objeto raiz inválidos", at: t) }
        guard tableStart >= 8, tableStart <= t, (t - tableStart) / offsetSize >= count else { throw PlistError("tabela de offsets fora do arquivo", at: tableStart) }
        self.refSize = refSize
        offsets.reserveCapacity(count)
        for i in 0..<count {
            let o = try uint(at: tableStart + i * offsetSize, size: offsetSize)
            guard o >= 8, o < tableStart else { throw PlistError("offset do objeto \(i) fora do arquivo", at: o) }
            offsets.append(o)
        }
        return try object(top, depth: 0, stack: [])
    }

    private func uint(at i: Int, size: Int) throws -> Int {
        guard i >= 0, size >= 1, size <= 8, i + size <= bytes.count else { throw PlistError("leitura fora do arquivo", at: i) }
        var v: UInt64 = 0
        for k in 0..<size { v = v << 8 | UInt64(bytes[i + k]) }
        guard v <= UInt64(Int.max) else { throw PlistError("inteiro grande demais", at: i) }
        return Int(v)
    }

    /// Comprimento codificado no nibble baixo do marcador (ou em um inteiro seguinte quando é 0xF).
    private func length(marker: UInt8, at pos: Int) throws -> (length: Int, next: Int) {
        let n = Int(marker & 0x0F)
        guard n == 0x0F else { return (n, pos + 1) }
        guard pos + 1 < bytes.count, bytes[pos + 1] & 0xF0 == 0x10 else { throw PlistError("comprimento esperado após 0xF", at: pos + 1) }
        let size = 1 << Int(bytes[pos + 1] & 0x0F)
        guard size <= 8 else { throw PlistError("inteiro de comprimento grande demais", at: pos + 1) }
        return (try uint(at: pos + 2, size: size), pos + 2 + size)
    }

    private mutating func object(_ index: Int, depth: Int, stack: [Int]) throws -> PlistValue {
        guard depth <= Self.maxDepth else { throw PlistError("aninhamento acima de \(Self.maxDepth)") }
        guard index >= 0, index < offsets.count else { throw PlistError("referência \(index) inválida") }
        if let c = cache[index] { return c }
        guard !stack.contains(index) else { throw PlistError("referência circular no plist (objeto \(index))") }
        let pos = offsets[index]
        guard pos < bytes.count else { throw PlistError("offset fora do arquivo", at: pos) }
        let marker = bytes[pos]
        let value: PlistValue
        switch marker >> 4 {
        case 0x0:
            switch marker {
            case 0x00: value = .null
            case 0x08: value = .bool(false)
            case 0x09: value = .bool(true)
            default: throw PlistError("marcador desconhecido 0x\(String(marker, radix: 16))", at: pos)
            }
        case 0x1:
            let size = 1 << Int(marker & 0x0F)
            guard size <= 16 else { throw PlistError("inteiro de \(size) bytes", at: pos) }
            if size == 16 { value = .int(Int64(truncatingIfNeeded: try uint(at: pos + 9, size: 8))) } else if size == 8 {
                guard pos + 9 <= bytes.count else { throw PlistError("inteiro truncado", at: pos) }
                var v: UInt64 = 0; for k in 0..<8 { v = v << 8 | UInt64(bytes[pos + 1 + k]) }
                value = .int(Int64(bitPattern: v))
            } else { value = .int(Int64(try uint(at: pos + 1, size: size))) }
        case 0x2:
            let size = 1 << Int(marker & 0x0F)
            guard size == 4 || size == 8, pos + 1 + size <= bytes.count else { throw PlistError("real inválido", at: pos) }
            var v: UInt64 = 0; for k in 0..<size { v = v << 8 | UInt64(bytes[pos + 1 + k]) }
            value = .real(size == 4 ? Double(Float(bitPattern: UInt32(v))) : Double(bitPattern: v))
        case 0x3:
            guard marker == 0x33, pos + 9 <= bytes.count else { throw PlistError("data inválida", at: pos) }
            var v: UInt64 = 0; for k in 0..<8 { v = v << 8 | UInt64(bytes[pos + 1 + k]) }
            value = .date(Double(bitPattern: v))
        case 0x4:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count, start + n <= bytes.count else { throw PlistError("dados truncados", at: pos) }
            value = .data(Array(bytes[start..<start + n]))
        case 0x5:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count, start + n <= bytes.count else { throw PlistError("string truncada", at: pos) }
            value = .string(String(decoding: bytes[start..<start + n], as: UTF8.self))   // ASCII ⊂ UTF-8
        case 0x6:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count / 2, start + n * 2 <= bytes.count else { throw PlistError("string UTF-16 truncada", at: pos) }
            var units: [UInt16] = []; units.reserveCapacity(n)
            for k in 0..<n { units.append(UInt16(bytes[start + 2 * k]) << 8 | UInt16(bytes[start + 2 * k + 1])) }
            value = .string(String(decoding: units, as: UTF16.self))
        case 0x7:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count, start + n <= bytes.count else { throw PlistError("string UTF-8 truncada", at: pos) }
            value = .string(String(decoding: bytes[start..<start + n], as: UTF8.self))
        case 0x8:
            let size = Int(marker & 0x0F) + 1
            value = .uid(try uint(at: pos + 1, size: size))
        case 0xA, 0xC:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= offsets.count * 4, start + n * refSize <= bytes.count else { throw PlistError("coleção truncada", at: pos) }
            var items: [PlistValue] = []; items.reserveCapacity(n)
            for k in 0..<n { items.append(try object(try uint(at: start + k * refSize, size: refSize), depth: depth + 1, stack: stack + [index])) }
            value = marker >> 4 == 0xA ? .array(items) : .set(items)
        case 0xD:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= offsets.count, start + 2 * n * refSize <= bytes.count else { throw PlistError("dicionário truncado", at: pos) }
            var pairs: [(String, PlistValue)] = []; pairs.reserveCapacity(n)
            for k in 0..<n {
                let key = try object(try uint(at: start + k * refSize, size: refSize), depth: depth + 1, stack: stack + [index])
                guard case .string(let ks) = key else { throw PlistError("chave de dicionário não é texto", at: pos) }
                pairs.append((ks, try object(try uint(at: start + (n + k) * refSize, size: refSize), depth: depth + 1, stack: stack + [index])))
            }
            value = .dict(pairs)
        default: throw PlistError("marcador desconhecido 0x\(String(marker, radix: 16))", at: pos)
        }
        cache[index] = value
        return value
    }
}
