// Copyright © 2026 Luan Aiezza.

import Foundation

/// `res://` (read-only game resources: the bundle or project root) and `user://` (player data:
/// Application Support), as in Godot. Any path that escapes the root (`..`, absolute) is rejected.
public struct AssetPaths: Sendable {
    public var resRoot: URL
    public var userRoot: URL

    public init(resRoot: URL, userRoot: URL) { self.resRoot = resRoot; self.userRoot = userRoot }

    /// `user://` maps to `~/Library/Application Support/<appName>`.
    public static func standard(resRoot: URL, appName: String) -> AssetPaths {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return AssetPaths(resRoot: resRoot, userRoot: support.appendingPathComponent(appName))
    }

    /// Accepts `res://a/b.png`, `user://save.json` or a project-root-relative path (same as `res://`). `nil` if invalid.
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

/// Weak asset cache: while anyone holds the object it is shared; once the last owner releases it, the
/// next `load` loads it again (like Godot's `ResourceCache`). Concurrent loads of the same path run the
/// loader once.
public final class AssetStore<Asset: AnyObject & Sendable>: @unchecked Sendable {
    private final class Weak { weak var value: Asset?; init(_ v: Asset) { value = v } }
    private let lock = NSLock()
    private var cache: [String: Weak] = [:]
    private var inFlight: [String: Task<Asset?, Never>] = [:]
    public let loader: @Sendable (String) -> Asset?
    public private(set) var loads = 0

    public init(loader: @escaping @Sendable (String) -> Asset?) { self.loader = loader }

    /// Number of assets still alive in the cache.
    public var aliveCount: Int { lock.lock(); defer { lock.unlock() }; return cache.values.filter { $0.value != nil }.count }

    public func cached(_ path: String) -> Asset? { lock.lock(); defer { lock.unlock() }; return cache[path]?.value }

    public func load(_ path: String) -> Asset? {
        lock.lock()
        if let hit = cache[path]?.value { lock.unlock(); return hit }
        lock.unlock()
        guard let loaded = loader(path) else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let raced = cache[path]?.value { return raced }   // another thread finished first: keep its result
        loads += 1
        cache[path] = Weak(loaded)
        return loaded
    }

    /// Loads off the caller's thread; concurrent requests for the same path share one task.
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
