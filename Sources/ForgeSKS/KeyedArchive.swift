// Copyright © 2026 Luan Aiezza.

import Foundation

/// Objeto do grafo de um `NSKeyedArchiver`. É classe porque o grafo é compartilhado (e pode ter ciclos).
public final class ArchiveObject: @unchecked Sendable {
    public let className: String
    public internal(set) var fields: [(key: String, value: ArchiveValue)] = []
    /// Posição em `$objects` (para mensagens de erro e relatórios).
    public let uid: Int

    init(className: String, uid: Int) { self.className = className; self.uid = uid }

    public subscript(key: String) -> ArchiveValue? { fields.first { $0.key == key }?.value }
    public var keys: [String] { fields.map(\.key) }
}

/// Valor já resolvido: UIDs viraram objetos, e as classes da Foundation viraram tipos nativos.
public indirect enum ArchiveValue: Sendable {
    case null
    case bool(Bool)
    case int(Int64)
    case real(Double)
    case string(String)
    case data([UInt8])
    case list([ArchiveValue])
    case dict([(String, ArchiveValue)])
    /// `NSValue`: o tipo (`NS.special`) e o texto (`"{0.5, 0.5}"`).
    case value(special: Int64?, text: String)
    case object(ArchiveObject)

    public var object: ArchiveObject? { if case .object(let o) = self { o } else { nil } }
    public var string: String? { if case .string(let s) = self { s } else { nil } }
    public var list: [ArchiveValue]? { if case .list(let l) = self { l } else { nil } }
    public var double: Double? { switch self { case .real(let d): d; case .int(let i): Double(i); case .bool(let b): b ? 1 : 0; default: nil } }
    public var int: Int64? { switch self { case .int(let i): i; case .real(let d): Int64(exactly: d); case .bool(let b): b ? 1 : 0; default: nil } }
    public var bool: Bool? { switch self { case .bool(let b): b; case .int(let i): i != 0; case .real(let d): d != 0; default: nil } }
    public subscript(key: String) -> ArchiveValue? {
        guard case .dict(let d) = self else { return nil }
        return d.first { $0.0 == key }?.1
    }
}

public struct ArchiveError: Error, Equatable, CustomStringConvertible {
    public var message: String
    public var description: String { message }
    init(_ m: String) { message = m }
}

/// Leitor do formato `NSKeyedArchiver` sobre o plist binário. **Sem SpriteKit, sem AppKit.**
public struct KeyedArchive {
    public let top: [(key: String, value: ArchiveValue)]
    public let objectCount: Int
    /// A raiz do documento: `root` (cenas novas, ações, tile sets) ou `scene` (templates antigos da biblioteca de mídia).
    public var root: ArchiveValue? { (top.first { $0.key == "root" } ?? top.first { $0.key == "scene" })?.value }
    public subscript(key: String) -> ArchiveValue? { top.first { $0.key == key }?.value }

