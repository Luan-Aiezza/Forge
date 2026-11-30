// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Referência de asset: UID **e** caminho juntos (ADR 0001).
public struct AssetRef: Equatable, Hashable, Sendable {
    public var uid: String?
    public var path: String
    public init(uid: String? = nil, path: String) { self.uid = uid; self.path = path }

    /// `uid://` + 10 caracteres `[a-z0-9]`.
    public static func isValidUID(_ s: String) -> Bool {
        guard s.hasPrefix("uid://") else { return false }
        let body = s.dropFirst(6)
        return body.count == 10 && body.allSatisfy { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") }
    }

    /// Relativo à raiz do projeto: `/` como separador, sem `..`, sem barra inicial, sem segmentos vazios ou `.`.
    public static func isValidPath(_ p: String) -> Bool {
        guard !p.isEmpty, !p.hasPrefix("/"), !p.contains("\\") else { return false }
        return !p.split(separator: "/", omittingEmptySubsequences: false).contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    public var json: JSONValue {
        var o: [(String, JSONValue)] = []
        if let uid { o.append(("uid", .string(uid))) }
        o.append(("path", .string(path)))
        return .object(JSONObject(o))
    }

    public init?(json: JSONValue) {
        guard case .object(let o) = json, case .string(let p)? = o["path"] else { return nil }
        var uid: String?
        if let u = o["uid"] { guard case .string(let s) = u else { return nil }; uid = s }
        self.init(uid: uid, path: p)
    }
}
