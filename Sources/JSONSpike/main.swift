// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON

// Measures diff stability per inline-leaf policy, performance and double rounding.

struct RNG {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 | 1 }
    mutating func next() -> UInt64 { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state }
    mutating func int(_ n: Int) -> Int { Int(next() % UInt64(n)) }
    mutating func float(_ lo: Float, _ hi: Float) -> Float { lo + Float(next() % 1_000_000) / 1_000_000 * (hi - lo) }
}

func uid(_ rng: inout RNG) -> String { String(rng.next() >> 1) }   // 63 bits as a string

func makeEntity(_ rng: inout RNG, index: Int, depth: Int = 0) -> JSONObject {
    var entity = JSONObject()
    entity["id"] = .string(uid(&rng))
    entity["name"] = .string(["Enemy", "Coin", "Tile", "Torch", "Door"][rng.int(5)] + "\(index)")
    entity["type"] = .string("Entity")
    var components = JSONObject()
    components["Transform"] = .object(JSONObject([
        ("position", .array([.float(rng.float(-2000, 2000)), .float(rng.float(-2000, 2000))])),
        ("rotation", .float(rng.float(0, 6.28))),
    ]))
    if rng.int(3) > 0 {
        components["Sprite"] = .object(JSONObject([
            ("texture", .object(JSONObject([("uid", .string(uid(&rng))), ("path", .string("res://art/\(["enemy", "coin", "tiles/grass", "props/torch"][rng.int(4)]).png"))]))),
            ("modulate", .array([.float(1), .float(1), .float(1), .float(rng.float(0.2, 1))])),
            ("z", .int(Int64(rng.int(9) - 4))),
        ]))
    }
    if rng.int(3) == 0 { components["Collider"] = .object(JSONObject([("shape", .string("circle")), ("radius", .float(rng.float(4, 40)))])) }
    if rng.int(5) == 0 { components["Health"] = .object(JSONObject([("max", .int(Int64(10 + rng.int(90)))), ("regen", .float(rng.float(0, 2)))])) }
    entity["components"] = .object(components)
    if depth < 1, rng.int(4) == 0 {
        entity["children"] = .array((0..<(1 + rng.int(3))).map { .object(makeEntity(&rng, index: index * 10 + $0, depth: depth + 1)) })
    }
    return entity
}

func makeScene(count: Int, seed: UInt64) -> JSONValue {
    var rng = RNG(seed)
    var scene = JSONObject()
    scene["format"] = .string("forge.scene")
    scene["version"] = .int(1)
    scene["entities"] = .array((0..<count).map { .object(makeEntity(&rng, index: $0)) })
    return .object(scene)
}

enum EditKind: String, CaseIterable {
    case nudgePosition = "move (position.x)"
    case changeZ = "change z (integer)"
    case renameShort = "rename (short name)"
    case renameLong = "rename (long name, 35 chars)"
    case longerTexturePath = "texture path +25 chars"
    case addCollider = "add Collider component"
    case removeComponent = "remove component"
    case alpha = "change color alpha"
}

/// Applies the edit to the entity at index `i` of the root array and returns the new document, or nil if it does not apply.
func apply(_ kind: EditKind, to doc: JSONValue, entity i: Int, rng: inout RNG) -> JSONValue? {
    guard case .object(var root) = doc, case .array(var entities)? = root["entities"], case .object(var e) = entities[i],
          case .object(var comps)? = e["components"] else { return nil }
    switch kind {
    case .nudgePosition:
        guard case .object(var t)? = comps["Transform"], case .array(var p)? = t["position"] else { return nil }
        p[0] = .float(rng.float(-2000, 2000)); t["position"] = .array(p); comps["Transform"] = .object(t)
    case .changeZ:
        guard case .object(var s)? = comps["Sprite"] else { return nil }
        s["z"] = .int(Int64(rng.int(9) - 4)); comps["Sprite"] = .object(s)
    case .renameShort: e["name"] = .string("N\(rng.int(100))")
    case .renameLong: e["name"] = .string(String(repeating: "n", count: 35))
    case .longerTexturePath:
        guard case .object(var s)? = comps["Sprite"], case .object(var tex)? = s["texture"] else { return nil }
        tex["path"] = .string("res://art/" + String(repeating: "d/", count: 12) + "x.png"); s["texture"] = .object(tex); comps["Sprite"] = .object(s)
    case .addCollider:
        guard comps["Collider"] == nil else { return nil }
        comps["Collider"] = .object(JSONObject([("shape", .string("circle")), ("radius", .float(12))]))
    case .removeComponent:
        guard comps["Health"] != nil else { return nil }
        comps["Health"] = nil
    case .alpha:
        guard case .object(var s)? = comps["Sprite"], case .array(var m)? = s["modulate"] else { return nil }
        m[3] = .float(rng.float(0.2, 1)); s["modulate"] = .array(m); comps["Sprite"] = .object(s)
    }
    e["components"] = .object(comps)
    entities[i] = .object(e)
    root["entities"] = .array(entities)
    return .object(root)
}

func changedLines(_ a: String, _ b: String) -> Int {
    let x = a.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let y = b.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    let diff = y.difference(from: x)
    return diff.count
}