    /// Resolve o grafo numa thread com pilha grande: a recursão é limitada por `maxDepth`, mas cada nível custa
    /// vários quadros (muito mais em debug). A thread de quem chama pode ter só 512 KB.
    public static func read(_ bytes: [UInt8]) throws -> KeyedArchive {
        nonisolated(unsafe) var result: Result<KeyedArchive, Error> = .failure(ArchiveError("não executou"))
        let input = bytes
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            result = Result { try readOnCurrentThread(input) }
            done.signal()
        }
        thread.stackSize = 64 << 20
        thread.start()
        done.wait()
        return try result.get()
    }

    static func readOnCurrentThread(_ bytes: [UInt8]) throws -> KeyedArchive {
        let plist: PlistValue
        do { plist = try BinaryPlist.parse(bytes) } catch let e as PlistError { throw ArchiveError("plist inválido: \(e)") }
        guard case .string("NSKeyedArchiver")? = plist["$archiver"] else { throw ArchiveError("não é um NSKeyedArchiver (falta `$archiver`)") }
        guard case .array(let objects)? = plist["$objects"] else { throw ArchiveError("falta `$objects`") }
        guard case .dict(let topPairs)? = plist["$top"] else { throw ArchiveError("falta `$top`") }
        var r = Resolver(objects: objects)
        var top: [(String, ArchiveValue)] = []
        for (k, v) in topPairs { top.append((k, try r.resolve(v, depth: 0))) }
        return KeyedArchive(top: top.map { ($0.0, $0.1) }, objectCount: objects.count)
    }

    public static func read(contentsOf url: URL, maxBytes: Int = 256 << 20) throws -> KeyedArchive {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else { throw ArchiveError("arquivo de \(size) bytes passa do limite de \(maxBytes)") }
        return try read(Array(try Data(contentsOf: url)))
    }

    private struct Resolver {
        let objects: [PlistValue]
        var cache: [Int: ArchiveValue] = [:]
        var inProgress: Set<Int> = []
        static let maxDepth = 2000

        init(objects: [PlistValue]) { self.objects = objects }

        mutating func resolve(_ v: PlistValue, depth: Int) throws -> ArchiveValue {
            guard depth <= Self.maxDepth else { throw ArchiveError("aninhamento acima de \(Self.maxDepth) objetos") }
            switch v {
            case .uid(let i): return try resolve(uid: i, depth: depth)
            case .null: return .null
            case .bool(let b): return .bool(b)
            case .int(let i): return .int(i)
            case .real(let d): return .real(d)
            case .date(let d): return .real(d)
            case .data(let d): return .data(d)
            case .string(let s): return .string(s)
            case .array(let a), .set(let a): return .list(try a.map { try resolve($0, depth: depth + 1) })
            case .dict(let d): return .dict(try d.map { ($0.0, try resolve($0.1, depth: depth + 1)) })
            }
        }

        mutating func className(_ ref: PlistValue?) throws -> String {
            guard case .uid(let ci)? = ref, ci >= 0, ci < objects.count, case .string(let name)? = objects[ci]["$classname"] else {
                throw ArchiveError("`$class` inválido")
            }
            return name
        }

        mutating func resolve(uid i: Int, depth: Int) throws -> ArchiveValue {
            guard i >= 0, i < objects.count else { throw ArchiveError("UID \(i) fora de `$objects` (\(objects.count))") }
            if let c = cache[i] { return c }
            let raw = objects[i]
            // `$null`
            if case .string("$null") = raw { cache[i] = .null; return .null }
            guard case .dict(let pairs) = raw, raw["$class"] != nil else {
                let plain = try resolve(raw, depth: depth + 1)   // string, número, data… guardado direto em $objects
                cache[i] = plain; return plain
            }
            let name = try className(raw["$class"])
            let get = { (k: String) in pairs.first { $0.0 == k }?.1 }

            // classes da Foundation viram valores nativos (não são objetos compartilháveis com ciclo)
            switch name {
            case "NSArray", "NSMutableArray", "NSSet", "NSMutableSet", "NSOrderedSet":
                guard case .array(let items)? = get("NS.objects") else { throw ArchiveError("\(name) sem NS.objects (UID \(i))") }
                let v = ArchiveValue.list(try items.map { try resolve($0, depth: depth + 1) })
                cache[i] = v; return v
            case "NSDictionary", "NSMutableDictionary":
                guard case .array(let ks)? = get("NS.keys"), case .array(let vs)? = get("NS.objects"), ks.count == vs.count else {
                    throw ArchiveError("\(name) com chaves/valores inconsistentes (UID \(i))")
                }
                var out: [(String, ArchiveValue)] = []
                for (k, v) in zip(ks, vs) {
                    guard case .string(let key) = try resolve(k, depth: depth + 1) else { throw ArchiveError("chave de \(name) não é texto (UID \(i))") }
                    out.append((key, try resolve(v, depth: depth + 1)))
                }
                let v = ArchiveValue.dict(out)
                cache[i] = v; return v
            case "NSString", "NSMutableString":
                guard case .string(let s)? = get("NS.string") else { throw ArchiveError("\(name) sem NS.string (UID \(i))") }
                cache[i] = .string(s); return .string(s)
            case "NSData", "NSMutableData":
                guard case .data(let d)? = get("NS.data") else { throw ArchiveError("\(name) sem NS.data (UID \(i))") }
                cache[i] = .data(d); return .data(d)
            case "NSNull": cache[i] = .null; return .null
            case "NSNumber":
                let v = try resolve(get("NS.number") ?? get("NS.intval") ?? .null, depth: depth + 1)
                cache[i] = v; return v
            case "NSValue":
                var text = ""
                for key in ["NS.pointval", "NS.sizeval", "NS.rectval", "NS.rangeval", "NS.vectorval"] {
                    if let raw = get(key), case .string(let s) = try resolve(raw, depth: depth + 1) { text = s; break }
                }
                var special: Int64?
                if case .int(let sp)? = get("NS.special") { special = sp }
                let v = ArchiveValue.value(special: special, text: text)
                cache[i] = v; return v
            default: break
            }

            // objeto genérico: registra o casco antes de preencher (ciclos e compartilhamento)
            let obj = ArchiveObject(className: name, uid: i)
            cache[i] = .object(obj)
            for (k, v) in pairs where k != "$class" { obj.fields.append((k, try resolve(v, depth: depth + 1))) }
            return .object(obj)
        }
    }
}

extension ArchiveValue {
    /// Texto legível do grafo (depuração e `forge sks-dump`). Objetos repetidos aparecem como `↩︎ #uid`.
    public func dump(maxDepth: Int = 6) -> String {
        var out = ""
        var seen: Set<Int> = []
        func go(_ v: ArchiveValue, _ indent: Int, _ depth: Int) {
            let pad = String(repeating: "  ", count: indent)
            switch v {
            case .null: out += "null\n"
            case .bool(let b): out += "\(b)\n"
            case .int(let i): out += "\(i)\n"
            case .real(let d): out += "\(d)\n"
            case .string(let s): out += "\"\(s.count > 80 ? String(s.prefix(80)) + "…" : s)\"\n"
            case .data(let d): out += "<\(d.count) bytes>\n"
            case .value(let sp, let t): out += "NSValue(\(sp.map(String.init) ?? "-")) \(t)\n"
            case .list(let l):
                out += "[\(l.count)]\n"
                if depth < maxDepth { for x in l.prefix(12) { out += pad + "  - "; go(x, indent + 2, depth + 1) } }
            case .dict(let d):
                out += "{\(d.count)}\n"
                if depth < maxDepth { for (k, x) in d { out += pad + "  \(k): "; go(x, indent + 2, depth + 1) } }
            case .object(let o):
                if !seen.insert(o.uid).inserted { out += "↩︎ \(o.className) #\(o.uid)\n"; return }
                out += "\(o.className) #\(o.uid)\n"
                if depth < maxDepth { for (k, x) in o.fields { out += pad + "  \(k): "; go(x, indent + 2, depth + 1) } }
            }
        }
        go(self, 0, 0)
        return out
    }
}
