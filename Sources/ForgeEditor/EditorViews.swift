// Copyright © 2026 Luan Aiezza.

import ForgeEditorCore
import ForgeJSON
import ForgeRender
import ForgeScene
import SwiftUI

struct HierarchyView: View {
    @Bindable var model: EditorModel
    var body: some View {
        let _ = model.revision   // swiftlint:disable:this redundant_discardable_let
        List(selection: Binding(get: { Set(model.document.selection) }, set: { model.document.select(Array($0)); model.reloadRuntimeIfIdle() })) {
            ForEach(model.document.scene.children(of: nil), id: \.self) { id in node(id) }
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Add Node", systemImage: "plus") { model.showAddNode = true }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicateSelection() }.disabled(model.document.selection.isEmpty)
                Button("Delete", systemImage: "trash") { model.deleteSelection() }.disabled(model.document.selection.isEmpty)
            }
        }
    }

    private func node(_ id: String) -> AnyView {
        let kids = model.document.scene.children(of: id)
        let name = model.document.scene.entity(id)?.name ?? id
        let kind = model.document.nodeKind(of: id)
        let label = name   // the type shows in the icon and the tooltip
        // Drag and drop: drops INSIDE the row (`EditorDocument.drop` holds the rule and prevents cycles).
        let row = Label(label, systemImage: kind?.icon ?? "circle.dashed")
            .help(kind.map { "\($0.name) — \($0.godotName ?? $0.category)" } ?? "")
            .draggable(id)
            .dropDestination(for: String.self) { ids, _ in
                guard model.document.canDrop(ids, on: id, .inside) else { return false }
                model.attempt { try model.document.drop(ids, on: id, .inside) }
                return true
            }
        if kids.isEmpty { return AnyView(row.tag(id)) }
        return AnyView(DisclosureGroup { ForEach(kids, id: \.self) { node($0) } } label: { row }.tag(id))
    }
}

struct InspectorView: View {
    @Bindable var model: EditorModel
    var body: some View {
        let _ = model.revision   // swiftlint:disable:this redundant_discardable_let
        if let id = model.document.selection.first {
            Form {
                if let kind = model.document.nodeKind(of: id) {
                    HStack {
                        Label(kind.name, systemImage: kind.icon)
                        Spacer()
                        Menu("Change Type") {
                            ForEach(model.document.catalog.templates) { t in
                                Button(t.name, systemImage: t.icon) { model.attempt { _ = try model.document.applyTemplate(t, to: id) } }
                            }
                        }.fixedSize()
                    }
                }
                TextField("Name", text: Binding(get: { model.document.scene.entity(id)?.name ?? "" }, set: { n in model.attempt { try model.document.rename(id, to: n) } }))
                ForEach(model.document.inspector(for: id), id: \.component) { section in
                    Section(section.component) {
                        if section.isKnown {
                            ForEach(section.fields, id: \.name) { FieldRow(model: model, entity: id, component: section.component, field: $0) }
                        } else {
                            Text("Unknown component (read-only)").foregroundStyle(.secondary)
                            Text(String(decoding: JSONWriter.write(section.raw ?? .null), as: UTF8.self)).font(.caption.monospaced())
                        }
                    }
                }
                Menu("Add Component") {
                    ForEach(model.document.availableComponents(for: id), id: \.self) { name in Button(name) { model.attempt { try model.document.addComponent(id, name) } } }
                }
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Nothing selected", systemImage: "cursorarrow.click")
        }
    }
}

/// An inspector row generated from the field type; the editor knows no component in advance.
struct FieldRow: View {
    @Bindable var model: EditorModel
    let entity: String
    let component: String
    let field: InspectorField

    private func set(_ v: JSONValue) { model.attempt { try model.document.setField(entity, component: component, field: field.name, value: v) } }

    var body: some View {
        HStack {
            Text(field.name)
            Spacer()
            if field.readOnly { Text(display).foregroundStyle(.secondary) } else { editor }
            if field.isOverridden && !field.readOnly {
                Button { model.attempt { try model.document.resetField(entity, component: component, field: field.name) } } label: { Image(systemName: "arrow.uturn.backward") }
                    .buttonStyle(.borderless).help("Reset to default")
            }
        }
    }

