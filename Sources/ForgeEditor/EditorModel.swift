// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeEditorCore
import ForgeJSON
import ForgeMath
import ForgeRender
import ForgeScene
import Metal
import Observation

/// Bridge between the UI-free `EditorDocument` and SwiftUI: publishes changes and keeps the viewport game up to date.
@MainActor @Observable
final class EditorModel {
    let document: EditorDocument
    let runtime: GameRuntime
    /// Bumps on every command; views read `revision` to redraw.
    private(set) var revision = 0
    var snap: Float = 8
    var snapEnabled = true
    var errorMessage: String?
    var playing = false
    /// Whether the "Add Node" dialog is open.
    var showAddNode = false

    init(document: EditorDocument) throws {
        self.document = document
        guard let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
        runtime = try GameRuntime(device: device, assetsRoot: document.fileURL?.deletingLastPathComponent())
        document.onCommand = { [weak self] _ in MainActor.assumeIsolated { self?.changed() } }
        runtime.simulation.isPaused = true   // editing does not simulate: physics and timers run only under Play
        reloadRuntime()
    }

    /// While editing, the viewport world is re-instantiated on every change; no game state lives here.
    private func changed() {
        revision += 1
        if !playing { reloadRuntime() }
    }

    func reloadRuntime() {
        let diagnostics = runtime.load(document.scene)
        if let first = diagnostics.first(where: { $0.severity == .error }) { errorMessage = first.description }
    }

    func attempt(_ work: () throws -> Void) {
        do { try work(); errorMessage = nil } catch { errorMessage = "\(error)" }
    }

    // MARK: Menu actions

    /// Creates the template's node as a child of the selection (or at the root) and closes the dialog.
    func addNode(_ template: NodeTemplate) {
        attempt { _ = try document.addNode(template, parent: document.selection.first) }
        showAddNode = false
    }

    func newEntity() { attempt { _ = try document.addEntity(name: "Entity", parent: document.selection.first, components: [("transform", JSONObject())]) } }
    func deleteSelection() { attempt { try document.deleteSelection() } }
    func duplicateSelection() { attempt { _ = try document.duplicateSelection() } }
    func undo() { attempt { try document.undo() } }
    func redo() { attempt { try document.redo() } }
    func save() { attempt { try document.save() } }

    /// Viewport click: selects the front-most entity under the point.
    func pick(at p: CGPoint, viewport: CGSize, extend: Bool) {
        var world = runtime.simulation.world
        let hit = ScenePicker.topEntity(at: Vector2(Float(p.x), Float(p.y)), in: &world, viewport: Vector2(Float(viewport.width), Float(viewport.height)))
        guard let e = hit, let id = runtime.scenes.loaded.idByEntity[e] else { if !extend { document.select([]); revision += 1 }; return }
        document.select([id], extend: extend)
        revision += 1
    }

    /// Viewport drag: moves the selection by `translation` in screen pixels (the editor camera is at zoom 1).
    func drag(startWorld: [String: Vector2], translation: CGSize) {
        let d = Vector2(Float(translation.width), Float(translation.height))
        attempt { try document.moveSelection(toWorld: startWorld.mapValues { $0 + d }, snap: snapEnabled ? snap : nil) }
    }

    func worldPositions() -> [String: Vector2] {
        Dictionary(uniqueKeysWithValues: document.selectionRoots.map { ($0, document.worldMatrix(of: $0).origin) })
    }

    /// Play runs the game **in the same process** on a copy; on stop, the document is the source of truth again.
    func togglePlay() {
        playing.toggle()
        reloadRuntime()
        runtime.simulation.isPaused = !playing
    }
}
