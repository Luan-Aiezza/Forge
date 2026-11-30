// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore

/// Runs `httpRequest` components with URLSession. Results arrive on a background queue and are applied on the next `update`, so the world is
/// only touched from the simulation thread.
public final class HTTPRequestSystem: @unchecked Sendable {
    private struct Result { var status: Int; var body: String; var error: String }
    private let lock = NSLock()
    private var finished: [Entity: Result] = [:]
    private var running: [Entity: URLSessionTask] = [:]
    private let session: URLSession

    public init(session: URLSession = .shared) { self.session = session }

    public var activeCount: Int { lock.lock(); defer { lock.unlock() }; return running.count }

    public func update(_ world: inout World) {
        lock.lock()
        let results = finished
        finished = [:]
        for e in results.keys { running[e] = nil }
        lock.unlock()
        for (e, r) in results where world.isAlive(e) {
            guard var n = world.get(HTTPRequestNode.self, for: e) else { continue }
            n.busy = false; n.done = true; n.status = r.status; n.response = r.body; n.error = r.error
            world.insert(n, to: e)
        }
        var requests: [(Entity, HTTPRequestNode)] = []
        world.forEach(HTTPRequestNode.self) { e, n in if n.request { requests.append((e, n)) } }
        for (e, var n) in requests {
            n.request = false
            guard let url = URL(string: n.url), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                n.done = true; n.busy = false; n.status = 0; n.response = ""; n.error = "invalid URL"
                world.insert(n, to: e); continue
            }
            lock.lock(); running[e]?.cancel(); lock.unlock()
            var request = URLRequest(url: url, timeoutInterval: TimeInterval(n.timeout))
            request.httpMethod = n.method.uppercased()
            if !n.body.isEmpty { request.httpBody = Data(n.body.utf8) }
            n.busy = true; n.done = false; n.status = 0; n.response = ""; n.error = ""
            world.insert(n, to: e)
            let task = session.dataTask(with: request) { [weak self] data, response, error in
                guard let self else { return }
                let r = Result(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data.map { String(decoding: $0, as: UTF8.self) } ?? "",
                               error: error.map { ($0 as NSError).localizedDescription } ?? "")
                self.lock.lock(); self.finished[e] = r; self.lock.unlock()
            }
            lock.lock(); running[e] = task; lock.unlock()
            task.resume()
        }
    }
}
