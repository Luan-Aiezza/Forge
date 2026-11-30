// Copyright © 2026 Luan Aiezza.

import ForgeJSON

public enum Severity: String, Sendable, Comparable {
    case info, warning, error
    public static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
    private var rank: Int { switch self { case .info: 0; case .warning: 1; case .error: 2 } }
}

/// Problema encontrado ao ler ou validar. O caminho usa **IDs estáveis**, não índices: `player/sprite/texture`.
public struct Diagnostic: Equatable, Sendable, CustomStringConvertible {
    public var severity: Severity
    public var path: String
    public var message: String
    public init(_ severity: Severity, _ path: String, _ message: String) {
        self.severity = severity; self.path = path; self.message = message
    }
    public var description: String { "\(severity.rawValue): \(path): \(message)" }
}

/// Falha que impede de ler o arquivo (não de validar).
public struct SceneError: Error, Equatable, Sendable, CustomStringConvertible {
    public var path: String
    public var message: String
    public var line: Int?
    public var column: Int?
    public init(path: String, message: String, line: Int? = nil, column: Int? = nil) {
        self.path = path; self.message = message; self.line = line; self.column = column
    }
    public var description: String {
        (line.map { "\($0):\(column ?? 0) " } ?? "") + "\(path): \(message)"
    }
}

/// Limites contra arquivo hostil ou corrompido (1.9). Nenhuma entrada pode derrubar o processo.
public struct SceneLimits: Sendable, Equatable {
    public var maxBytes = 64 << 20
    public var maxEntities = 1_000_000
    public var maxComponentsPerEntity = 256
    public var maxIDLength = 128
    public static let `default` = SceneLimits()
    public init() {}
}
