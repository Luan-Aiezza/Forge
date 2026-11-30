// Copyright © 2026 Luan Aiezza.

import AppKit
import ForgeEditorCore
import ForgeScene
import SwiftUI

struct EditorRoot: View {
    @State var model: EditorModel
    var body: some View {
        NavigationSplitView {
            HierarchyView(model: model).navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } detail: {
            HSplitView {
                VStack(spacing: 0) {
                    ViewportView(model: model)
                    if let e = model.errorMessage { Text(e).font(.caption).foregroundStyle(.red).padding(4).frame(maxWidth: .infinity, alignment: .leading) }
                }
                InspectorView(model: model).frame(minWidth: 260, idealWidth: 300)
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.document.canUndo).keyboardShortcut("z")
                Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.document.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
                Toggle("Snap", isOn: $model.snapEnabled)
                Button(model.playing ? "Stop" : "Play", systemImage: model.playing ? "stop.fill" : "play.fill") { model.togglePlay() }
                Button("Save", systemImage: "square.and.arrow.down") { model.save() }.keyboardShortcut("s")
            }
        }
        .sheet(isPresented: $model.showAddNode) { AddNodeView(model: model) }
        .navigationTitle((model.document.fileURL?.lastPathComponent ?? "Untitled") + (model.document.isDirty ? " •" : ""))
    }
}

struct EditorApp: App {
    @State private var model: EditorModel? = {
        let url = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
        do {
            let doc = try url.map { try EditorDocument.open($0) } ?? EditorDocument()
            let model = try EditorModel(document: doc)
            if let id = ProcessInfo.processInfo.environment["FORGE_EDITOR_SELECT"] { doc.select([id]) }   // for snapshots
            if ProcessInfo.processInfo.environment["FORGE_EDITOR_ADD_NODE"] != nil { model.showAddNode = true }
            return model
        } catch {
            FileHandle.standardError.write(Data("ForgeEditor: \(error)\n".utf8))
            return nil
        }
    }()

    var body: some Scene {
        WindowGroup {
            if let model { EditorRoot(model: model) } else { Text("Could not open the document.").padding() }
        }
    }
}

/// With `FORGE_EDITOR_SNAPSHOT=out.png`, the window content is written to a PNG a moment after launch and the app exits. It captures the
/// window's own views (no screen-recording permission needed), so the layout can be checked without a display capture.
@MainActor func scheduleSnapshot(to path: String) {
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
        // every window with content (the main one, then sheets such as "Add Node") -> `out.png`, `out-1.png`, ...
        let windows = NSApp.windows.filter { $0.contentView != nil && $0.isVisible }
        guard !windows.isEmpty else { exit(2) }
        for (i, window) in windows.enumerated() {
            let file = i == 0 ? path : path.replacingOccurrences(of: ".png", with: "-\(i).png")
            if let cg = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), [.boundsIgnoreFraming]), cg.width > 1 {
                try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
            }
        }
        exit(0)
    }
}

if let path = ProcessInfo.processInfo.environment["FORGE_EDITOR_SNAPSHOT"] { DispatchQueue.main.async { MainActor.assumeIsolated { scheduleSnapshot(to: path) } } }
NSApplication.shared.setActivationPolicy(.regular)
EditorApp.main()
