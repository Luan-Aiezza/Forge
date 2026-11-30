// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import Testing
@testable import ForgeLiveEditSpike
@testable import ForgeScene

@Component("sprite")
struct Sprite: Equatable {
    var position: SIMD2<Float> = .zero
    var tint: SIMD4<Float> = .one
    var opacity: Float = 1
    var texture: String = ""
    var layer: Int = 0
}

private struct Fixture {
    let server: LiveEditServer
    let client: LiveEditClient
    let entities: [Entity]

    init(count: Int = 300) throws {
        var registry = ComponentRegistry()
        try registry.register(Sprite.self)
        var world = World()
        var ids: [String: Entity] = [:]
        var es: [Entity] = []
        for i in 0..<count { let e = world.spawn(Sprite()); ids["e\(i)"] = e; es.append(e) }
        server = LiveEditServer(world: world, registry: registry, ids: ids)
        client = try server.connectLocal()
        entities = es
    }
    func sprite(_ i: Int) -> Sprite? { server.withWorld { $0.get(Sprite.self, for: entities[i]) } }
    func close() { client.close(); server.stop() }
}

@Suite(.serialized) struct LiveEditTests {
    @Test func helloAndSetRoundTrip() throws {
        let f = try Fixture(); defer { f.close() }
        #expect(try f.client.hello() == .init(ok: true, error: nil))
        #expect(try f.client.set(entity: "e3", path: "sprite.position", value: .vec2(SIMD2(10, 20))).ok)
        #expect(try f.client.set(entity: "e3", path: "sprite.tint.a", value: .float(0.5)).ok)
        #expect(f.sprite(3)?.position == SIMD2(10, 20) && f.sprite(3)?.tint.w == 0.5)
        #expect(f.sprite(4) == Sprite())   // neighbor untouched
    }

    @Test func errorsComeBackAsRepliesAndTheConnectionSurvives() throws {
        let f = try Fixture(); defer { f.close() }
        #expect(try f.client.set(entity: "nope", path: "sprite.layer", value: .int(1)).error == "unknown entity")
        #expect(try f.client.set(entity: "e0", path: "sprite.layer", value: .string("x")).error?.contains("wrong type") == true)
        #expect(try f.client.set(entity: "e0", path: "sprite.nope", value: .int(1)).ok == false)
        #expect(try f.client.set(entity: "e0", path: "sprite.layer", value: .int(9)).ok)
        #expect(f.sprite(0)?.layer == 9)
    }

    @Test func batchIsAllOrNothing() throws {
        let f = try Fixture(); defer { f.close() }
        let bad = try f.client.batch([("e1", "sprite.layer", .int(5)), ("e2", "sprite.layer", .string("x"))])
        #expect(!bad.ok)
        #expect(f.sprite(1)?.layer == 0, "the first operation was undone")
        #expect(try f.client.batch([("e1", "sprite.layer", .int(5)), ("e2", "sprite.layer", .int(6))]).ok)
        #expect(f.sprite(1)?.layer == 5 && f.sprite(2)?.layer == 6)
    }

    @Test func unsupportedVersionClosesWithError() throws {
        let f = try Fixture(); defer { f.close() }
        let r = try f.client.hello(version: 99)
        #expect(!r.ok && r.error?.contains("protocol") == true)
        #expect(throws: (any Error).self) { _ = try f.client.hello() }   // server closed
    }

    @Test func garbageAndHugeFramesDoNotKillTheServer() throws {
        let f = try Fixture(); defer { f.close() }
        let bad = try f.server.connectLocal()
        try bad.sendRaw(LiveEditWire.encode(.string("not an object")))
        #expect(try bad.readReply().ok == false)
        let huge = try f.server.connectLocal()
        try huge.sendRaw([0x7F, 0xFF, 0xFF, 0xFF])   // 2 GiB frame
        #expect(throws: (any Error).self) { _ = try huge.readReply() }
        #expect(try f.client.hello().ok)   // the other client keeps working
    }

