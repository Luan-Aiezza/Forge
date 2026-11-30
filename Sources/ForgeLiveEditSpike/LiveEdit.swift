// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeJSON
import ForgeScene

/// Game side: accepts editor connections and applies operations to the running `World`.
public final class LiveEditServer: @unchecked Sendable {
    private var listener: UnixSocket?
    private let lock = NSLock()
    private var world: World
    private let registry: ComponentRegistry
    private var ids: [String: Entity]
    private var clients: [UnixSocket] = []
    private var stopped = false
    public private(set) var path: String?

    /// No listening socket: connections arrive through `connectLocal()` (tests and a game embedded in the editor).
    public init(world: World, registry: ComponentRegistry, ids: [String: Entity]) {
        self.world = world; self.registry = registry; self.ids = ids
    }

    /// Listens on a Unix domain socket (the game launched by the editor).
    public convenience init(path: String, world: World, registry: ComponentRegistry, ids: [String: Entity]) throws {
        self.init(world: world, registry: registry, ids: ids)
        self.path = path
        let l = try UnixSocket.listen(path: path)
        listener = l
        Thread.detachNewThread { [self] in acceptLoop(l) }
    }

    /// Creates a connected pair: one end stays with the server, the other goes back to the client.
    public func connectLocal() throws -> LiveEditClient {
        var fds: [Int32] = [0, 0]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &fds) == 0 else { throw UnixSocket.posix() }
        adopt(UnixSocket(fd: fds[0]))
        return LiveEditClient(socket: UnixSocket(fd: fds[1]))
    }

    private func adopt(_ c: UnixSocket) {
        lock.lock(); clients.append(c); lock.unlock()
        Thread.detachNewThread { [self] in serve(c) }
    }

    public func withWorld<R>(_ body: (inout World) throws -> R) rethrows -> R {
        lock.lock(); defer { lock.unlock() }
        return try body(&world)
    }

    public func stop() {
        lock.lock(); stopped = true; let cs = clients; lock.unlock()
        listener?.shutdownBoth(); cs.forEach { $0.shutdownBoth() }
        if let path { unlink(path) }
    }

    private func acceptLoop(_ l: UnixSocket) {
        while let c = try? l.accept() { adopt(c) }
    }

    private func serve(_ c: UnixSocket) {
        // any exit closes the connection: the client never waits for a reply that will not come
        defer { c.shutdownBoth() }
        while let frame = try? c.readFrame() {
            let reply = handle(frame)
            do { try c.write(LiveEditWire.encode(reply.message)) } catch { return }
            if reply.close { return }
        }
    }

    private func handle(_ frame: [UInt8]) -> (message: JSONValue, close: Bool) {
        func err(_ seq: Int64?, _ text: String, close: Bool = false) -> (JSONValue, Bool) {
            (.object(JSONObject([("seq", seq.map { .int($0) } ?? .null), ("ok", .bool(false)), ("error", .string(text))])), close)
        }
        guard let parsed = try? JSONParser.parse(frame), case .object(let o) = parsed else { return err(nil, "frame is not a JSON object", close: true) }
        var seq: Int64?
        if case .number(let n)? = o["seq"] { seq = n.int64 }
        guard case .number(let v)? = o["v"], v.int64 == Int64(LiveEditWire.protocolVersion) else {
            return err(seq, "unsupported protocol (server speaks v\(LiveEditWire.protocolVersion))", close: true)
        }
        guard case .string(let op)? = o["op"] else { return err(seq, "missing op") }
        lock.lock(); defer { lock.unlock() }
        switch op {
        case "hello":
            return (.object(JSONObject([("seq", seq.map { .int($0) } ?? .null), ("ok", .bool(true)),
                                        ("protocol", .int(Int64(LiveEditWire.protocolVersion)))])), false)
        case "set":
            if let e = apply(o) { return err(seq, e) }
        case "batch":
            // all or nothing: validate on a copied World (COW, O(1)), then commit
            guard case .array(let ops)? = o["ops"] else { return err(seq, "batch without ops") }
            let backup = world
            for case .object(let op) in ops {
                if let e = apply(op) { world = backup; return err(seq, e) }
            }
        default: return err(seq, "unknown op: \(op)")
        }
        return (.object(JSONObject([("seq", seq.map { .int($0) } ?? .null), ("ok", .bool(true))])), false)
    }

    /// Call with the lock held. Returns the error message, or `nil` if applied.
    private func apply(_ o: JSONObject) -> String? {
        guard case .string(let id)? = o["entity"], let entity = ids[id] else { return "unknown entity" }
        guard case .string(let p)? = o["path"], let path = FieldPath(p) else { return "invalid path" }
        guard let d = registry.descriptor(named: path.component), let fi = d.fieldIndex(path.field), let raw = o["value"] else {
            return "unknown field: \(o["path"].map { "\($0)" } ?? "?")"
        }
        let f = d.fields[fi]
        // a subfield is always float; otherwise the field's type
        guard let value = LiveEditWire.value(raw, as: path.sub == nil ? f.type : .float) else { return "value with wrong type for \(path)" }
        do { try registry.set(path, of: entity, in: &world, to: value) } catch { return "\(error)" }
        return nil
    }
}

/// Editor side.
public final class LiveEditClient: @unchecked Sendable {
    private let socket: UnixSocket
    private var seq: Int64 = 0

    public init(path: String) throws { socket = try UnixSocket.connect(path: path) }
    init(socket: UnixSocket) { self.socket = socket }
    public func close() { socket.shutdownBoth() }

    private func message(op: String, _ fields: [(String, JSONValue)], version: Int = LiveEditWire.protocolVersion) -> JSONValue {
        seq += 1
        return .object(JSONObject([("v", .int(Int64(version))), ("seq", .int(seq)), ("op", .string(op))] + fields))
    }

    public struct Reply: Equatable { public let ok: Bool; public let error: String? }

    public func readReply() throws -> Reply {
        guard let f = try socket.readFrame() else { throw LiveEditWire.WireError.closed }
        guard case .object(let o) = try JSONParser.parse(f), case .bool(let ok)? = o["ok"] else { throw LiveEditWire.WireError.malformed("response") }
        var e: String?
        if case .string(let s)? = o["error"] { e = s }
        return Reply(ok: ok, error: e)
    }

    public func hello(version: Int = LiveEditWire.protocolVersion) throws -> Reply {
        try socket.write(LiveEditWire.encode(message(op: "hello", [], version: version)))
        return try readReply()
    }

    /// Sends without waiting for the reply (drag: several operations in flight).
    public func sendSet(entity: String, path: String, value: FieldValue) throws {
        try socket.write(LiveEditWire.encode(message(op: "set", [("entity", .string(entity)), ("path", .string(path)),
                                                                 ("value", LiveEditWire.json(value))])))
    }

    public func set(entity: String, path: String, value: FieldValue) throws -> Reply {
        try sendSet(entity: entity, path: path, value: value)
        return try readReply()
    }

    public func batch(_ ops: [(entity: String, path: String, value: FieldValue)]) throws -> Reply {
        let list = ops.map { JSONValue.object(JSONObject([("entity", .string($0.entity)), ("path", .string($0.path)), ("value", LiveEditWire.json($0.value))])) }
        try socket.write(LiveEditWire.encode(message(op: "batch", [("ops", .array(list))])))
        return try readReply()
    }

    public func sendRaw(_ bytes: [UInt8]) throws { try socket.write(bytes) }
}
