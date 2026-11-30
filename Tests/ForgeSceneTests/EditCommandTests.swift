// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeJSON
@testable import ForgeScene

private func base() throws -> SceneFile {
    try SceneFile.read(Array("""
    {"kind":"scene","version":1,"name":"S","entities":[
      {"id":"root","components":{"transform":{"position":[1,2]}}},
      {"id":"a","name":"A","parent":"root","components":{"transform":{},"follow":{"target":"b"}}},
      {"id":"b","parent":"root","components":{"sprite":{"z":2,"tint":[1,0,0,1]}}},
      {"id":"c","parent":"b"},
      {"id":"d"}
    ]}
    """.utf8))
}

private func rec(_ id: String, parent: String? = nil, comps: [(String, JSONValue)] = []) -> EntityRecord {
    EntityRecord(id: id, parent: parent, components: JSONObject(comps))
}

@Suite struct EditCommandTests {
    /// Every operation, applied and then undone through its inverse, restores the original scene.
    @Test func everyOperationHasAnExactInverse() throws {
        let original = try base()
        let ops: [EditCommand] = [
            .setField(entity: "b", component: "sprite", field: "z", value: .int(9)),
            .setField(entity: "b", component: "sprite", field: "z", value: nil),
            .setField(entity: "b", component: "sprite", field: "blend", value: .string("add")),
            .setComponents(entity: "b", JSONObject([("camera", .object(JSONObject()))])),
            .replaceComponent(entity: "b", component: "sprite", data: JSONObject([("z", .int(7))])),
            .addComponent(entity: "a", component: "sprite", data: JSONObject([("z", .int(1))]), index: 0),
            .addComponent(entity: "a", component: "camera", data: JSONObject(), index: nil),
            .removeComponent(entity: "a", component: "transform"),
            .setMeta(entity: "c", name: "Cc", extra: JSONObject([("tag", .string("x"))])),
            .spawn(rec("n", parent: "a"), index: 2),
            .spawn(rec("n2"), index: nil),
            .destroy(entity: "b"),
            .destroy(entity: "root"),
            .reparent(entity: "c", parent: "root", after: "a"),
            .reparent(entity: "d", parent: "a", after: nil),
            .reparent(entity: "b", parent: nil, after: "root"),
            .rename(entity: "b", to: "bee"),
            .setHeader({ var h = SceneHeader(original); h.name = "Other"; h.uid = "uid://abcdefghij"; return h }()),
            .batch([.destroy(entity: "c"), .spawn(rec("z"), index: nil), .rename(entity: "a", to: "aa")]),
        ]
        for op in ops {
            var s = original
            let inv = try op.apply(to: &s)
            #expect(s != original, "\(op) changed nothing")
            try inv.apply(to: &s)
            #expect(s == original, "inverse of \(op) did not restore")
        }
    }

    @Test func destroyKeepsIDsSoUndoRestoresSubtreeAtTheSamePlace() throws {
        var s = try base()
        let before = s
        let inv = try EditCommand.destroy(entity: "root").apply(to: &s)
        #expect(s.entities.map(\.id) == ["d"])
        guard case .restore(let recs, let at) = inv else { Issue.record("expected inverse: restore"); return }
        #expect(recs.map(\.id) == ["root", "a", "b", "c"] && at == 0)
        try inv.apply(to: &s)
        #expect(s == before)
    }

    @Test func failuresLeaveTheSceneUntouchedAndBatchIsAtomic() throws {
        var s = try base()
        let before = s
        let bad: [EditCommand] = [
            .setField(entity: "zz", component: "x", field: "y", value: nil),
            .setField(entity: "a", component: "nope", field: "y", value: nil),
            .addComponent(entity: "a", component: "transform", data: JSONObject(), index: nil),
            .spawn(rec("a"), index: nil), .spawn(rec("q", parent: "ghost"), index: nil),
            .reparent(entity: "root", parent: "c", after: nil), .rename(entity: "a", to: "b"),
        ]
        for c in bad { #expect(throws: (any Error).self) { try c.apply(to: &s) }; #expect(s == before) }
        #expect(throws: (any Error).self) {
            try EditCommand.batch([.destroy(entity: "c"), .rename(entity: "a", to: "aa"), .destroy(entity: "nope")]).apply(to: &s)
        }
        #expect(s == before, "batch is all or nothing")
    }

    @Test func renameRewritesEntityRefsInComponents() throws {
        var r = ComponentRegistry.standard()
        try r.register(Follow.self)
        var s = try base()
        try EditCommand.rename(entity: "b", to: "bee").apply(to: &s, registry: r)
        #expect(s.entity("a")?.components["follow"] == .object(JSONObject([("target", .string("bee"))])))
        #expect(s.entity("c")?.parent == "bee")
    }

    @Test func commandsSurviveJSONRoundTripThroughTheWire() throws {
        let cmds: [EditCommand] = [
            .setField(entity: "b", component: "sprite", field: "z", value: .int(9)), .setField(entity: "b", component: "sprite", field: "z", value: nil),
            .setComponents(entity: "b", JSONObject([("camera", .object(JSONObject()))])),
            .replaceComponent(entity: "b", component: "sprite", data: JSONObject([("z", .int(7))])),
            .addComponent(entity: "a", component: "camera", data: JSONObject([("zoom", .float(2))]), index: 1),
            .removeComponent(entity: "a", component: "transform"),
            .setMeta(entity: "c", name: nil, extra: JSONObject([("k", .bool(true))])),
            .spawn(rec("n", parent: "a", comps: [("sprite", .object(JSONObject()))]), index: nil),
            .restore([rec("p"), rec("q", parent: "p")], index: 3), .destroy(entity: "x"),
            .reparent(entity: "c", parent: nil, after: "a"), .rename(entity: "a", to: "b"),
            .setHeader(SceneHeader(try base())), .batch([.destroy(entity: "x"), .rename(entity: "a", to: "b")]),
        ]
        for c in cmds {
            let text = JSONWriter.write(c.json, policy: .never)
            let parsed = try JSONParser.parse(text)
            #expect(try EditCommand(json: parsed) == c, "\(c)")
        }
        for bad in [#"{}"#, #"{"op":"x"}"#, #"{"op":"destroy"}"#, #"{"op":"restore","records":[1],"index":0}"#, #"{"op":"reparent","entity":"a","parent":3}"#] {
            #expect(throws: EditCommand.Failure.self) { try EditCommand(json: try JSONParser.parse(bad)) }
        }
    }

