// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeJSON
@testable import ForgeScene

@Suite(.serialized) struct ImportDatabaseTests {
    private func project() throws -> URL {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-imp-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("art"), withIntermediateDirectories: true)
        return dir
    }
    private func db(_ root: URL) -> ImportDatabase { ImportDatabase(root: root, importers: [CopyImporter(id: "texture", extensions: ["png"])]) }

    @Test func createsSidecarsWithStableUIDsAndImportsOnce() throws {
        let root = try project(); defer { try? FileManager.default.removeItem(at: root) }
        try Data([1, 2, 3]).write(to: root.appendingPathComponent("art/hero.png"))
        try Data([9]).write(to: root.appendingPathComponent("readme.txt"))   // no importer: ignored
        let d = db(root)
        let r1 = try d.scan()
        #expect(r1.imported == ["art/hero.png"] && r1.newUIDs == ["art/hero.png"] && r1.diagnostics.isEmpty)
        let uid = try #require(d.uidIndex.first { $0.value == "art/hero.png" }?.key)
        #expect(AssetRef.isValidUID(uid))
        #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("art/hero.png.forgeimport").path))
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("readme.txt.forgeimport").path))
        let dir = try #require(d.artifactDirectory(forPath: "art/hero.png"))
        #expect(try Data(contentsOf: dir.appendingPathComponent("hero.png")) == Data([1, 2, 3]))
        // Second scan: nothing changes, same UID
        let r2 = try db(root).scan()
        #expect(r2.imported.isEmpty && r2.upToDate == ["art/hero.png"] && r2.newUIDs.isEmpty)
        #expect(try db(root).scan().upToDate.count == 1)
        let d2 = db(root); try d2.scan()
        #expect(d2.uidIndex[uid] == "art/hero.png", "the UID survives")
    }

    @Test func changedSourceOrParametersReimportAndOrphansAreRemoved() throws {
        let root = try project(); defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("art/a.png")
        try Data([1]).write(to: file)
        let d = db(root); try d.scan()
        let first = try #require(d.artifactDirectory(forPath: "art/a.png"))
        try Data([1, 1]).write(to: file)
        let r = try d.scan()
        #expect(r.imported == ["art/a.png"] && r.removedOrphans.count == 1, "old artifact deleted")
        #expect(!FileManager.default.fileExists(atPath: first.path))
        // Changing a parameter in the sidecar reimports
        let sidecar = file.appendingPathExtension("forgeimport")
        var text = try String(contentsOf: sidecar, encoding: .utf8)
        text = text.replacingOccurrences(of: "\"parameters\": {}", with: "\"parameters\": {\"filter\": \"linear\"}")
        try text.write(to: sidecar, atomically: true, encoding: .utf8)
        #expect(try d.scan().imported == ["art/a.png"])
        // A newer importer version reimports everything of that type
        var bumped = CopyImporter(id: "texture", extensions: ["png"]); bumped.version = 2
        #expect(try ImportDatabase(root: root, importers: [bumped]).scan().imported == ["art/a.png"])
    }

    @Test func copiedFileWithItsSidecarGetsANewUID() throws {
        let root = try project(); defer { try? FileManager.default.removeItem(at: root) }
        try Data([5, 5]).write(to: root.appendingPathComponent("art/a.png"))
        let d = db(root); try d.scan()
        let a = root.appendingPathComponent("art/a.png"), b = root.appendingPathComponent("art/b.png")
        try FileManager.default.copyItem(at: a, to: b)
        try FileManager.default.copyItem(at: a.appendingPathExtension("forgeimport"), to: b.appendingPathExtension("forgeimport"))
        let r = try d.scan()
        #expect(r.diagnostics.contains { $0.message.contains("duplicated") })
        #expect(Set(d.uidIndex.keys).count == 2 && Set(d.uidIndex.values) == ["art/a.png", "art/b.png"])
    }

    @Test func brokenSidecarsAndFailingImportsAreReportedNotFatal() throws {
        let root = try project(); defer { try? FileManager.default.removeItem(at: root) }
        try Data([1]).write(to: root.appendingPathComponent("art/ok.png"))
        try Data().write(to: root.appendingPathComponent("art/empty.png"))          // the importer rejects it
        try Data([2]).write(to: root.appendingPathComponent("art/garbage.png"))
        try Data("not json".utf8).write(to: root.appendingPathComponent("art/garbage.png.forgeimport"))
        let d = db(root)
        let r = try d.scan()
        #expect(r.imported.sorted() == ["art/garbage.png", "art/ok.png"])
        #expect(r.diagnostics.contains { $0.path == "art/empty.png" && $0.severity == .error })
        #expect(r.diagnostics.contains { $0.path == "art/garbage.png" && $0.message.contains("unreadable") })
        // The index is handed to AssetResolver
        let resolver = AssetResolver(root: root, uidIndex: d.uidIndex)
        let uid = try #require(d.uidIndex.first { $0.value == "art/ok.png" }?.key)
        #expect(resolver.resolve(AssetRef(uid: uid, path: "old/path.png")) == .byUID(path: "art/ok.png"), "the file moved: the UID finds it")
    }
}
