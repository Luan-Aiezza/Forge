// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore

/// A file browser (`FileDialog`) drawn with the `itemList` on the same entity: it lists `directory`, folders first, with `..` to go up. Clicking
/// a folder (or `..`) enters it; clicking a file sets `selectedFile` and `chosen` for one step. Without a real path nothing is listed.
@Component("fileDialog")
public struct FileDialog: Equatable {
    /// Folder being shown (absolute, or relative to `root`).
    public var directory: String = ""
    /// If set, the dialog cannot leave this folder.
    public var root: String = ""
    /// Comma-separated extensions to show (`png,json`); empty shows every file.
    public var filter: String = ""
    public var showHidden = false
    @Prop(usage: .readOnly) public var selectedFile: String = ""
    /// A file was picked in this step.
    @Prop(usage: .readOnly) public var chosen = false
    public init() {}
}

public enum FileDialogSystem {
    struct Entry: Equatable { var name: String; var isDirectory: Bool; var isParent = false }

    static func resolve(_ dialog: FileDialog) -> URL? {
        guard !dialog.directory.isEmpty || !dialog.root.isEmpty else { return nil }
        let base: URL
        if dialog.root.isEmpty { base = URL(fileURLWithPath: dialog.directory) } else {
            let root = URL(fileURLWithPath: dialog.root).standardizedFileURL
            base = dialog.directory.hasPrefix("/") ? URL(fileURLWithPath: dialog.directory) : root.appendingPathComponent(dialog.directory)
            // stays inside the root (symlinks are resolved before comparing)
            let resolved = base.standardizedFileURL.resolvingSymlinksInPath().path, rootPath = root.resolvingSymlinksInPath().path
            guard resolved == rootPath || resolved.hasPrefix(rootPath + "/") else { return root }
        }
        return base.standardizedFileURL
    }

    /// `..` (unless at the root), folders, then files, each sorted by name.
    static func entries(_ dialog: FileDialog, in url: URL) -> [Entry] {
        let extensions = Set(dialog.filter.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })
        let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        var dirs: [Entry] = [], files: [Entry] = []
        for name in names.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            if !dialog.showHidden && name.hasPrefix(".") { continue }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.appendingPathComponent(name).path, isDirectory: &isDir) else { continue }
            if isDir.boolValue { dirs.append(Entry(name: name, isDirectory: true)) } else if extensions.isEmpty
                || extensions.contains(URL(fileURLWithPath: name).pathExtension.lowercased()) { files.append(Entry(name: name, isDirectory: false)) }
        }
        var parent: [Entry] = []
        let atRoot = !dialog.root.isEmpty && url.resolvingSymlinksInPath().path == URL(fileURLWithPath: dialog.root).standardizedFileURL.resolvingSymlinksInPath().path
        if !atRoot && url.path != "/" { parent = [Entry(name: "..", isDirectory: true, isParent: true)] }
        return parent + dirs + files
    }

    /// Refreshes the list and handles clicks. Call every step after `UISystem.updateLists`.
    public static func update(_ world: inout World) {
        var dialogs: [(Entity, FileDialog)] = []
        world.forEach(FileDialog.self) { e, d in dialogs.append((e, d)) }
        for (e, var d) in dialogs {
            guard var list = world.get(ItemList.self, for: e), let url = resolve(d) else { continue }
            let before = (d, list)
            d.chosen = false
            var entries = entries(d, in: url)
            if list.activated, list.selected >= 0, list.selected < entries.count {
                let entry = entries[list.selected]
                if entry.isParent { d.directory = url.deletingLastPathComponent().path } else if entry.isDirectory { d.directory = url.appendingPathComponent(entry.name).path } else {
                    d.selectedFile = url.appendingPathComponent(entry.name).path
                    d.chosen = true
                }
                if entry.isDirectory {
                    list.selected = -1; list.scrollRow = 0
                    if let next = resolve(d) { entries = Self.entries(d, in: next) }
                }
            }
            list.tree = false
            list.items = entries.map { $0.isParent ? ".." : ($0.isDirectory ? $0.name + "/" : $0.name) }.joined(separator: "\n")
            if (d, list) != before { world.insert(d, to: e); world.insert(list, to: e) }
        }
    }
}
