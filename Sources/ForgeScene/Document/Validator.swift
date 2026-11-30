// Copyright © 2026 Luan Aiezza.

import ForgeJSON

/// Validador (1.4): junta **todos** os problemas do arquivo, cada um com caminho por ID estável.
public struct SceneValidator: Sendable {
    public var registry: ComponentRegistry
    /// Em modo estrito, componente e campo desconhecidos são erro; no tolerante, aviso (e são preservados).
    public var strict = false
    public var limits = SceneLimits.default

    public init(registry: ComponentRegistry, strict: Bool = false) { self.registry = registry; self.strict = strict }

    // swiftlint:disable:next cyclomatic_complexity
    public func validate(_ scene: SceneFile) -> [Diagnostic] {
        var out: [Diagnostic] = []
        let unknown: Severity = strict ? .error : .warning

        if let uid = scene.uid, !AssetRef.isValidUID(uid) { out.append(.init(.error, "$.uid", "UID inválido: \"\(uid)\" (esperado uid:// + 10 caracteres a-z0-9)")) }
        for (i, d) in scene.dependencies.enumerated() {
            if let uid = d.uid, !AssetRef.isValidUID(uid) { out.append(.init(.error, "$.dependencies[\(i)]", "UID inválido: \"\(uid)\"")) }
            if !AssetRef.isValidPath(d.path) { out.append(.init(.error, "$.dependencies[\(i)]", "caminho inválido: \"\(d.path)\" (relativo à raiz, sem `..`)")) }
        }
        if scene.entities.count > limits.maxEntities { out.append(.init(.error, "$.entities", "mais de \(limits.maxEntities) entidades")) }

        // IDs únicos
        var seen: [String: Int] = [:]
        for (i, e) in scene.entities.enumerated() {
            if let first = seen[e.id] { out.append(.init(.error, e.id, "id duplicado (posições \(first) e \(i))")) } else { seen[e.id] = i }
        }
        // pai existe, pai antes do filho (pré-ordem), sem ciclo
        for (i, e) in scene.entities.enumerated() {
            guard let p = e.parent else { continue }
            if p == e.id { out.append(.init(.error, e.id, "é pai de si mesma")); continue }
            guard let pi = seen[p] else { out.append(.init(.error, e.id, "pai \"\(p)\" não existe")); continue }
            if pi > i { out.append(.init(.error, e.id, "o pai \"\(p)\" aparece depois do filho (a lista precisa estar em pré-ordem)")) }
        }
        out += cycles(scene, seen)
        // nomes únicos entre irmãos
        var names: [String: String] = [:]
        for e in scene.entities {
            guard let n = e.name else { continue }
            let key = (e.parent ?? "\u{0}") + "\u{1}" + n
            if let other = names[key] { out.append(.init(.warning, e.id, "o nome \"\(n)\" repete o de \"\(other)\" entre irmãos")) } else { names[key] = e.id }
        }
        // componentes e campos
        for e in scene.entities {
            for (cname, data) in e.components.members {
                let cpath = "\(e.id)/\(cname)"
                guard let d = registry.descriptor(named: cname) else {
                    out.append(.init(unknown, cpath, "componente desconhecido (preservado, mas sem validação)")); continue
                }
                if cname != d.name { out.append(.init(.info, cpath, "nome antigo; o nome atual é \"\(d.name)\" (será regravado)")) }
                guard case .object(let fields) = data else { out.append(.init(.error, cpath, "o componente precisa ser um objeto")); continue }
                for (fname, raw) in fields.members {
                    let fpath = "\(cpath)/\(fname)"
                    guard let fi = d.fieldIndex(fname) else { out.append(.init(unknown, fpath, "campo desconhecido")); continue }
                    let f = d.fields[fi]
                    guard let parsed = f.parse(raw) else {
                        out.append(.init(.error, fpath, "valor não é \(f.type.rawValue)\(f.type == .enumeration ? " (casos: \(f.enumCases.joined(separator: ", ")))" : "")")); continue
                    }
                    if f.type == .entityRef, case .string = parsed { out += entityRefDiagnostics(raw, at: fpath, seen: seen) }
                    if f.type == .assetRef, case .assetRef(let a) = parsed, !a.isNone {
                        if !AssetRef.isValidPath(a.path) { out.append(.init(.error, fpath, "caminho de asset inválido: \"\(a.path)\"")) }
                        if let u = a.uid, !AssetRef.isValidUID(u) { out.append(.init(.error, fpath, "UID de asset inválido: \"\(u)\"")) }
                    }
                    if case .float(let v) = parsed {
                        if let lo = f.options.min, Double(v) < lo { out.append(.init(.warning, fpath, "\(v) abaixo do mínimo \(lo)")) }
                        if let hi = f.options.max, Double(v) > hi { out.append(.init(.warning, fpath, "\(v) acima do máximo \(hi)")) }
                    }
                }
            }
        }
        return out
    }

    private func entityRefDiagnostics(_ raw: JSONValue, at path: String, seen: [String: Int]) -> [Diagnostic] {
        switch raw {
        case .string(let id): return seen[id] == nil ? [.init(.error, path, "referência a \"\(id)\", que não existe (MissingRef)")] : []
        case .object(let o):
            guard case .string(let inst)? = o["instance"], case .string? = o["entity"] else {
                return [.init(.error, path, "referência de prefab precisa de { \"instance\", \"entity\" }")]
            }
            return seen[inst] == nil ? [.init(.error, path, "instância \"\(inst)\" não existe")] : []
        default: return []
        }
    }

    private func cycles(_ scene: SceneFile, _ seen: [String: Int]) -> [Diagnostic] {
        var out: [Diagnostic] = []
        var state: [String: Int] = [:]   // 1 = em visita, 2 = ok
        for e in scene.entities {
            var chain: [String] = []
            var cur: String? = e.id
            while let c = cur, state[c] != 2 {
                if state[c] == 1 {
                    if let start = chain.firstIndex(of: c) { out.append(.init(.error, c, "ciclo de hierarquia: \((chain[start...] + [c]).joined(separator: " → "))")) }
                    break
                }
                state[c] = 1; chain.append(c)
                cur = seen[c].flatMap { scene.entities[$0].parent }
                if let p = cur, p == c { break }
            }
            for c in chain { state[c] = 2 }
        }
        return out
    }
}
