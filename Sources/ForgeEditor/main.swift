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
                Button("Desfazer", systemImage: "arrow.uturn.backward") { model.undo() }.disabled(!model.document.canUndo).keyboardShortcut("z")
                Button("Refazer", systemImage: "arrow.uturn.forward") { model.redo() }.disabled(!model.document.canRedo).keyboardShortcut("z", modifiers: [.command, .shift])
                Toggle("Snap", isOn: $model.snapEnabled)
                Button(model.playing ? "Parar" : "Play", systemImage: model.playing ? "stop.fill" : "play.fill") { model.togglePlay() }
                Button("Salvar", systemImage: "square.and.arrow.down") { model.save() }.keyboardShortcut("s")
            }
        }
        .sheet(isPresented: $model.showAddNode) { AddNodeView(model: model) }
        .navigationTitle((model.document.fileURL?.lastPathComponent ?? "Sem título") + (model.document.isDirty ? " •" : ""))
    }
}

struct EditorApp: App {
    @State private var model: EditorModel? = {
        let url = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
        do {
            let doc = try url.map { try EditorDocument.open($0) } ?? EditorDocument()
            return try EditorModel(document: doc)
        } catch {
            FileHandle.standardError.write(Data("ForgeEditor: \(error)\n".utf8))
            return nil
        }
    }()

    var body: some Scene {
        WindowGroup {
            if let model { EditorRoot(model: model) } else { Text("Não foi possível abrir o documento.").padding() }
        }
    }
}

NSApplication.shared.setActivationPolicy(.regular)
EditorApp.main()
