// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeJSON
import ForgeScene

/// Lado do jogo: aceita conexões do editor e aplica operações ao `World` em execução.
public final class LiveEditServer: @unchecked Sendable {
    private var listener: UnixSocket?
    private let lock = NSLock()
    private var world: World
    private let registry: ComponentRegistry
    private var ids: [String: Entity]
    private var clients: [UnixSocket] = []
    private var stopped = false
    public private(set) var path: String?

    /// Sem soquete de escuta: as conexões chegam por `connectLocal()` (testes e jogo embutido no editor).
    public init(world: World, registry: ComponentRegistry, ids: [String: Entity]) {
        self.world = world; self.registry = registry; self.ids = ids
    }

    /// Escuta num soquete de domínio Unix (o jogo lançado pelo editor).
    public convenience init(path: String, world: World, registry: ComponentRegistry, ids: [String: Entity]) throws {
        self.init(world: world, registry: registry, ids: ids)
        self.path = path
        let l = try UnixSocket.listen(path: path)
        listener = l
        Thread.detachNewThread { [self] in acceptLoop(l) }
    }

    /// Cria um par conectado: uma ponta fica com o servidor, a outra volta para o cliente.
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
        // qualquer saída fecha a conexão: o cliente nunca fica esperando uma resposta que não virá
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
        guard let parsed = try? JSONParser.parse(frame), case .object(let o) = parsed else { return err(nil, "quadro não é JSON objeto", close: true) }
        var seq: Int64?
        if case .number(let n)? = o["seq"] { seq = n.int64 }
        guard case .number(let v)? = o["v"], v.int64 == Int64(LiveEditWire.protocolVersion) else {
            return err(seq, "protocolo não suportado (servidor fala v\(LiveEditWire.protocolVersion))", close: true)
        }
        guard case .string(let op)? = o["op"] else { return err(seq, "sem op") }
        lock.lock(); defer { lock.unlock() }
        switch op {
        case "hello":
            return (.object(JSONObject([("seq", seq.map { .int($0) } ?? .null), ("ok", .bool(true)),
                                        ("protocol", .int(Int64(LiveEditWire.protocolVersion)))])), false)
        case "set":
            if let e = apply(o) { return err(seq, e) }
        case "batch":
            // tudo ou nada: valida num World copiado (COW, O(1)) e só então confirma
            guard case .array(let ops)? = o["ops"] else { return err(seq, "batch sem ops") }
            let backup = world
            for case .object(let op) in ops {
                if let e = apply(op) { world = backup; return err(seq, e) }
            }
        default: return err(seq, "op desconhecida: \(op)")
        }
        return (.object(JSONObject([("seq", seq.map { .int($0) } ?? .null), ("ok", .bool(true))])), false)
    }

    /// Chamar com o lock tomado. Devolve a mensagem de erro, ou `nil` se aplicou.
    private func apply(_ o: JSONObject) -> String? {
        guard case .string(let id)? = o["entity"], let entity = ids[id] else { return "entidade desconhecida" }
        guard case .string(let p)? = o["path"], let path = FieldPath(p) else { return "caminho inválido" }
        guard let d = registry.descriptor(named: path.component), let fi = d.fieldIndex(path.field), let raw = o["value"] else {
            return "campo desconhecido: \(o["path"].map { "\($0)" } ?? "?")"
        }
        let f = d.fields[fi]
        // subcampo é sempre float; senão, o tipo do campo
        guard let value = LiveEditWire.value(raw, as: path.sub == nil ? f.type : .float) else { return "valor com tipo errado para \(path)" }
        do { try registry.set(path, of: entity, in: &world, to: value) } catch { return "\(error)" }
        return nil
    }
}

/// Lado do editor.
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
        guard case .object(let o) = try JSONParser.parse(f), case .bool(let ok)? = o["ok"] else { throw LiveEditWire.WireError.malformed("resposta") }
        var e: String?
        if case .string(let s)? = o["error"] { e = s }
        return Reply(ok: ok, error: e)
    }

    public func hello(version: Int = LiveEditWire.protocolVersion) throws -> Reply {
        try socket.write(LiveEditWire.encode(message(op: "hello", [], version: version)))
        return try readReply()
    }

    /// Envia sem esperar a resposta (arraste: várias operações em voo).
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