    private var display: String { String(decoding: JSONWriter(policy: .hybridCount([], maxScalars: 4)).text(field.value).utf8, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var editor: some View {
        switch field.type {
        case .bool:
            Toggle("", isOn: Binding(get: { if case .bool(let b) = field.value { b } else { false } }, set: { set(.bool($0)) })).labelsHidden()
        case .enumeration:
            Picker("", selection: Binding(get: { if case .string(let s) = field.value { s } else { "" } }, set: { set(.string($0)) })) {
                ForEach(field.enumCases, id: \.self) { Text($0).tag($0) }
            }.labelsHidden().frame(maxWidth: 160)
        case .int, .float:
            TextField("", text: Binding(get: { numberText(field.value) }, set: { t in
                if field.type == .int, let i = Int64(t) { set(.int(i)) } else if let f = Float(t) { set(.float(f)) }
            })).multilineTextAlignment(.trailing).frame(maxWidth: 100)
        case .vec2, .color:
            HStack(spacing: 4) {
                ForEach(Array(field.subfields.enumerated()), id: \.offset) { i, sub in
                    TextField(sub, text: Binding(get: { partText(i) }, set: { t in
                        if let f = Float(t) { model.attempt { try model.document.setSubfield(entity, component: component, field: field.name, sub: sub, value: f) } }
                    })).multilineTextAlignment(.trailing).frame(maxWidth: 56)
                }
            }
        case .string:
            TextField("", text: Binding(get: { if case .string(let s) = field.value { s } else { "" } }, set: { set(.string($0)) })).multilineTextAlignment(.trailing)
        case .assetRef:
            TextField("path", text: Binding(get: { AssetRef(json: field.value)?.path ?? "" }, set: { set($0.isEmpty ? .null : AssetRef(path: $0).json) }))
        case .entityRef:
            TextField("entity id", text: Binding(get: { if case .string(let s) = field.value { s } else { "" } }, set: { set($0.isEmpty ? .null : .string($0)) }))
        }
    }

    private func numberText(_ v: JSONValue) -> String { if case .number(let n) = v { n.text } else { "" } }
    private func partText(_ i: Int) -> String { if case .array(let a) = field.value, i < a.count { numberText(a[i]) } else { "" } }
}

struct ViewportView: View {
    @Bindable var model: EditorModel
    @State private var dragStart: [String: SIMDValue] = [:]
    typealias SIMDValue = SIMD2<Float>

    var body: some View {
        GeometryReader { geo in
            ForgeView(runtime: model.runtime)
                .frame(width: geo.size.width, height: geo.size.height)   // a representable otherwise keeps its own small ideal size
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if dragStart.isEmpty {
                            model.pick(at: g.startLocation, viewport: geo.size, extend: NSEvent.modifierFlags.contains(.shift))
                            dragStart = model.worldPositions()
                        }
                        if g.translation != .zero { model.drag(startWorld: dragStart, translation: g.translation) }
                    }
                    .onEnded { _ in dragStart = [:] })
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension EditorModel {
    func reloadRuntimeIfIdle() { if !playing { reloadRuntime() } }
}

/// The "Add Node" dialog (like Godot's "Create New Node"): search, categories, description and create.
struct AddNodeView: View {
    @Bindable var model: EditorModel
    @State private var query = ""
    @State private var selected: String?

    private var catalog: NodeCatalog { model.document.catalog }

    var body: some View {
        VStack(spacing: 8) {
            TextField("Search nodes (name, Godot, tag)…", text: $query).textFieldStyle(.roundedBorder)
            HSplitView {
                List(selection: $selected) {
                    if query.isEmpty {
                        ForEach(catalog.categories, id: \.self) { category in
                            Section(category) { ForEach(catalog.templates(in: category)) { row($0) } }
                        }
                    } else {
                        ForEach(catalog.search(query)) { row($0) }
                    }
                }
                .listStyle(.inset)
                .frame(minWidth: 240, maxHeight: .infinity)
                detail.frame(minWidth: 220, maxHeight: .infinity).padding()
            }
            HStack {
                Spacer()
                Button("Cancel") { model.showAddNode = false }.keyboardShortcut(.cancelAction)
                Button("Create") { if let t = chosen { model.addNode(t) } }.keyboardShortcut(.defaultAction).disabled(chosen == nil)
            }
        }
        .padding()
        .frame(width: 720, height: 560)
        .onChange(of: query) { _, _ in selected = catalog.search(query).first?.id }
    }

    private var chosen: NodeTemplate? { selected.flatMap { catalog.template(id: $0) } }

    private func row(_ t: NodeTemplate) -> some View {
        Label { Text(t.name).lineLimit(1); if let g = t.godotName { Text(g).foregroundStyle(.secondary).font(.caption).lineLimit(1) } } icon: { Image(systemName: t.icon) }
            .tag(t.id)
            .onTapGesture(count: 2) { model.addNode(t) }
    }

    @ViewBuilder private var detail: some View {
        if let t = chosen {
            VStack(alignment: .leading, spacing: 8) {
                Label(t.name, systemImage: t.icon).font(.headline)
                if let g = t.godotName { Text("Godot equivalent: \(g)").font(.caption).foregroundStyle(.secondary) }
                Text(t.summary)
                let extra = t.children.isEmpty ? [] : ["+ \(t.children.count) child(ren)"]
                Text("Components: " + (t.components.map(\.0) + extra).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                Spacer()
            }.frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ContentUnavailableView("Choose a node", systemImage: "cursorarrow.click")
        }
    }
}