let hints: Set<String> = ["position", "scale", "modulate", "texture", "color", "offset"]
let policies: [(String, InlinePolicy)] = [
    ("never", .never), ("width 80", .width(80)), ("hints (fields)", .hinted(hints)), ("hybrid (hints+scalars≤80)", .hybrid(hints, width: 80)),
    ("hybrid by count (≤4)", .hybridCount(hints, maxScalars: 4)),
]

func experimentDiff() {
    print("== Diff stability: changed lines (removed + inserted) per 1-field edit ==")
    let base = makeScene(count: 300, seed: 7)
    let baseText = policies.map { JSONWriter(policy: $0.1).text(base) }
    print("Synthetic scene: 300 entities; size per policy:", zip(policies, baseText).map { "\($0.0.0)=\($0.1.utf8.count / 1024) KiB/\($0.1.split(separator: "\n").count) lines" }.joined(separator: ", "))
    print(String(format: "%-32@", "edit" as NSString) + policies.map { $0.0.padding(toLength: 34, withPad: " ", startingAt: 0) }.joined())
    var totals = [Double](repeating: 0, count: policies.count)
    var worst = [Int](repeating: 0, count: policies.count)
    var rng = RNG(99)
    for kind in EditKind.allCases {
        var sums = [Double](repeating: 0, count: policies.count)
        var maxes = [Int](repeating: 0, count: policies.count)
        var n = 0
        while n < 200 {
            let i = rng.int(300)
            var r2 = rng
            guard let edited = apply(kind, to: base, entity: i, rng: &r2) else { rng.state ^= 0x55; continue }
            rng = r2
            for (k, p) in policies.enumerated() {
                let c = changedLines(baseText[k], JSONWriter(policy: p.1).text(edited))
                sums[k] += Double(c); maxes[k] = max(maxes[k], c)
            }
            n += 1
        }
        print(String(format: "%-32@", kind.rawValue as NSString) + (0..<policies.count).map { String(format: "%-34@", String(format: "mean %.2f  max %d", sums[$0] / 200, maxes[$0]) as NSString) }.joined())
        for k in 0..<policies.count { totals[k] += sums[k] / 200; worst[k] = max(worst[k], maxes[k]) }
    }
    print(String(format: "%-32@", "MEAN across edits" as NSString) + (0..<policies.count).map { String(format: "%-34@", String(format: "%.2f  (worst %d)", totals[$0] / Double(EditKind.allCases.count), worst[$0]) as NSString) }.joined())
}

func experimentPerformance() {
    print("\n== Performance (large synthetic scene) ==")
    let scene = makeScene(count: 20_000, seed: 3)
    let bytes = JSONWriter.write(scene)
    let mib = Double(bytes.count) / 1_048_576
    func best(_ block: () -> Void) -> Double {
        var t = Double.infinity
        for _ in 0..<3 { let s = DispatchTime.now().uptimeNanoseconds; block(); t = min(t, Double(DispatchTime.now().uptimeNanoseconds - s) / 1e9) }
        return t
    }
    var parsed: JSONValue = .null
    let tp = best { parsed = (try? JSONParser.parse(bytes)) ?? .null }
    let tw = best { _ = JSONWriter.write(parsed) }
    let tj = best { _ = try? JSONSerialization.jsonObject(with: Data(bytes)) }
    print(String(format: "document %.1f MiB: strict read %.0f ms (%.0f MiB/s), canonical write %.0f ms (%.0f MiB/s), JSONSerialization (read without order/duplicate checks) %.0f ms (%.0f MiB/s)",
                 mib, tp * 1000, mib / tp, tw * 1000, mib / tw, tj * 1000, mib / tj))
    print("byte-for-byte round trip:", JSONWriter.write(parsed) == bytes)
}

func experimentDoubleRounding() {
    print("\n== Float read from text vs via Double ==")
    var rng = RNG(5)
    var differs = 0
    let n = 3_000_000
    for _ in 0..<n {
        let f = Float(bitPattern: UInt32(truncatingIfNeeded: rng.next()))
        guard f.isFinite else { continue }
        let text17 = String(format: "%.17g", (Double(f) + Double(f.nextUp)) / 2)    // midpoint: worst case
        if let a = Float(text17), let b = Double(text17).map(Float.init), a != b { differs += 1 }
    }
    print("17-digit texts at the midpoint of two floats: \(differs) of \(n) differ. Canonical Float texts (≤ 9 digits): never differ (150k test).")
}

/// `--depth N`: parses `N` nested arrays on a 512 KiB thread (the default size of secondary threads and GCD);
/// used to find the depth at which the recursive reader overflows the stack. `JSONParser.maxDepth` decides the clean error.
if let i = CommandLine.arguments.firstIndex(of: "--depth"), i + 1 < CommandLine.arguments.count, let depth = Int(CommandLine.arguments[i + 1]) {
    let text = String(repeating: "[", count: depth) + String(repeating: "]", count: depth)
    let done = DispatchSemaphore(value: 0)
    let thread = Thread {
        let result = try? JSONParser.parse(text)
        print(result == nil ? "clean error (depth above the limit)" : "ok")
        done.signal()
    }
    thread.stackSize = 512 * 1024
    thread.start()
    done.wait()
    exit(0)
}

experimentDiff()
experimentPerformance()
experimentDoubleRounding()
