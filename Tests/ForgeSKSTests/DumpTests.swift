// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeSKS

@Suite struct DumpTests {
    @Test func dump() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent(ProcessInfo.processInfo.environment["SKS_DIR"] ?? "Fixtures/sks/apple")
        guard let name = ProcessInfo.processInfo.environment["SKS_DUMP"] else { return }
        let ar = try KeyedArchive.read(contentsOf: dir.appendingPathComponent(name))
        let depth = Int(ProcessInfo.processInfo.environment["SKS_DEPTH"] ?? "6") ?? 6
        try? (ar.root?.dump(maxDepth: depth) ?? "sem raiz").write(toFile: "/tmp/dbg/dump.txt", atomically: true, encoding: .utf8)
    }
}
