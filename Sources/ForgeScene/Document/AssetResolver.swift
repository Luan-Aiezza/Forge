// Copyright © 2026 Luan Aiezza.

import Foundation

/// Resolução de referências de asset (1.3b), **sem Metal**: só diz se o asset existe e por qual via.
public struct AssetResolver: Sendable {
    public enum Mode: Sendable { case strict, tolerant }
    public enum Resolution: Equatable, Sendable {
        /// Achou pelo UID; `path` é onde está hoje (pode ter mudado de lugar).
        case byUID(path: String)
        /// UID ausente ou desconhecido; achou pelo caminho (com aviso quando havia UID).
        case byPath(path: String, warning: String?)
        case missing
    }

    public var root: URL
    public var mode: Mode
    /// UID → caminho relativo. Cache derivado, reconstruível por varredura (`.forgeimport`).
    public var uidIndex: [String: String]
    /// Para testar sem disco: `nil` usa o sistema de arquivos.
    public var exists: (@Sendable (String) -> Bool)?

    public init(root: URL, mode: Mode = .tolerant, uidIndex: [String: String] = [:], exists: (@Sendable (String) -> Bool)? = nil) {
        self.root = root; self.mode = mode; self.uidIndex = uidIndex; self.exists = exists
    }

    private func fileExists(_ relative: String) -> Bool {
        if let exists { return exists(relative) }
        return FileManager.default.fileExists(atPath: root.appendingPathComponent(relative).path)
    }

    public func resolve(_ ref: AssetRef) -> Resolution {
        guard !ref.path.isEmpty || ref.uid != nil else { return .missing }
        if ref.path.hasPrefix("builtin:") { return .byPath(path: ref.path, warning: nil) }   // recursos embutidos no Forge
        if let uid = ref.uid, let p = uidIndex[uid], fileExists(p) { return .byUID(path: p) }
        if AssetRef.isValidPath(ref.path), fileExists(ref.path) {
            let warning = ref.uid.map { "UID \($0) não encontrado; usando o caminho \"\(ref.path)\"" }
            return .byPath(path: ref.path, warning: warning)
        }
        return .missing
    }

    /// Diagnósticos de todas as referências de asset de uma cena (dependências e campos `assetRef`).
    public func check(_ scene: SceneFile, registry: ComponentRegistry) -> [Diagnostic] {
        var out: [Diagnostic] = []
        func report(_ ref: AssetRef, _ path: String) {
            switch resolve(ref) {
            case .byUID: break
            case .byPath(_, let w?): out.append(.init(.warning, path, w))
            case .byPath: break
            case .missing: out.append(.init(mode == .strict ? .error : .warning, path, "MissingAsset: \"\(ref.path)\"\(ref.uid.map { " (\($0))" } ?? "")"))
            }
        }
        for (i, d) in scene.dependencies.enumerated() { report(d, "$.dependencies[\(i)]") }
        for e in scene.entities {
            for (cname, data) in e.components.members {
                guard let d = registry.descriptor(named: cname), case .object(let fields) = data else { continue }
                for f in d.fields where f.type == .assetRef {
                    if let raw = fields[f.name], case .assetRef(let a)? = f.parse(raw), !a.isNone { report(a, "\(e.id)/\(d.name)/\(f.name)") }
                }
            }
        }
        return out
    }
}
