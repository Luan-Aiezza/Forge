// Copyright © 2026 Luan Aiezza.

import Foundation

// Spike da Fase 0: lê um .sks (NSKeyedArchiver em plist binário) SEM linkar SpriteKit/AppKit,
// resolve as referências UID e imprime a árvore de classes e chaves.
// Uso: SKSProbe <arquivo.sks> [--tree] | SKSProbe --summary <arquivos...>

struct Archive {
    let objects: [Any]
    let top: [String: Any]

    init(url: URL) throws {
        let data = try Data(contentsOf: url)
        guard let root = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let objects = root["$objects"] as? [Any],
              let top = root["$top"] as? [String: Any] else {
            throw NSError(domain: "SKSProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: "não é um NSKeyedArchiver"])
        }
        self.objects = objects
        self.top = top
    }

    // O Foundation devolve UIDs como CFKeyedArchiverUID (tipo opaco, sem API pública em Swift).
    // Spike: extrai o valor da descrição "{value = N}". A Fase 2 usa um leitor próprio.
    static func uid(_ v: Any) -> Int? {
        let d = String(describing: v)
        guard d.contains("CFKeyedArchiverUID"), let r = d.range(of: "value = ") else { return nil }
        return Int(d[r.upperBound...].prefix(while: \.isNumber))
    }

    func className(of dict: [String: Any]) -> String? {
        guard let u = Archive.uid(dict["$class"] as Any), u < objects.count,
              let c = objects[u] as? [String: Any] else { return nil }
        return c["$classname"] as? String
    }
}

struct Walker {
    let archive: Archive
    var classCounts: [String: Int] = [:]
    var classKeys: [String: Set<String>] = [:]
    var visited = Set<Int>()
    var lines: [String] = []

    mutating func walk(uid: Int, depth: Int, key: String) {
        guard uid < archive.objects.count else { return }
        let obj = archive.objects[uid]
        let pad = String(repeating: "  ", count: depth)
        if let dict = obj as? [String: Any], let cls = archive.className(of: dict) {
            classCounts[cls, default: 0] += 1
            let keys = dict.keys.filter { $0 != "$class" }.sorted()
            classKeys[cls, default: []].formUnion(keys)
            let first = visited.insert(uid).inserted
            lines.append("\(pad)\(key): \(cls)\(first ? "" : " (ref repetida)")")
            guard first else { return }
            for k in keys {
                let v = dict[k]!
                if let u = Archive.uid(v) { walk(uid: u, depth: depth + 1, key: k) }
                else if let arr = v as? [Any] {
                    if arr.isEmpty { lines.append("\(pad)  \(k) = []") }
                    for (i, e) in arr.enumerated() {
                        if let u = Archive.uid(e) { walk(uid: u, depth: depth + 1, key: "\(k)[\(i)]") }
                        else { lines.append("\(pad)  \(k)[\(i)] = \(short(e))") }
                    }
                } else { lines.append("\(pad)  \(k) = \(short(v))") }
            }
        } else if let s = obj as? String {
            lines.append("\(pad)\(key) = \"\(s)\"")
        } else {
            lines.append("\(pad)\(key) = \(short(obj))")
        }
    }

    func short(_ v: Any) -> String {
        if let d = v as? Data { return "<\(d.count) bytes>" }
        let s = "\(v)"
        return s.count > 80 ? String(s.prefix(80)) + "…" : s
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard !args.isEmpty else {
    print("uso: SKSProbe <arquivo.sks> [--tree] | SKSProbe --summary <arquivos...>")
    exit(2)
}
let summary = args.first == "--summary"
let files = args.filter { !$0.hasPrefix("--") }
let showTree = args.contains("--tree")

var globalClasses: [String: (count: Int, files: Set<String>, keys: Set<String>)] = [:]

for path in files {
    let url = URL(fileURLWithPath: path)
    do {
        let archive = try Archive(url: url)
        var w = Walker(archive: archive)
        for (k, v) in archive.top.sorted(by: { $0.key < $1.key }) {
            if let u = Archive.uid(v) { w.walk(uid: u, depth: 0, key: k) }
        }
        if !summary {
            print("== \(url.lastPathComponent) — \(archive.objects.count) objetos")
            if showTree { w.lines.forEach { print($0) } }
            for (c, n) in w.classCounts.sorted(by: { $0.key < $1.key }) { print("  \(c) ×\(n)") }
        }
        for (c, n) in w.classCounts {
            var e = globalClasses[c] ?? (0, [], [])
            e.count += n; e.files.insert(url.lastPathComponent); e.keys.formUnion(w.classKeys[c] ?? [])
            globalClasses[c] = e
        }
    } catch {
        print("ERRO \(url.lastPathComponent): \(error.localizedDescription)")
    }
}

if summary {
    for (c, e) in globalClasses.sorted(by: { $0.key < $1.key }) {
        print("### \(c)  (×\(e.count), \(e.files.count) arquivo(s))")
        print("chaves: \(e.keys.sorted().joined(separator: ", "))\n")
    }
}
