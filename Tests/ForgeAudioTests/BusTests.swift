// Copyright © 2026 Luan Aiezza.

import AVFoundation
import Testing
@testable import ForgeAudio

nonisolated(unsafe) private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false)!

/// Offline engine (no sound card), 512-frame blocks.
private final class Offline {
    let engine = AVAudioEngine()
    let mixer = ForgeMixer()
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    init() throws {
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        engine.attach(mixer.node)
        engine.connect(mixer.node, to: engine.mainMixerNode, format: format)
        try engine.start()
    }
    /// Renders one block and returns a frame (L, R); test sounds are constant.
    func block() throws -> (l: Float, r: Float) {
        _ = try engine.renderOffline(512, to: buffer)
        return (buffer.floatChannelData![0][5], buffer.floatChannelData![1][5])
    }
    func peak() throws -> Float { let b = try block(); return max(abs(b.l), abs(b.r)) }
}

private let c = Float(cos(Double.pi / 4))   // equal-power center pan
private func constant(_ v: Float, frames: Int = 48000) -> Sound { Sound(samples: [Float](repeating: v, count: frames)) }

@Suite(.serialized) struct BusTests {
    @Test func mainBusVolumeAndMute() throws {
        let o = try Offline()
        o.mixer.play(constant(1))
        #expect(abs(try o.block().l - c) < 1e-4)
        o.mixer.setVolume(0.5, bus: "Master")
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.5) < 1e-4)
        o.mixer.setMuted(true, bus: "Master")
        _ = try o.block()
        #expect(try o.peak() == 0)
    }

    @Test func namedBusesSendToTheirTargetAndMultiply() throws {
        let o = try Offline()
        let sfx = try #require(o.mixer.addBus("SFX", volume: 0.5))
        let ui = try #require(o.mixer.addBus("UI", send: "SFX", volume: 0.5))
        #expect(sfx == 1 && ui == 2 && o.mixer.addBus("SFX") == 1, "creating again returns the existing bus")
        o.mixer.play(constant(1), bus: "UI")
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.25) < 1e-4, "UI 0.5 x SFX 0.5 x Master 1")
        o.mixer.setMuted(true, bus: "SFX")
        _ = try o.block()
        #expect(try o.peak() == 0, "muting the target bus silences whatever sends to it")
        o.mixer.setMuted(false, bus: "SFX")
        o.mixer.play(constant(1), bus: "Master")
        _ = try o.block()
        #expect(abs(try o.block().l - c * 1.25) < 1e-4, "Master receives the SFX bus (0.25) and the direct voice (1)")
    }

    @Test func busValidation() throws {
        let m = ForgeMixer()
        #expect(m.addBus("X", send: "Missing") == nil)
        for i in 1..<ForgeMixer.maxBuses { #expect(m.addBus("b\(i)") == i) }
        #expect(m.addBus("extra") == nil, "limit of \(ForgeMixer.maxBuses) buses")
        #expect(m.busIndex("b3") == 3 && m.busIndex("zzz") == nil)
    }

    @Test func maxPolyphonyCutsTheOldestVoiceOfThatSource() throws {
        let o = try Offline()
        o.mixer.play(constant(1), source: 7, maxPolyphony: 2, gain: 1)
        o.mixer.play(constant(0.5), source: 7, maxPolyphony: 2, gain: 1)
        o.mixer.play(constant(0.25), source: 7, maxPolyphony: 2, gain: 1)   // cuts the 1.0 voice
        o.mixer.play(constant(0.125), source: 9, maxPolyphony: 1, gain: 1)  // another source: no interference
        _ = try o.block()
        #expect(abs(try o.block().l - c * (0.5 + 0.25 + 0.125)) < 1e-4)
    }

    @Test func pauseSilencesPausableVoicesOnly() throws {
        let o = try Offline()
        let finite = Sound(samples: [Float](repeating: 1, count: 512 * 4))
        o.mixer.play(finite, gain: 0.5)                       // pausable
        o.mixer.play(constant(0.25), pausable: false)         // menu music: keeps playing
        _ = try o.block()
        o.mixer.setPaused(true)
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.25) < 1e-4, "only the non-pausable voice sounds")
        for _ in 0..<10 { _ = try o.block() }                 // the paused voice does not consume samples
        o.mixer.setPaused(false)
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.75) < 1e-4, "resumed where it stopped")
    }

    @Test func sampleAccurateDelayAcrossBlocksAndLoop() throws {
        let o = try Offline()
        o.mixer.play(constant(1, frames: 100), pan: -1, loop: true, delayFrames: 700)
        _ = try o.block()                                     // frames 0-511: silence
        _ = try o.engine.renderOffline(512, to: o.buffer)     // 512-1023: starts at 700
        let ch = o.buffer.floatChannelData![0]
        #expect(ch[187] == 0 && abs(ch[188] - 1) < 1e-5 && ch[1023 - 512] != 0, "starts at frame 700 and loops")
    }
}

@Suite(.serialized) struct SpatialAudioTests {
    @Test func gainFallsWithDistanceAndPanFollowsTheSide() {
        let near = AudioSystem.spatialGainPan(volume: 1, source: SIMD2(0, 0), listener: SIMD2(0, 0), maxDistance: 1000)
        let mid = AudioSystem.spatialGainPan(volume: 1, source: SIMD2(500, 0), listener: SIMD2(0, 0), maxDistance: 1000)
        let far = AudioSystem.spatialGainPan(volume: 1, source: SIMD2(1500, 0), listener: SIMD2(0, 0), maxDistance: 1000)
        #expect(near.gain == 1 && near.pan == 0 && mid.gain == 0.25 && mid.pan == 1 && far.gain == 0)
        #expect(AudioSystem.spatialGainPan(volume: 1, source: SIMD2(-100, 0), listener: SIMD2(0, 0), maxDistance: 1000).pan < 0)
        #expect(AudioSystem.spatialGainPan(volume: 0.5, source: SIMD2(0, 0), listener: SIMD2(0, 0), maxDistance: 1000).gain == 0.5)
    }

    @Test func setVoiceMovesAPlayingSoundBetweenSpeakers() throws {
        let o = try Offline()
        let id = o.mixer.play(constant(1))
        _ = try o.block()
        o.mixer.setVoice(id, gain: 1, pan: 1)
        _ = try o.block()
        let b = try o.block()
        #expect(b.l < 0.01 && b.r > 0.9, "all on the right: \(b)")
        o.mixer.setVoice(id, gain: 0.5, pan: -1)
        _ = try o.block()
        let c2 = try o.block()
        #expect(c2.r < 0.01 && abs(c2.l - 0.5) < 0.01, "half on the left: \(c2)")
    }
}
