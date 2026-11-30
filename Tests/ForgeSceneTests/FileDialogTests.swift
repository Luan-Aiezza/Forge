// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
@testable import ForgeScene

@Suite struct FileDialogTests {
    private func makeFolder() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("forge-fd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("sub/deeper"), withIntermediateDirectories: true)
        try Data().write(to: root.appendingPathComponent("a.png")); try Data().write(to: root.appendingPathComponent("b.txt"))
        try Data().write(to: root.appendingPathComponent(".hidden.png")); try Data().write(to: root.appendingPathComponent("sub/c.png"))
        return root
    }

    private func click(_ w: inout World, _ e: Entity, row: Int) {
        var l = w.get(ItemList.self, for: e)!; l.selected = row; l.activated = true
        w.insert(l, to: e)
        FileDialogSystem.update(&w)
    }

    @Test func listsFoldersFirstFiltersAndHidesHiddenFiles() throws {
        let root = try makeFolder(); defer { try? FileManager.default.removeItem(at: root) }
        var w = World()
        var d = FileDialog(); d.root = root.path; d.filter = "png"
        let e = w.spawn(Transform(), d, ItemList())
        FileDialogSystem.update(&w)
        #expect(w.get(ItemList.self, for: e)?.items == "sub/\na.png", "at the root there is no `..`, folders come first, `.hidden.png` and `b.txt` are out")
        var shown = try #require(w.get(FileDialog.self, for: e)); shown.showHidden = true; shown.filter = ""
        w.insert(shown, to: e)
        FileDialogSystem.update(&w)
        #expect(w.get(ItemList.self, for: e)?.items == "sub/\n.hidden.png\na.png\nb.txt")
    }

    @Test func clickingFoldersNavigatesAndFilesAreChosen() throws {
        let root = try makeFolder(); defer { try? FileManager.default.removeItem(at: root) }
        var w = World()
        var d = FileDialog(); d.root = root.path; d.filter = "png"
        let e = w.spawn(Transform(), d, ItemList())
        FileDialogSystem.update(&w)
        click(&w, e, row: 0)   // "sub/"
        #expect(w.get(ItemList.self, for: e)?.items == "..\ndeeper/\nc.png" && w.get(ItemList.self, for: e)?.selected == -1)
        click(&w, e, row: 2)   // c.png
        let f = try #require(w.get(FileDialog.self, for: e))
        #expect(f.chosen && URL(fileURLWithPath: f.selectedFile).resolvingSymlinksInPath().path == root.appendingPathComponent("sub/c.png").resolvingSymlinksInPath().path)
        click(&w, e, row: 0)   // ".."
        #expect(w.get(ItemList.self, for: e)?.items == "sub/\na.png" && w.get(FileDialog.self, for: e)?.chosen == false)
    }

    @Test func theRootCannotBeEscaped() throws {
        let root = try makeFolder(); defer { try? FileManager.default.removeItem(at: root) }
        var w = World()
        var d = FileDialog(); d.root = root.appendingPathComponent("sub").path; d.directory = "../.."
        let e = w.spawn(Transform(), d, ItemList())
        FileDialogSystem.update(&w)
        #expect(w.get(ItemList.self, for: e)?.items == "deeper/\nc.png", "`../..` falls back to the root instead of leaving it")
        var absolute = try #require(w.get(FileDialog.self, for: e)); absolute.directory = "/"
        w.insert(absolute, to: e)
        FileDialogSystem.update(&w)
        #expect(w.get(ItemList.self, for: e)?.items == "deeper/\nc.png")
    }

    @Test func withoutAPathNothingIsListed() {
        var w = World()
        let e = w.spawn(Transform(), FileDialog(), ItemList())
        FileDialogSystem.update(&w)
        #expect(w.get(ItemList.self, for: e)?.items.hasPrefix("Item 1") == true, "untouched default list")
    }
}
