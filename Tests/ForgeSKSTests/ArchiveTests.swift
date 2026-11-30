// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeSKS

/// Custom object that produces a generic `$class`, sharing and cycles with the real `NSKeyedArchiver`.
@objc(ForgeTestNode) final class TestNode: NSObject, NSSecureCoding {
    static var supportsSecureCoding: Bool { true }
    var name: String
    var children: [TestNode] = []
    var parent: TestNode?
    var scale: Double = 1
    var tags: [String: Int] = [:]
    var blob = Data()
    init(_ n: String) { name = n }
    func encode(with c: NSCoder) {
        c.encode(name, forKey: "_name"); c.encode(children as NSArray, forKey: "_children"); c.encode(parent, forKey: "_parent")
        c.encode(scale, forKey: "_scale"); c.encode(tags as NSDictionary, forKey: "_tags"); c.encode(blob, forKey: "_blob")
    }
    required init?(coder c: NSCoder) { fatalError("write-only") }
}

/// `NSKeyedArchiver` is recursive, so archive on a thread with a large stack.
private func archive(_ root: Any) throws -> [UInt8] {
    nonisolated(unsafe) var result: [UInt8] = []
    nonisolated(unsafe) let boxed = root
    let done = DispatchSemaphore(value: 0)
    let t = Thread { result = rawArchive(boxed); done.signal() }
    t.stackSize = 512 << 20
    t.start()
    done.wait()
    return result
}

private func rawArchive(_ root: Any) -> [UInt8] {
    let a = NSKeyedArchiver(requiringSecureCoding: false)
    a.outputFormat = .binary
    a.encode(root, forKey: "root")
    a.finishEncoding()
    return Array(a.encodedData)
}

@Suite struct BinaryPlistTests {
    @Test func readsWhatFoundationWrites() throws {
        let dict: [String: Any] = ["s": "olá ✓", "i": 42, "neg": -7, "big": Int64.max, "f": 1.5, "b": true, "d": Data([1, 2, 3]),
                                   "a": [1, "x", false], "n": ["k": "v"], "long": String(repeating: "z", count: 300), "empty": [Any]()]
        let bytes = Array(try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0))
        let v = try BinaryPlist.parse(bytes)
        #expect(v["s"] == .string("olá ✓") && v["i"] == .int(42) && v["neg"] == .int(-7) && v["big"] == .int(Int64.max))
        #expect(v["f"] == .real(1.5) && v["b"] == .bool(true) && v["d"] == .data([1, 2, 3]))
        #expect(v["a"] == .array([.int(1), .string("x"), .bool(false)]) && v["n"]?["k"] == .string("v"))
        #expect(v["long"] == .string(String(repeating: "z", count: 300)) && v["empty"] == .array([]))
    }

    @Test func rejectsGarbageAndTruncationWithoutCrashing() throws {
        let good = Array(try PropertyListSerialization.data(fromPropertyList: ["a": [1, 2, 3], "b": "text"], format: .binary, options: 0))
        #expect(throws: PlistError.self) { try BinaryPlist.parse([]) }
        #expect(throws: PlistError.self) { try BinaryPlist.parse(Array("<?xml version=\"1.0\"?>".utf8)) }
        for cut in stride(from: 0, to: good.count, by: 3) { _ = try? BinaryPlist.parse(Array(good.prefix(cut))) }
        var seed: UInt64 = 7
        func rnd() -> UInt64 { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return seed }
        var rejected = 0
        for _ in 0..<4000 {
            var b = good
            for _ in 0..<(1 + Int(rnd() % 4)) { b[Int(rnd() % UInt64(b.count))] = UInt8(truncatingIfNeeded: rnd()) }
            if (try? BinaryPlist.parse(b)) == nil { rejected += 1 }
        }
        #expect(rejected > 0)
    }

    @Test func detectsCircularReferencesInThePlist() {
        // Object 0 is the array [0], pointing to itself.
        var b = Array("bplist00".utf8)
        let objOffset = b.count
        b += [0xA1, 0x00]
        let table = b.count
        b += [UInt8(objOffset)]
        b += [0, 0, 0, 0, 0, 0, 1, 1, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, UInt8(table)]
        #expect(throws: PlistError.self) { try BinaryPlist.parse(b) }
    }
}

@Suite struct KeyedArchiveTests {
    @Test func resolvesFoundationClassesSharedObjectsAndCycles() throws {
        let root = TestNode("root")
        let a = TestNode("a"), b = TestNode("b")
        a.parent = root; b.parent = root
        root.children = [a, b, a]            // `a` appears twice but is a single object in the archive
        root.scale = 0.5; root.tags = ["x": 1, "y": 2]; root.blob = Data([9, 8])
        let ar = try KeyedArchive.read(try archive(root))
        let r = try #require(ar.root?.object)
        #expect(r.className == "ForgeTestNode" && r["_name"]?.string == "root" && r["_scale"]?.double == 0.5)
        #expect(r["_tags"]?["y"]?.int == 2)
        guard case .data(let d)? = r["_blob"] else { Issue.record("data"); return }
        #expect(d == [9, 8])
        let kids = try #require(r["_children"]?.list)
        #expect(kids.count == 3 && kids[0].object === kids[2].object, "sharing preserved")
        #expect(kids[1].object?["_name"]?.string == "b")
        #expect(kids[0].object?["_parent"]?.object === r, "cycle resolved to the same object")
    }

    @Test func rejectsWhatIsNotAKeyedArchive() throws {
        let plain = Array(try PropertyListSerialization.data(fromPropertyList: ["a": 1], format: .binary, options: 0))
        #expect(throws: ArchiveError.self) { try KeyedArchive.read(plain) }
        #expect(throws: ArchiveError.self) { try KeyedArchive.read([1, 2, 3]) }
    }

    @Test func deepChainsDoNotOverflowTheStack() throws {
        // Releasing a deep object chain is also recursive, so everything runs on a large-stack thread.
        nonisolated(unsafe) var outcome: (shallowOK: Bool, deepRejected: Bool) = (false, false)
        let done = DispatchSemaphore(value: 0)
        let t = Thread {
            var node = TestNode("leaf")
            for i in 0..<150 { let p = TestNode("n\(i)"); p.children = [node]; node = p }
            outcome.shallowOK = (try? KeyedArchive.read(rawArchive(node))) != nil
            var deeper = TestNode("leaf")
            for i in 0..<2000 { let p = TestNode("n\(i)"); p.children = [deeper]; deeper = p }
            do { _ = try KeyedArchive.read(rawArchive(deeper)) } catch is ArchiveError { outcome.deepRejected = true } catch {}
            done.signal()
        }
        t.stackSize = 512 << 20
        t.start()
        done.wait()
        #expect(outcome.shallowOK, "150 node levels are read")
        #expect(outcome.deepRejected, "2000 levels are rejected with an error, without overflowing the stack")
    }

    /// The 9 real Xcode `.sks` files (not redistributable; only run where `Fixtures/sks/apple` exists).
    @Test func readsTheRealAppleFixturesWhenPresent() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/sks/apple")
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.filter { $0.pathExtension == "sks" } ?? []
        guard !files.isEmpty else { print("no Apple fixtures; skipped"); return }
        for f in files {
            let ar = try KeyedArchive.read(contentsOf: f)
            #expect(ar.root != nil && ar.objectCount > 5, "\(f.lastPathComponent)")
        }
        let scene = try KeyedArchive.read(contentsOf: dir.appendingPathComponent("MyScene.sks"))
        #expect(scene.root?.object?.className == "SKScene", "MyScene.sks stores the scene under `scene`")
        #expect(scene.objectCount == 882)
    }
}
