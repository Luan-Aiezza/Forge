// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import QuartzCore
import ForgeTesting
import os

/// Estratégia de loop de exibição avaliada no S2. Duas dimensões: onde o quadro é desenhado
/// (main × thread de render) e como o resize é sincronizado com o Core Animation.
public enum DisplayConfig: String, CaseIterable, Sendable {
    /// Display link na main; `drawableSize` só é ajustado na hora de desenhar.
    case mainLazy
    /// Display link na main; `drawableSize` ajustado já em `setFrameSize`.
    case mainEager
    /// Como `mainEager`, mais um desenho síncrono em `setFrameSize` com `presentsWithTransaction`.
    case mainTransaction
    /// Display link numa thread dedicada; `drawableSize` ajustado em `setFrameSize`.
    case threadEager
    /// Thread dedicada, mas durante o resize a main desenha com transação e a thread se cala.
    case threadHybrid

    public var rendersOnThread: Bool { self == .threadEager || self == .threadHybrid }
    public var eagerDrawableSize: Bool { self != .mainLazy }
    public var transactionOnResize: Bool { self == .mainTransaction || self == .threadHybrid }
}

/// Tamanho em pixels e instante do último resize, lidos por qualquer thread.
public final class SurfaceState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<(w: Int, h: Int, lastResize: Double)>(initialState: (1, 1, 0))
    public init() {}
    public var pixels: (width: Int, height: Int) { lock.withLock { ($0.w, $0.h) } }
    public var lastResize: Double { lock.withLock { $0.lastResize } }
    public func update(width: Int, height: Int, at time: Double) {
        lock.withLock { $0 = (width, height, time) }
    }
}

/// Desenha um quadro de teste no `CAMetalLayer` e registra as métricas.
public final class FrameRenderer: @unchecked Sendable {
    public let context: OffscreenContext
    public let log: FrameLog
    private let quads: QuadRenderer
    private let scatter: [Quad]

    public init?(log: FrameLog) {
        guard let context = OffscreenContext(), let quads = try? QuadRenderer(context: context) else { return nil }
        self.context = context
        self.quads = quads
        self.log = log
        scatter = QuadScenes.scatter(count: 300, width: 4096, height: 4096, size: 24)
    }

    public func configure(_ layer: CAMetalLayer, drawables: Int) {
        layer.device = context.device
        layer.pixelFormat = .bgra8Unorm
        layer.framebufferOnly = true
        layer.maximumDrawableCount = drawables
        #if os(macOS)
        layer.displaySyncEnabled = true
        #endif
    }

    /// `transaction`: apresenta dentro da transação do Core Animation (só na main).
    public func render(
        layer: CAMetalLayer, tick: Double, expected: (width: Int, height: Int), transaction: Bool,
        fromDisplayLink: Bool = true
    ) {
        let start = CACurrentMediaTime()
        guard let drawable = layer.nextDrawable() else { return }
        let acquired = CACurrentMediaTime()
        let texture = drawable.texture

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0.08, green: 0.1, blue: 0.14, alpha: 1)
        guard let cmd = context.queue.makeCommandBuffer(),
              let encoder = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }

        // Barra que atravessa a janela em 2 s, para o olho notar falhas de ritmo, e uma faixa que acompanha a
        // borda direita (revela esticamento quando a textura não tem o tamanho da view).
        let width = Float(texture.width), height = Float(texture.height)
        let phase = Float(tick.truncatingRemainder(dividingBy: 2) / 2)
        var scene = scatter
        scene.append(Quad(x: phase * width, y: 0, width: 12, height: height, color: [1, 0.9, 0.2, 1]))
        scene.append(Quad(x: width - 20, y: 0, width: 20, height: height, color: [0.9, 0.2, 0.3, 1]))
        quads.encode(scene, viewport: (texture.width, texture.height), into: encoder)
        encoder.endEncoding()
        let encoded = CACurrentMediaTime()

        let index = log.append(FrameRecord(
            tick: tick, callbackStart: start, acquireMs: (acquired - start) * 1000,
            encodeMs: (encoded - acquired) * 1000, textureWidth: texture.width, textureHeight: texture.height,
            expectedWidth: expected.width, expectedHeight: expected.height, onMainThread: Thread.isMainThread, fromDisplayLink: fromDisplayLink))
        let log = self.log
        drawable.addPresentedHandler { drawable in
            log.setPresented(index, time: drawable.presentedTime, gpuMs: 0)
        }
        cmd.addCompletedHandler { cmd in
            let gpu = (cmd.gpuEndTime - cmd.gpuStartTime) * 1000
            log.setGPU(index, gpuMs: gpu)
        }
        if transaction {
            cmd.commit()
            cmd.waitUntilScheduled()
            drawable.present()
        } else {
            cmd.present(drawable)
            cmd.commit()
        }
    }
}

/// Ocupa a thread atual por `milliseconds` (simula código de jogo pesado na main).
public func busyWait(milliseconds: Double) {
    let end = CACurrentMediaTime() + milliseconds / 1000
    while CACurrentMediaTime() < end {}
}
