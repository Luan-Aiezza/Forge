// Copyright © 2026 Luan Aiezza.

import Foundation

/// A binary plist (`bplist00`) value. UID is its own case (opaque in Foundation).
public indirect enum PlistValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case real(Double)
    case date(Double)          // seconds since 2001-01-01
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

/// `bplist00` reader with bounds checks on every access. Hostile input yields an error, never a crash
/// or overflow: depth, size and references are validated.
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
        guard bytes.count >= 8 + 32, bytes.prefix(8).elementsEqual("bplist00".utf8) else { throw PlistError("not a binary plist (bplist00)") }
        let t = bytes.count - 32
        let offsetSize = Int(bytes[t + 6]), refSize = Int(bytes[t + 7])
        guard (1...8).contains(offsetSize), (1...8).contains(refSize) else { throw PlistError("invalid offset/ref sizes in trailer", at: t) }
        let count = try uint(at: t + 8, size: 8), top = try uint(at: t + 16, size: 8), tableStart = try uint(at: t + 24, size: 8)
        guard count > 0, count <= Self.maxObjects, top < count else { throw PlistError("invalid object count or root object", at: t) }
        guard tableStart >= 8, tableStart <= t, (t - tableStart) / offsetSize >= count else { throw PlistError("offset table outside the file", at: tableStart) }
        self.refSize = refSize
        offsets.reserveCapacity(count)
        for i in 0..<count {
            let o = try uint(at: tableStart + i * offsetSize, size: offsetSize)
            guard o >= 8, o < tableStart else { throw PlistError("object \(i) offset outside the file", at: o) }
            offsets.append(o)
        }
        return try object(top, depth: 0, stack: [])
    }

    private func uint(at i: Int, size: Int) throws -> Int {
        guard i >= 0, size >= 1, size <= 8, i + size <= bytes.count else { throw PlistError("read outside the file", at: i) }
        var v: UInt64 = 0
        for k in 0..<size { v = v << 8 | UInt64(bytes[i + k]) }
        guard v <= UInt64(Int.max) else { throw PlistError("integer too large", at: i) }
        return Int(v)
    }

    /// Length encoded in the marker's low nibble (or in a following integer when it is 0xF).
    private func length(marker: UInt8, at pos: Int) throws -> (length: Int, next: Int) {
        let n = Int(marker & 0x0F)
        guard n == 0x0F else { return (n, pos + 1) }
        guard pos + 1 < bytes.count, bytes[pos + 1] & 0xF0 == 0x10 else { throw PlistError("length expected after 0xF", at: pos + 1) }
        let size = 1 << Int(bytes[pos + 1] & 0x0F)
        guard size <= 8 else { throw PlistError("length integer too large", at: pos + 1) }
        return (try uint(at: pos + 2, size: size), pos + 2 + size)
    }

    private mutating func object(_ index: Int, depth: Int, stack: [Int]) throws -> PlistValue {
        guard depth <= Self.maxDepth else { throw PlistError("nesting deeper than \(Self.maxDepth)") }
        guard index >= 0, index < offsets.count else { throw PlistError("invalid reference \(index)") }
        if let c = cache[index] { return c }
        guard !stack.contains(index) else { throw PlistError("circular reference in plist (object \(index))") }
        let pos = offsets[index]
        guard pos < bytes.count else { throw PlistError("offset outside the file", at: pos) }
        let marker = bytes[pos]
        let value: PlistValue
        switch marker >> 4 {
        case 0x0:
            switch marker {
            case 0x00: value = .null
            case 0x08: value = .bool(false)
            case 0x09: value = .bool(true)
            default: throw PlistError("unknown marker 0x\(String(marker, radix: 16))", at: pos)
            }
        case 0x1:
            let size = 1 << Int(marker & 0x0F)
            guard size <= 16 else { throw PlistError("\(size)-byte integer", at: pos) }
            if size == 16 { value = .int(Int64(truncatingIfNeeded: try uint(at: pos + 9, size: 8))) } else if size == 8 {
                guard pos + 9 <= bytes.count else { throw PlistError("truncated integer", at: pos) }
                var v: UInt64 = 0; for k in 0..<8 { v = v << 8 | UInt64(bytes[pos + 1 + k]) }
                value = .int(Int64(bitPattern: v))
            } else { value = .int(Int64(try uint(at: pos + 1, size: size))) }
        case 0x2:
            let size = 1 << Int(marker & 0x0F)
            guard size == 4 || size == 8, pos + 1 + size <= bytes.count else { throw PlistError("invalid real", at: pos) }
            var v: UInt64 = 0; for k in 0..<size { v = v << 8 | UInt64(bytes[pos + 1 + k]) }
            value = .real(size == 4 ? Double(Float(bitPattern: UInt32(v))) : Double(bitPattern: v))
        case 0x3:
            guard marker == 0x33, pos + 9 <= bytes.count else { throw PlistError("invalid date", at: pos) }
            var v: UInt64 = 0; for k in 0..<8 { v = v << 8 | UInt64(bytes[pos + 1 + k]) }
            value = .date(Double(bitPattern: v))
        case 0x4:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count, start + n <= bytes.count else { throw PlistError("truncated data", at: pos) }
            value = .data(Array(bytes[start..<start + n]))
        case 0x5:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count, start + n <= bytes.count else { throw PlistError("truncated string", at: pos) }
            value = .string(String(decoding: bytes[start..<start + n], as: UTF8.self))   // ASCII is a subset of UTF-8
        case 0x6:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count / 2, start + n * 2 <= bytes.count else { throw PlistError("truncated UTF-16 string", at: pos) }
            var units: [UInt16] = []; units.reserveCapacity(n)
            for k in 0..<n { units.append(UInt16(bytes[start + 2 * k]) << 8 | UInt16(bytes[start + 2 * k + 1])) }
            value = .string(String(decoding: units, as: UTF16.self))
        case 0x7:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= bytes.count, start + n <= bytes.count else { throw PlistError("truncated UTF-8 string", at: pos) }
            value = .string(String(decoding: bytes[start..<start + n], as: UTF8.self))
        case 0x8:
            let size = Int(marker & 0x0F) + 1
            value = .uid(try uint(at: pos + 1, size: size))
        case 0xA, 0xC:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= offsets.count * 4, start + n * refSize <= bytes.count else { throw PlistError("truncated collection", at: pos) }
            var items: [PlistValue] = []; items.reserveCapacity(n)
            for k in 0..<n { items.append(try object(try uint(at: start + k * refSize, size: refSize), depth: depth + 1, stack: stack + [index])) }
            value = marker >> 4 == 0xA ? .array(items) : .set(items)
        case 0xD:
            let (n, start) = try length(marker: marker, at: pos)
            guard n <= offsets.count, start + 2 * n * refSize <= bytes.count else { throw PlistError("truncated dictionary", at: pos) }
            var pairs: [(String, PlistValue)] = []; pairs.reserveCapacity(n)
            for k in 0..<n {
                let key = try object(try uint(at: start + k * refSize, size: refSize), depth: depth + 1, stack: stack + [index])
                guard case .string(let ks) = key else { throw PlistError("dictionary key is not a string", at: pos) }
                pairs.append((ks, try object(try uint(at: start + (n + k) * refSize, size: refSize), depth: depth + 1, stack: stack + [index])))
            }
            value = .dict(pairs)
        default: throw PlistError("unknown marker 0x\(String(marker, radix: 16))", at: pos)
        }
        cache[index] = value
        return value
    }
}
