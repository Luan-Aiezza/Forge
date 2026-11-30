// Copyright © 2026 Luan Aiezza.

#if os(macOS)
import AppKit
import SwiftUI
import QuartzCore

/// Alvo Objective-C do display link.
final class LinkTarget: NSObject {
    let handler: (CADisplayLink) -> Void
    init(_ handler: @escaping (CADisplayLink) -> Void) { self.handler = handler }
    @objc func tick(_ link: CADisplayLink) { handler(link) }
}

/// `NSView` com `CAMetalLayer` como backing layer, igual ao `GodotContentView` (makeBackingLayer).
@MainActor
public final class MetalHostView: NSView {
    public let metalLayer = CAMetalLayer()
    public let surface = SurfaceState()
    public private(set) var config: DisplayConfig = .mainEager
    public var renderer: FrameRenderer?
    public var onResize: (() -> Void)?
    public private(set) var setFrameSizeCalls = 0

    private var link: CADisplayLink?
    private var target: LinkTarget?
    private var thread: Thread?
    private var stopFlag = StopFlag()
    private var transactionActive = false
    private var pendingTransactionDraw = false
    /// Desenha no máximo uma vez por passada de layout, em vez de uma vez por `setFrameSize`.
    public var coalesceTransactionDraw = false

    public override func makeBackingLayer() -> CALayer { metalLayer }
    public override var wantsUpdateLayer: Bool { true }

    public override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        // O Godot usa DuringViewResize + TopLeft: o conteúdo antigo não é esticado enquanto se redesenha.
        layerContentsRedrawPolicy = .duringViewResize
        layerContentsPlacement = .topLeft
        metalLayer.contentsGravity = .topLeft
    }

    public required init?(coder: NSCoder) { fatalError("sem storyboard") }

    // MARK: - Resize

    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        setFrameSizeCalls += 1
        let pixels = convertToBacking(newSize)
        let width = max(1, Int(pixels.width.rounded())), height = max(1, Int(pixels.height.rounded()))
        let now = CACurrentMediaTime()
        surface.update(width: width, height: height, at: now)
        renderer?.log.addResize(ResizeEvent(time: now, width: width, height: height))
        guard renderer != nil else { return }
        if config.eagerDrawableSize { metalLayer.drawableSize = CGSize(width: width, height: height) }
        if config.transactionOnResize {
            metalLayer.presentsWithTransaction = true
            transactionActive = true
            if coalesceTransactionDraw {
                pendingTransactionDraw = true
                needsLayout = true     // desenha uma vez só, em layout(), antes do commit do Core Animation
            } else {
                drawNow(tick: now, transaction: true, fromDisplayLink: false)
            }
        }
        onResize?()
    }

    public override func layout() {
        super.layout()
        if pendingTransactionDraw {
            pendingTransactionDraw = false
            drawNow(tick: CACurrentMediaTime(), transaction: true, fromDisplayLink: false)
        }
    }

    // MARK: - Loop

    public func start(config: DisplayConfig, renderer: FrameRenderer, drawables: Int) {
        stop()
        self.config = config
        self.renderer = renderer
        renderer.configure(metalLayer, drawables: drawables)
        let pixels = convertToBacking(bounds.size)
        metalLayer.drawableSize = CGSize(width: max(1, pixels.width), height: max(1, pixels.height))
        surface.update(width: Int(metalLayer.drawableSize.width), height: Int(metalLayer.drawableSize.height),
                       at: 0)
        metalLayer.presentsWithTransaction = false
        transactionActive = false

        if config.rendersOnThread {
            startThread()
        } else {
            let target = LinkTarget { [weak self] link in
                MainActor.assumeIsolated { self?.mainTick(link) }
            }
            let link = displayLink(target: target, selector: #selector(LinkTarget.tick(_:)))
            link.add(to: .main, forMode: .common)   // .common: continua rodando durante o arraste (tracking)
            self.target = target
            self.link = link
        }
    }

    public func stop() {
        stopFlag.set()
        link?.invalidate()
        link = nil
        target = nil
        thread = nil
    }

    private func mainTick(_ link: CADisplayLink) {
        if !config.eagerDrawableSize {
            let p = surface.pixels
            let size = CGSize(width: p.width, height: p.height)
            if metalLayer.drawableSize != size { metalLayer.drawableSize = size }
        }
        drawNow(tick: link.timestamp, transaction: transactionActive && config.transactionOnResize)
        if transactionActive, CACurrentMediaTime() - surface.lastResize > 0.1 {
            metalLayer.presentsWithTransaction = false
            transactionActive = false
        }
    }

    private func drawNow(tick: Double, transaction: Bool, fromDisplayLink: Bool = true) {
        guard let renderer else { return }
        let p = surface.pixels
        renderer.render(
            layer: metalLayer, tick: tick, expected: (p.width, p.height), transaction: transaction,
            fromDisplayLink: fromDisplayLink)
    }

    private func startThread() {
        let flag = StopFlag()
        stopFlag = flag
        let layer = metalLayer
        let surface = surface
        let renderer = renderer
        let hybrid = config == .threadHybrid
        let target = LinkTarget { link in
            if hybrid, CACurrentMediaTime() - surface.lastResize < 0.1 {
                renderer?.log.addSkippedTick()    // durante o resize quem desenha é a main
                return
            }
            let p = surface.pixels
            renderer?.render(layer: layer, tick: link.timestamp, expected: (p.width, p.height), transaction: false)
        }
        self.target = target
        let link = displayLink(target: target, selector: #selector(LinkTarget.tick(_:)))
        self.link = link
        let thread = Thread {
            link.add(to: .current, forMode: .default)
            while !flag.isSet { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
        }
        thread.qualityOfService = .userInteractive
        thread.name = "forge.render"
        thread.start()
        self.thread = thread
        if hybrid { Task { @MainActor in self.watchHybridTransaction() } }
    }

    /// No modo híbrido a thread volta a apresentar sem transação quando o resize termina.
    private func watchHybridTransaction() {
        guard config == .threadHybrid else { return }
        Task { @MainActor [weak self] in
            while let self, self.config == .threadHybrid, self.renderer != nil, self.link != nil {
                try? await Task.sleep(for: .milliseconds(50))
                if self.transactionActive, CACurrentMediaTime() - self.surface.lastResize > 0.15 {
                    self.metalLayer.presentsWithTransaction = false
                    self.transactionActive = false
                }
            }
        }
    }
}

final class StopFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}

public struct MetalSurface: NSViewRepresentable {
    let host: MetalHostView
    public init(host: MetalHostView) { self.host = host }
    public func makeNSView(context: Context) -> MetalHostView { host }
    public func updateNSView(_ nsView: MetalHostView, context: Context) {}
}
#endif
