// Copyright © 2026 Luan Aiezza.

#if canImport(SwiftUI) && canImport(QuartzCore)
import Foundation
import ForgeCore
import ForgeInput
import Metal
import QuartzCore
import SwiftUI

#if os(macOS)
import AppKit
public typealias PlatformView = NSView
#else
import UIKit
public typealias PlatformView = UIView
#endif

/// Superfície de desenho do jogo (3.3): uma `CAMetalLayer` desenhada por uma **thread dedicada** com display
/// link (decisão do S2: a main nunca roda o jogo; main travada não derruba quadros). A entrada chega por
/// `GameRuntime.enqueue`. **Pendente de verificação interativa** (resize ao vivo, ProMotion, latência).
public final class ForgeMetalView: PlatformView {
    nonisolated(unsafe) public let runtime: GameRuntime
    nonisolated(unsafe) public var clearColor = MTLClearColor(red: 0.08, green: 0.08, blue: 0.1, alpha: 1)
    nonisolated(unsafe) private let queue: MTLCommandQueue
    private var thread: Thread?
    nonisolated(unsafe) private var lastTimestamp: CFTimeInterval = 0
    nonisolated(unsafe) private var drawLayer: CAMetalLayer?

    public var metalLayer: CAMetalLayer { layer as! CAMetalLayer }   // swiftlint:disable:this force_cast

    public init(runtime: GameRuntime) {
        self.runtime = runtime
        queue = runtime.renderer.sprites.device.makeCommandQueue()!
        super.init(frame: .zero)
        #if os(macOS)
        wantsLayer = true
        #endif
        metalLayer.device = runtime.renderer.sprites.device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.framebufferOnly = true
    }

    public required init?(coder: NSCoder) { fatalError("sem storyboard") }

    #if os(macOS)
    public override func makeBackingLayer() -> CALayer { CAMetalLayer() }
    public override func layout() { super.layout(); updateSize() }
    public override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); if window == nil { stop() } else { start() } }
    public override var acceptsFirstResponder: Bool { true }
    #else
    public override static var layerClass: AnyClass { CAMetalLayer.self }
    public override func layoutSubviews() { super.layoutSubviews(); updateSize() }
    public override func didMoveToWindow() { super.didMoveToWindow(); if window == nil { stop() } else { start() } }
    #endif

    /// Subview transparente que recebe teclado, ponteiro e texto e os enfileira em `runtime.inputBuffer` (S5).
    private func installInputHost() {
        guard !subviews.contains(where: { $0 is InputHostView }) else { return }
        #if os(macOS)
        let host = InputHostView(buffer: runtime.inputBuffer, frame: bounds)
        host.autoresizingMask = [.width, .height]
        addSubview(host)
        window?.makeFirstResponder(host)
        #else
        let host = InputHostView(buffer: runtime.inputBuffer)
        host.frame = bounds
        host.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(host)
        host.becomeFirstResponder()
        #endif
    }

    private func updateSize() {
        #if os(macOS)
        let scale = window?.backingScaleFactor ?? 1
        #elseif os(visionOS)
        let scale = max(traitCollection.displayScale, 1)   // visionOS não tem `UIScreen`
        #else
        let scale = window?.screen.scale ?? 1
        #endif
        let w = max(1, Int(bounds.width * scale)), h = max(1, Int(bounds.height * scale))
        metalLayer.contentsScale = scale
        runtime.pointScale = Float(scale)
        metalLayer.drawableSize = CGSize(width: w, height: h)
    }

    // MARK: loop

    private final class Target: NSObject, @unchecked Sendable {
        weak var view: ForgeMetalView?
        var link: CADisplayLink?
        @objc func fire(_ link: CADisplayLink) { let t = link.targetTimestamp; view?.frame(timestamp: t) }
    }

    /// Chamado na main (o `displayLink` do `NSView` é da main); o link é agendado no run loop da thread de render.
    private func start() {
        installInputHost()
        guard thread == nil else { return }
        drawLayer = metalLayer
        updateSize()
        let target = Target(); target.view = self
        #if os(macOS)
        target.link = displayLink(target: target, selector: #selector(Target.fire(_:)))
        #else
        target.link = CADisplayLink(target: target, selector: #selector(Target.fire(_:)))
        #endif
        let t = Thread {
            target.link?.add(to: .current, forMode: .common)
            while !Thread.current.isCancelled { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1)) }
            target.link?.invalidate()
            target.link = nil
        }
        t.name = "forge.render"
        t.qualityOfService = .userInteractive
        thread = t
        lastTimestamp = 0
        t.start()
    }

    private func stop() { thread?.cancel(); thread = nil }

    /// Roda na thread de render (nunca na main).
    nonisolated private func frame(timestamp: CFTimeInterval) {
        let delta = lastTimestamp == 0 ? 1.0 / 60 : min(timestamp - lastTimestamp, 0.25)   // limita quadros muito longos
        lastTimestamp = timestamp
        runtime.tick(realDelta: delta)
        guard let drawable = drawLayer?.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = clearColor
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        runtime.encode(viewport: (drawable.texture.width, drawable.texture.height), into: encoder)
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    deinit { stop() }
}

#if os(macOS)
/// `ForgeView(runtime:)` em SwiftUI.
public struct ForgeView: NSViewRepresentable {
    public let runtime: GameRuntime
    public init(runtime: GameRuntime) { self.runtime = runtime }
    public func makeNSView(context: Context) -> ForgeMetalView { ForgeMetalView(runtime: runtime) }
    public func updateNSView(_ view: ForgeMetalView, context: Context) {}
}
#else
public struct ForgeView: UIViewRepresentable {
    public let runtime: GameRuntime
    public init(runtime: GameRuntime) { self.runtime = runtime }
    public func makeUIView(context: Context) -> ForgeMetalView { ForgeMetalView(runtime: runtime) }
    public func updateUIView(_ view: ForgeMetalView, context: Context) {}
}
#endif
#endif

#if canImport(SwiftUI)
/// `ForgeView` com uma camada de SwiftUI por cima (3.13): HUD, menus. O SwiftUI trata o próprio hit-test (onde há um
/// controle, o toque é dele; fora, vai para o jogo — o `mouse_filter` do Godot sem sistema `Control`), e o teclado
/// só chega ao jogo enquanto nenhum campo de texto do SwiftUI tem o foco.
public struct ForgeStage<Overlay: View>: View {
    public let runtime: GameRuntime
    private let overlay: Overlay
    public init(runtime: GameRuntime, @ViewBuilder overlay: () -> Overlay) { self.runtime = runtime; self.overlay = overlay() }
    public var body: some View {
        ZStack {
            ForgeView(runtime: runtime)
            overlay
        }
    }
}
#endif
