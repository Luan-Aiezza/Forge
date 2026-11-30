// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeEditorCore
import ForgeJSON
import ForgeMath
import ForgeRender
import ForgeScene
import Metal
import Observation

/// Ponte entre o `EditorDocument` (sem UI) e o SwiftUI: publica mudanças e mantém o jogo do viewport em dia.
@MainActor @Observable
final class EditorModel {
    let document: EditorDocument
    let runtime: GameRuntime
    /// Muda a cada comando: as views leem `revision` para redesenhar.
    private(set) var revision = 0
    var snap: Float = 8
    var snapEnabled = true
    var errorMessage: String?
    var playing = false
    /// Diálogo "Adicionar nó" aberto.
    var showAddNode = false

    init(document: EditorDocument) throws {
        self.document = document
        guard let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
        runtime = try GameRuntime(device: device, assetsRoot: document.fileURL?.deletingLastPathComponent())
        document.onCommand = { [weak self] _ in MainActor.assumeIsolated { self?.changed() } }
        reloadRuntime()
    }

    /// "Pausar e editar" (E.7): o mundo do viewport é reinstanciado a cada edição; o estado de jogo não existe aqui.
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

    // MARK: ações do menu

    /// Cria o nó do modelo como filho da seleção (ou na raiz) e fecha o diálogo.
    func addNode(_ template: NodeTemplate) {
        attempt { _ = try document.addNode(template, parent: document.selection.first) }
        showAddNode = false
    }

    func newEntity() { attempt { _ = try document.addEntity(name: "Entidade", parent: document.selection.first, components: [("transform", JSONObject())]) } }
    func deleteSelection() { attempt { try document.deleteSelection() } }
    func duplicateSelection() { attempt { _ = try document.duplicateSelection() } }
    func undo() { attempt { try document.undo() } }
    func redo() { attempt { try document.redo() } }
    func save() { attempt { try document.save() } }

    /// Clique no viewport: seleciona a entidade mais à frente sob o ponto (`entities(at:)`).
    func pick(at p: CGPoint, viewport: CGSize, extend: Bool) {
        var world = runtime.simulation.world
        let hit = ScenePicker.topEntity(at: Vector2(Float(p.x), Float(p.y)), in: &world, viewport: Vector2(Float(viewport.width), Float(viewport.height)))
        guard let e = hit, let id = runtime.scenes.loaded.idByEntity[e] else { if !extend { document.select([]); revision += 1 }; return }
        document.select([id], extend: extend)
        revision += 1
    }

    /// Arraste no viewport: move a seleção por `delta` em pixels de tela (zoom 1 na câmera do editor).
    func drag(startWorld: [String: Vector2], translation: CGSize) {
        let d = Vector2(Float(translation.width), Float(translation.height))
        attempt { try document.moveSelection(toWorld: startWorld.mapValues { $0 + d }, snap: snapEnabled ? snap : nil) }
    }

    func worldPositions() -> [String: Vector2] {
        Dictionary(uniqueKeysWithValues: document.selectionRoots.map { ($0, document.worldMatrix(of: $0).origin) })
    }

    /// Play (E.6): o jogo roda **no mesmo processo** sobre uma cópia; ao parar, o documento volta a ser a fonte.
    func togglePlay() {
        playing.toggle()
        reloadRuntime()
    }
}
