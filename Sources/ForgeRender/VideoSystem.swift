// Copyright © 2026 Luan Aiezza.

import AVFoundation
import CoreVideo
import ForgeCore
import ForgeScene
import Metal

/// Drives `videoPlayer`: one `AVPlayer` per entity, whose newest frame is copied into a Metal texture the renderer draws as a sprite.
public final class VideoSystem {
    private final class Playback {
        let player: AVPlayer
        let output: AVPlayerItemVideoOutput
        var url: URL
        var textureID: Int?
        var size = SIMD2<Float>.zero
        var ended = false
        var token: NSObjectProtocol?
        init(url: URL) {
            self.url = url
            output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                                                    kCVPixelBufferMetalCompatibilityKey as String: true])
            let item = AVPlayerItem(url: url)
            // `AVPlayerItem.add` is `@MainActor` in older SDKs (Xcode 16); the call is made on main either way.
            nonisolated(unsafe) let boxed = (item: item, output: output)
            if Thread.isMainThread {
                MainActor.assumeIsolated { boxed.item.add(boxed.output) }
            } else {
                DispatchQueue.main.sync { MainActor.assumeIsolated { boxed.item.add(boxed.output) } }
            }
            player = AVPlayer(playerItem: item)
        }
    }

    private var playbacks: [Entity: Playback] = [:]
    private var cache: CVMetalTextureCache?
    private let sprites: SpriteRenderer
    /// Resolves an asset reference to a file URL (the runtime points it at the assets folder); `nil` = not found.
    public var resolver: (AssetRef) -> URL? = { _ in nil }
    public private(set) var missing: Set<String> = []

    init(sprites: SpriteRenderer) {
        self.sprites = sprites
        CVMetalTextureCacheCreate(nil, nil, sprites.device, nil, &cache)
    }

    /// Texture id and size of the latest frame of `e`, if one has been decoded.
    func frame(of e: Entity) -> (id: Int, size: SIMD2<Float>)? {
        guard let p = playbacks[e], let id = p.textureID else { return nil }
        return (id, p.size)
    }

    public var activeCount: Int { playbacks.count }

    /// Starts, pauses, loops and stops players to match the components, and uploads new frames. Call once per frame.
    public func update(_ world: inout World) {
        var seen: Set<Entity> = []
        var work: [(Entity, VideoPlayer)] = []
        world.forEach(VideoPlayer.self) { e, v in work.append((e, v)) }
        for (e, var v) in work {
            guard !v.video.isNone, !UISystem.isHidden(e, world) else { continue }
            seen.insert(e)
            let original = v
            var playback = playbacks[e]
            if playback == nil || playback!.url != resolver(v.video) {
                guard let url = resolver(v.video) else { missing.insert(v.video.path); continue }
                playback.map(teardown)
                let p = Playback(url: url)
                p.token = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.player.currentItem, queue: nil) { [weak p] _ in p?.ended = true }
                playbacks[e] = p
                playback = p
                if v.autoplay { v.playing = true }
            }
            guard let p = playback else { continue }
            p.player.volume = v.volume
            if p.ended {
                p.ended = false
                if v.loop { p.player.seek(to: .zero); v.finished = false } else { v.finished = true; v.playing = false }
            }
            if v.playing, p.player.rate == 0, !v.finished { p.player.play() } else if !v.playing, p.player.rate != 0 { p.player.pause() }
            if v.playing, v.finished { v.finished = false; p.player.seek(to: .zero); p.player.play() }   // played again after finishing
            let t = p.player.currentTime()
            v.time = Float(max(t.seconds.isFinite ? t.seconds : 0, 0))
            let d = p.player.currentItem?.duration.seconds ?? 0
            v.duration = d.isFinite ? Float(d) : 0
            upload(p, at: t)
            if v != original { world.insert(v, to: e) }
        }
        for e in Array(playbacks.keys) where !seen.contains(e) { teardown(playbacks.removeValue(forKey: e)!) }
    }

    private func teardown(_ p: Playback) {
        p.player.pause()
        if let t = p.token { NotificationCenter.default.removeObserver(t) }
    }

    private func upload(_ p: Playback, at time: CMTime) {
        guard p.output.hasNewPixelBuffer(forItemTime: time), let buffer = p.output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil), let cache else { return }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        var cvTexture: CVMetalTexture?
        guard CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, w, h, 0, &cvTexture) == kCVReturnSuccess,
              let cvTexture, let source = CVMetalTextureGetTexture(cvTexture) else { return }
        // own texture: the cache texture is recycled, so copy it
        if p.textureID == nil || Int(p.size.x) != w || Int(p.size.y) != h {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
            d.usage = .shaderRead
            guard let t = sprites.device.makeTexture(descriptor: d) else { return }
            if let id = p.textureID { sprites.replaceTexture(id, with: t) } else { p.textureID = sprites.addTexture(t) }
            p.size = SIMD2(Float(w), Float(h))
        }
        guard let id = p.textureID, let queue = copyQueue ?? sprites.device.makeCommandQueue() else { return }
        copyQueue = queue
        let target = sprites.texture(id)
        // read back through the CPU-visible path is not needed: blit needs both private-compatible textures, so use a blit with a wait
        if let cb = queue.makeCommandBuffer(), let blit = cb.makeBlitCommandEncoder() {
            blit.copy(from: source, to: target)
            blit.endEncoding()
            cb.commit()
            cb.waitUntilCompleted()
        }
    }

    private var copyQueue: MTLCommandQueue?
}
