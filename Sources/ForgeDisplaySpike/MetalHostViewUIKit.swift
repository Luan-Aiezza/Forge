// Copyright © 2026 Luan Aiezza.

#if canImport(UIKit)
import UIKit
import QuartzCore

/// iOS/tvOS/visionOS path: compile-checked only (no device to measure ProMotion).
/// `layerClass` makes the view itself the `CAMetalLayer`; the display link runs on a dedicated thread.
@MainActor
public final class MetalHostView: UIView {
    public override class var layerClass: AnyClass { CAMetalLayer.self }
    public var metalLayer: CAMetalLayer { layer as! CAMetalLayer }   // swiftlint:disable:this force_cast
    public let surface = SurfaceState()
    public var renderer: FrameRenderer?

    private var link: CADisplayLink?
    private var thread: Thread?
    private let stopFlag = StopFlagUIKit()

    public override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.nativeScale ?? contentScaleFactor
        let width = max(1, Int((bounds.width * scale).rounded())), height = max(1, Int((bounds.height * scale).rounded()))
        surface.update(width: width, height: height, at: CACurrentMediaTime())
        metalLayer.drawableSize = CGSize(width: width, height: height)
    }

    /// `maxFPS` 120 requests ProMotion; requires `CADisableMinimumFrameDurationOnPhone = YES` in the iPhone Info.plist.
    public func start(renderer: FrameRenderer, drawables: Int, maxFPS: Float) {
        self.renderer = renderer
        renderer.configure(metalLayer, drawables: drawables)
        let layer = metalLayer, surface = surface
        let target = LinkTargetUIKit { link in
            let p = surface.pixels
            renderer.render(layer: layer, tick: link.timestamp, expected: (p.width, p.height), transaction: false)
        }
        let link = CADisplayLink(target: target, selector: #selector(LinkTargetUIKit.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: maxFPS, preferred: maxFPS)
        self.link = link
        let flag = stopFlag
        let thread = Thread {
            link.add(to: .current, forMode: .default)
            while !flag.isSet { RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        self.thread = thread
        _ = target
    }

    public func stop() {
        stopFlag.set()
        link?.invalidate()
    }
}

final class LinkTargetUIKit: NSObject {
    let handler: (CADisplayLink) -> Void
    init(_ handler: @escaping (CADisplayLink) -> Void) { self.handler = handler }
    @objc func tick(_ link: CADisplayLink) { handler(link) }
}

final class StopFlagUIKit: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func set() { lock.lock(); value = true; lock.unlock() }
}
#endif