    @Test func latencyOfOneDragStepAndThroughputOfAPipelinedDrag() throws {
        let f = try Fixture(); defer { f.close() }
        let n = 2000
        var lat: [Double] = []
        for i in 0..<n {
            let t0 = ContinuousClock.now
            _ = try f.client.set(entity: "e7", path: "sprite.position", value: .vec2(SIMD2(Float(i), 0)))
            lat.append(Double((ContinuousClock.now - t0) / .microseconds(1)))
        }
        lat.sort()
        let p50 = lat[n / 2], p99 = lat[n * 99 / 100], worst = lat[n - 1]
        let t0 = ContinuousClock.now
        // window of 64 in-flight operations: without a limit, both sides block with full buffers (deadlock)
        var inFlight = 0
        for i in 0..<n {
            try f.client.sendSet(entity: "e8", path: "sprite.position", value: .vec2(SIMD2(Float(i), 0)))
            inFlight += 1
            if inFlight == 64 { _ = try f.client.readReply(); inFlight -= 1 }
        }
        for _ in 0..<inFlight { _ = try f.client.readReply() }
        let pipelined = Double((ContinuousClock.now - t0) / .microseconds(1)) / Double(n)
        print("socket: round trip p50 \(p50) µs, p99 \(p99) µs, worst \(worst) µs; in flight \(pipelined) µs/operation")
        #expect(f.sprite(8)?.position.x == Float(n - 1))
        #expect(p99 < 2000, "p99 below 2 ms")
    }

    /// Real named socket (the game launched by the editor). The development environment sandbox
    /// forbids `bind`; in that case the test skips itself (verify outside the sandbox).
    @Test func namedSocketWorksWhenBindIsAllowed() throws {
        var registry = ComponentRegistry()
        try registry.register(Sprite.self)
        var world = World()
        let e = world.spawn(Sprite())
        let path = "/tmp/forge-live-\(UUID().uuidString.prefix(8)).sock"
        let server: LiveEditServer
        do {
            server = try LiveEditServer(path: path, world: world, registry: registry, ids: ["a": e])
        } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(EPERM) {
            print("bind denied by the sandbox; named socket test skipped")
            return
        }
        defer { server.stop() }
        let c = try LiveEditClient(path: path)
        #expect(try c.set(entity: "a", path: "sprite.layer", value: .int(4)).ok)
        #expect(server.withWorld { $0.get(Sprite.self, for: e)?.layer } == 4)
    }

    /// Baseline: the alternative is to save the whole scene and reload it on every drag step.
    @Test func saveAndReloadBaselineForTheSameDrag() throws {
        var registry = ComponentRegistry()
        try registry.register(Sprite.self)
        func sceneJSON(_ x: Float) -> JSONValue {
            .object(JSONObject([("entities", .array((0..<300).map { i in
                .object(JSONObject([("id", .string("e\(i)")), ("sprite", .object(JSONObject([
                    ("position", .array([.float(i == 7 ? x : 0), .float(0)])), ("opacity", .float(1)), ("layer", .int(0))])))]))
            }))]))
        }
        let url = URL(fileURLWithPath: "/tmp/forge-live-\(UUID().uuidString.prefix(8)).forge.json")
        defer { try? FileManager.default.removeItem(at: url) }
        let n = 200
        var world = World()
        let es = (0..<300).map { _ in world.spawn(Sprite()) }
        let t0 = ContinuousClock.now
        for i in 0..<n {
            try Data(JSONWriter.write(sceneJSON(Float(i)))).write(to: url, options: .atomic)
            // reload: read, parse and reapply (only what the registry knows)
            let parsed = try JSONParser.parse(Array(try Data(contentsOf: url)))
            guard case .object(let o) = parsed, case .array(let list)? = o["entities"] else { Issue.record("scene"); return }
            for (k, item) in list.enumerated() {
                guard case .object(let ent) = item, case .object(let s)? = ent["sprite"], let pos = s["position"],
                      let v = LiveEditWire.value(pos, as: .vec2) else { continue }
                try registry.set(FieldPath("sprite.position")!, of: es[k], in: &world, to: v)
            }
        }
        let perStep = Double((ContinuousClock.now - t0) / .microseconds(1)) / Double(n)
        print("save+reload (300 entities): \(perStep) µs per drag step")
        #expect(world.get(Sprite.self, for: es[7])?.position.x == Float(n - 1))
    }
}
