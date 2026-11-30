// Copyright © 2026 Luan Aiezza.

import AVFoundation
import Foundation
import Metal
import Testing
import ForgeCore
import ForgeScene
import ForgeTesting
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"), .serialized)
struct VideoTests {
    /// A one-second 64x64 clip of solid red frames, written with AVAssetWriter.
    private func makeVideo() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("forge-video-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        for i in 0..<30 {
            var buffer: CVPixelBuffer?
            CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
            let b = try #require(buffer)
            CVPixelBufferLockBaseAddress(b, [])
            let base = CVPixelBufferGetBaseAddress(b)!.assumingMemoryBound(to: UInt8.self), stride = CVPixelBufferGetBytesPerRow(b)
            for y in 0..<64 { for x in 0..<64 { let o = y * stride + x * 4; base[o] = 0; base[o + 1] = 0; base[o + 2] = 255; base[o + 3] = 255 } }   // BGRA: red
            CVPixelBufferUnlockBaseAddress(b, [])
            while !input.isReadyForMoreMediaData { try await Task.sleep(nanoseconds: 5_000_000) }
            adaptor.append(b, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        try #require(writer.status == .completed, "writer: \(String(describing: writer.error))")
        return url
    }

    @Test func aPlayingVideoBecomesASpriteWithItsFrames() async throws {
        let url = try await makeVideo()
        defer { try? FileManager.default.removeItem(at: url) }
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        r.video.resolver = { $0.path == "clip.mov" ? url : nil }
        var w = World()
        var v = VideoPlayer(); v.video = AssetRef(path: "clip.mov"); v.autoplay = true
        let e = w.spawn(Transform(position: SIMD2(32, 32)), v)
        var red = false
        for _ in 0..<200 where !red {   // decoding is asynchronous: poll for up to ~4 s
            var frame = w
            let img = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &frame, viewport: (64, 64), into: $0) }.image!
            w = frame
            red = img[32, 32].r > 200 && img[32, 32].g < 60 && img[32, 32].b < 60
            if !red { try await Task.sleep(nanoseconds: 20_000_000) }
        }
        #expect(red, "a decoded red frame reaches the screen")
        for _ in 0..<25 {   // let the asset finish loading so the duration is known
            var frame = w
            _ = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &frame, viewport: (64, 64), into: $0) }
            w = frame
            if (w.get(VideoPlayer.self, for: e)?.duration ?? 0) > 0 { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        let state = try #require(w.get(VideoPlayer.self, for: e))
        #expect(state.playing && state.duration > 0.9 && state.duration < 1.2, "duration \(state.duration)")
        #expect(r.video.activeCount == 1)
        // removing the entity stops the player
        w.destroy(e)
        var gone = w
        _ = try ctx.render(width: 64, height: 64) { _ = r.encode(world: &gone, viewport: (64, 64), into: $0) }
        #expect(r.video.activeCount == 0)
    }

    @Test func missingFilesAreReportedNotFatal() async throws {
        let ctx = try #require(OffscreenContext())
        let r = try SceneRenderer(device: ctx.device)
        var w = World()
        var v = VideoPlayer(); v.video = AssetRef(path: "nope.mov")
        _ = w.spawn(Transform(), v)
        _ = try ctx.render(width: 16, height: 16) { _ = r.encode(world: &w, viewport: (16, 16), into: $0) }
        #expect(r.video.missing == ["nope.mov"] && r.video.activeCount == 0)
    }
}
