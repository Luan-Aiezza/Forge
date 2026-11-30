// Copyright © 2026 Luan Aiezza.

import Foundation

/// Resolves asset references without Metal: only reports whether the asset exists and how it was found.
public struct AssetResolver: Sendable {
    public enum Mode: Sendable { case strict, tolerant }
    public enum Resolution: Equatable, Sendable {
        /// Found by UID; `path` is where the asset lives now (it may have moved).
        case byUID(path: String)
        /// UID missing or unknown; found by path (with a warning when a UID was present).
        case byPath(path: String, warning: String?)
        case missing
    }

    public var root: URL
    public var mode: Mode
    /// UID to relative path. Derived cache, rebuildable by scanning `.forgeimport` files.
    public var uidIndex: [String: String]
    /// Test hook: `nil` uses the file system.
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
        if ref.path.hasPrefix("builtin:") { return .byPath(path: ref.path, warning: nil) }
        if let uid = ref.uid, let p = uidIndex[uid], fileExists(p) { return .byUID(path: p) }
        if AssetRef.isValidPath(ref.path), fileExists(ref.path) {
            let warning = ref.uid.map { "UID \($0) not found; using path \"\(ref.path)\"" }
            return .byPath(path: ref.path, warning: warning)
        }
        return .missing
    }

    /// Diagnostics for every asset reference in a scene (dependencies and `assetRef` fields).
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
