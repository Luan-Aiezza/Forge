// Copyright © 2026 Luan Aiezza.

import Foundation

/// `res://` (recursos do jogo, somente leitura: o pacote ou a raiz do projeto) e `user://` (dados do jogador:
/// Application Support), como no Godot. Qualquer caminho que escape da raiz (`..`, absoluto) é recusado.
public struct AssetPaths: Sendable {
    public var resRoot: URL
    public var userRoot: URL

    public init(resRoot: URL, userRoot: URL) { self.resRoot = resRoot; self.userRoot = userRoot }

    /// `user://` em `~/Library/Application Support/<appName>`.
    public static func standard(resRoot: URL, appName: String) -> AssetPaths {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AssetPaths(resRoot: resRoot, userRoot: support.appendingPathComponent(appName))
    }

    /// `res://a/b.png`, `user://save.json` ou caminho relativo à raiz do projeto (= `res://`). `nil` se inválido.
    public func resolve(_ path: String) -> URL? {
        var root = resRoot, rest = Substring(path)
        if rest.hasPrefix("res://") {
            rest = rest.dropFirst(6)
        } else if rest.hasPrefix("user://") {
            root = userRoot
            rest = rest.dropFirst(7)
        }
        guard AssetRef.isValidPath(String(rest)) else { return nil }
        let url = root.appendingPathComponent(String(rest))
        guard url.standardizedFileURL.path.hasPrefix(root.standardizedFileURL.path + "/") else { return nil }
        return url
    }
}

/// Cache **fraco** de assets (3.4a): enquanto alguém segura o objeto ele é compartilhado; quando o último dono o solta, o
/// próximo `load` carrega de novo (como o `ResourceCache` do Godot). Carregas simultâneas do mesmo caminho rodam o
/// carregador **uma vez**.
public final class AssetStore<Asset: AnyObject & Sendable>: @unchecked Sendable {
    private final class Weak { weak var value: Asset?; init(_ v: Asset) { value = v } }
    private let lock = NSLock()
    private var cache: [String: Weak] = [:]
    private var inFlight: [String: Task<Asset?, Never>] = [:]
    public let loader: @Sendable (String) -> Asset?
    public private(set) var loads = 0

    public init(loader: @escaping @Sendable (String) -> Asset?) { self.loader = loader }

    /// Quantos assets ainda estão vivos no cache.
    public var aliveCount: Int { lock.lock(); defer { lock.unlock() }; return cache.values.filter { $0.value != nil }.count }

    public func cached(_ path: String) -> Asset? { lock.lock(); defer { lock.unlock() }; return cache[path]?.value }

    public func load(_ path: String) -> Asset? {
        lock.lock()
        if let hit = cache[path]?.value { lock.unlock(); return hit }
        lock.unlock()
        guard let loaded = loader(path) else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let raced = cache[path]?.value { return raced }   // outra thread terminou antes: fica com a dela
        loads += 1
        cache[path] = Weak(loaded)
        return loaded
    }

    /// Carga fora da thread de quem chama; vários pedidos do mesmo caminho compartilham a mesma tarefa.
    public func loadAsync(_ path: String) async -> Asset? {
        if let hit = cached(path) { return hit }
        let task = sharedTask(for: path)
        let result = await task.value
        finish(path)
        return result
    }

    private func sharedTask(for path: String) -> Task<Asset?, Never> {
        lock.lock(); defer { lock.unlock() }
        if let running = inFlight[path] { return running }
        let task = Task.detached(priority: .utility) { [self] in load(path) }
        inFlight[path] = task
        return task
    }

    private func finish(_ path: String) { lock.lock(); inFlight[path] = nil; lock.unlock() }

    public func purgeDead() { lock.lock(); cache = cache.filter { $0.value.value != nil }; lock.unlock() }
}
