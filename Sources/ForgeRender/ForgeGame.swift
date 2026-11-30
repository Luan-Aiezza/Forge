// Copyright © 2026 Luan Aiezza.

#if canImport(SwiftUI) && canImport(QuartzCore)
import Foundation
import ForgeCore
import ForgeScene
import Metal
import SwiftUI

/// Sistema escrito como função: `ForgeGame(scene: "Level1") { world, dt in … }`.
public struct ClosureSystem: System {
    let body: (inout World, Double) -> Void
    public init(_ body: @escaping (inout World, Double) -> Void) { self.body = body }
    public mutating func update(_ world: inout World, _ context: inout SystemContext) { body(&world, context.dt) }
}

/// "Hello sprite" em poucas linhas (3.3):
///
/// ```swift
/// @main struct Hello: App {
///     var body: some Scene { WindowGroup { ForgeGame(scene: "Level1") } }
/// }
/// ```
///
/// Procura `Level1.forge.json` (e `forge.project.json`, se existir) nos recursos do `bundle`; os assets saem da mesma pasta.
public struct ForgeGame: View {
    @State private var model: Model

    /// `update` roda a cada quadro de render (com o `dt` já escalado); `fixedUpdate`, a cada passo fixo.
    public init(scene: String, bundle: Bundle = .main, update: ((inout World, Double) -> Void)? = nil, fixedUpdate: ((inout World, Double) -> Void)? = nil) {
        _model = State(initialValue: Model(scene: scene, bundle: bundle, update: update, fixedUpdate: fixedUpdate))
    }

    public var body: some View {
        if let runtime = model.runtime {
            ForgeView(runtime: runtime)
        } else {
            Text(model.error ?? "Não foi possível iniciar o jogo.").padding()
        }
    }

    @MainActor final class Model {
        var runtime: GameRuntime?
        var error: String?

        init(scene: String, bundle: Bundle, update: ((inout World, Double) -> Void)?, fixedUpdate: ((inout World, Double) -> Void)?) {
            do {
                guard let device = MTLCreateSystemDefaultDevice() else { throw CocoaError(.featureUnsupported) }
                guard let url = bundle.url(forResource: scene, withExtension: "forge.json") else { throw CocoaError(.fileNoSuchFile) }
                let rt = try GameRuntime(device: device, assetsRoot: url.deletingLastPathComponent())
                if let project = ProjectSettings.find(from: url.deletingLastPathComponent()) { try rt.loadProject(at: project) }
                let diagnostics = rt.load(try SceneFile.read(contentsOf: url))
                if let e = diagnostics.first(where: { $0.severity == .error }) { error = e.description }
                if let update { rt.simulation.updateSchedule.add(ClosureSystem(update)) }
                if let fixedUpdate { rt.simulation.fixedSchedule.add(ClosureSystem(fixedUpdate)) }
                runtime = rt
            } catch {
                self.error = "ForgeGame(\(scene)): \(error)"
            }
        }
    }
}
#endif