    @Test func historyUndoRedoAndDragMerging() throws {
        var s = try base()
        let original = s
        var h = EditHistory()
        func move(_ x: Int, at t: Double) throws {
            try h.perform(.setField(entity: "root", component: "transform", field: "position", value: .array([.int(Int64(x)), .int(0)])), on: &s, now: t)
        }
        for i in 0..<50 { try move(i, at: Double(i) * 0.01) }       // a 0.5 s drag: one step
        #expect(h.undoStack.count == 1)
        try move(99, at: 5)                                          // after the window: a new step
        try h.perform(.destroy(entity: "d"), on: &s, now: 6)
        #expect(h.undoStack.count == 3)
        let final = s
        try h.undo(on: &s); try h.undo(on: &s)
        #expect(s.entity("root")?.components["transform"] == .object(JSONObject([("position", .array([.int(49), .int(0)]))])))
        try h.redo(on: &s); try h.redo(on: &s)
        #expect(s == final)
        try h.undo(on: &s); try h.undo(on: &s); try h.undo(on: &s)
        #expect(s == original && !h.canUndo)
        try h.perform(.destroy(entity: "d"), on: &s, now: 7)
        #expect(!h.canRedo, "a new edit clears redo")
    }
}

/// Random edits: the `diff` between the initial and final scenes, applied to the initial one, yields the final one; undoing everything goes back.
@Suite struct DiffFuzzTests {
    struct RNG { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(n)) } }

    static func randomEdit(_ s: SceneFile, _ rng: inout RNG, counter: inout Int) -> EditCommand? {
        let ids = s.entities.map(\.id)
        func pick() -> String? { ids.isEmpty ? nil : ids[rng.next(ids.count)] }
        switch rng.next(9) {
        case 0:
            counter += 1
            let parent = rng.next(3) == 0 ? nil : pick()
            return .spawn(EntityRecord(id: "n\(counter)", parent: parent, components: JSONObject([("sprite", .object(JSONObject([("z", .int(Int64(rng.next(5))))])))])), index: nil)
        case 1: return pick().map { .destroy(entity: $0) }
        case 2:
            guard let id = pick() else { return nil }
            let parent = rng.next(3) == 0 ? nil : pick()
            let sibs = s.children(of: parent).filter { $0 != id }
            return .reparent(entity: id, parent: parent, after: sibs.isEmpty || rng.next(3) == 0 ? nil : sibs[rng.next(sibs.count)])
        case 3: return pick().map { .setField(entity: $0, component: "sprite", field: "z", value: .int(Int64(rng.next(9)))) }
        case 4: return pick().map { .setField(entity: $0, component: "sprite", field: "tint", value: rng.next(2) == 0 ? nil : .array([.int(1), .int(0), .int(0), .int(1)])) }
        case 5: return pick().map { .setMeta(entity: $0, name: rng.next(2) == 0 ? nil : "N\(rng.next(4))", extra: JSONObject()) }
        case 6: return pick().map { .removeComponent(entity: $0, component: "sprite") }
        case 7: return pick().map { .addComponent(entity: $0, component: ["sprite", "camera", "transform"][rng.next(3)], data: JSONObject(), index: rng.next(2) == 0 ? nil : 0) }
        default:
            counter += 1
            return pick().map { .rename(entity: $0, to: "r\(counter)") }
        }
    }

    @Test func diffApplyAndUndoAreExactOverRandomEdits() throws {
        var checked = 0
        for seed in 1...150 {
            var rng = RNG(s: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 | 1)
            var counter = 0
            var a = SceneFile()
            for i in 0..<6 { try a.insert(EntityRecord(id: "e\(i)", parent: i > 0 && rng.next(2) == 0 ? "e\(rng.next(i))" : nil, components: JSONObject([("sprite", .object(JSONObject()))]))) }
            var b = a
            var history = EditHistory()
            for k in 0..<(5 + rng.next(25)) {
                guard let c = Self.randomEdit(b, &rng, counter: &counter) else { continue }
                let snapshot = b
                if let inv = try? history.perform(c, on: &b, now: Double(k) * 10) {
                    checked += 1
                    var t = b
                    if (try? inv.apply(to: &t)) == nil || t != snapshot {
                        Issue.record("seed \(seed): the inverse of \(c) does not restore the scene")
                    }
                }
            }
            let cmds = SceneFile.diff(from: a, to: b)
            var replay = a
            for c in cmds { try c.apply(to: &replay) }
            #expect(replay == b, "seed \(seed): diff does not reproduce")
            // An identical scene produces no commands
            #expect(SceneFile.diff(from: b, to: b).isEmpty)
            // Undoing everything returns to the start
            var back = b
            while history.canUndo { try history.undo(on: &back) }
            #expect(back == a, "seed \(seed): undo did not return to the start")
        }
        print("diff fuzz: \(checked) valid edits over 150 seeds")
        #expect(checked > 500)
    }
}
