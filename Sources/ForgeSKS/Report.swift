// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Relatório de conversão (2.3): o que virou o quê, o que foi ignorado de propósito, o que não se sabe converter.
public struct ConversionReport: Sendable, Equatable {
    public enum Status: String, Sendable { case converted, warning, ignored }

    public struct Entry: Sendable, Equatable {
        public var status: Status
        /// Caminho do nó no arquivo de origem (`MyScene/Label[0]`), ou `$` para o documento.
        public var path: String
        public var className: String
        public var message: String
        /// `true` na linha que resume um nó (a base da cobertura); `false` nos detalhes (avisos, ignorados).
        public var isNode: Bool
    }

    public private(set) var entries: [Entry] = []
    public init() {}

    public mutating func add(_ status: Status, _ path: String, _ cls: String, _ message: String, isNode: Bool = false) {
        entries.append(Entry(status: status, path: path, className: cls, message: message, isNode: isNode))
    }

    public func count(_ s: Status) -> Int { entries.filter { $0.status == s }.count }

    /// Fração de nós convertidos (inteiros ou com aviso) sobre os nós vistos.
    public var coverage: Double {
        let nodes = entries.filter(\.isNode)
        guard !nodes.isEmpty else { return 1 }
        return Double(nodes.filter { $0.status != .ignored }.count) / Double(nodes.count)
    }
    public var nodeCount: Int { entries.filter(\.isNode).count }

    public var text: String {
        var out = ""
        for e in entries where !e.isNode || e.status != .converted {
            out += "\(e.status.rawValue): \(e.path) [\(e.className)] \(e.message)\n"
        }
        out += "\(count(.converted)) convertido(s), \(count(.warning)) aviso(s), \(count(.ignored)) ignorado(s); cobertura de nós \(Int(coverage * 100))%\n"
        return out
    }

    public var json: JSONValue {
        .object(JSONObject([
            ("converted", .int(Int64(count(.converted)))), ("warnings", .int(Int64(count(.warning)))), ("ignored", .int(Int64(count(.ignored)))),
            ("coverage", .double((coverage * 1000).rounded() / 1000)),
            ("entries", .array(entries.map { e in
                .object(JSONObject([("status", .string(e.status.rawValue)), ("path", .string(e.path)), ("class", .string(e.className)), ("message", .string(e.message)), ("node", .bool(e.isNode))]))
            })),
        ]))
    }
}
