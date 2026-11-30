// Copyright © 2026 Luan Aiezza.

import Foundation
import Metal
import QuartzCore
import ForgeTesting
import os

/// Display loop strategy. Two dimensions: where the frame is drawn
/// (main vs render thread) and how resize is synchronized with Core Animation.
public enum DisplayConfig: String, CaseIterable, Sendable {
    /// Display link on the main thread; `drawableSize` is only adjusted when drawing.
    case mainLazy
    /// Display link on the main thread; `drawableSize` adjusted in `setFrameSize`.
    case mainEager
    /// Like `mainEager`, plus a synchronous draw in `setFrameSize` with `presentsWithTransaction`.
    case mainTransaction
    /// Display link on a dedicated thread; `drawableSize` adjusted in `setFrameSize`.
    case threadEager
    /// Dedicated thread, but during resize the main thread draws with a transaction and the thread stays silent.
    case threadHybrid

    public var rendersOnThread: Bool { self == .threadEager || self == .threadHybrid }
    public var eagerDrawableSize: Bool { self != .mainLazy }
    public var transactionOnResize: Bool { self == .mainTransaction || self == .threadHybrid }
}

/// Size in pixels and time of the last resize, readable from any thread.
public final class SurfaceState: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock<(w: Int, h: Int, lastResize: Double)>(initialState: (1, 1, 0))
    public init() {}
    public var pixels: (width: Int, height: Int) { lock.withLock { ($0.w, $0.h) } }
    public var lastResize: Double { lock.withLock { $0.lastResize } }
    public func update(width: Int, height: Int, at time: Double) {
        lock.withLock { $0 = (width, height, time) }
    }
}

/// Draws a test frame into the `CAMetalLayer` and records the metrics.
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

    /// `transaction`: presents inside the Core Animation transaction (main thread only).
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

        // A bar that crosses the window in 2 s so the eye notices pacing glitches, and a strip that follows the
        // right edge (reveals stretching when the texture does not match the view size).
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

/// Busy-waits the current thread for `milliseconds` (simulates heavy game code on main).
public func busyWait(milliseconds: Double) {
    let end = CACurrentMediaTime() + milliseconds / 1000
    while CACurrentMediaTime() < end {}
}
