// Copyright © 2026 Luan Aiezza.

import AVFoundation
import Testing
@testable import ForgeAudio

private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false)!

/// Motor offline (sem placa de som), blocos de 512 quadros.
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
    /// Renderiza um bloco e devolve o primeiro quadro (L, R) — os sons dos testes são constantes.
    func block() throws -> (l: Float, r: Float) {
        _ = try engine.renderOffline(512, to: buffer)
        return (buffer.floatChannelData![0][5], buffer.floatChannelData![1][5])
    }
    func peak() throws -> Float { let b = try block(); return max(abs(b.l), abs(b.r)) }
}

private let c = Float(cos(Double.pi / 4))   // pan central de igual potência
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
        #expect(sfx == 1 && ui == 2 && o.mixer.addBus("SFX") == 1, "criar de novo devolve o existente")
        o.mixer.play(constant(1), bus: "UI")
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.25) < 1e-4, "UI 0,5 × SFX 0,5 × Master 1")
        o.mixer.setMuted(true, bus: "SFX")
        _ = try o.block()
        #expect(try o.peak() == 0, "mutar o bus de destino silencia quem manda para ele")
        o.mixer.setMuted(false, bus: "SFX")
        o.mixer.play(constant(1), bus: "Master")
        _ = try o.block()
        #expect(abs(try o.block().l - c * 1.25) < 1e-4, "o Master recebe o bus SFX (0,25) e a voz direta (1)")
    }

    @Test func busValidation() throws {
        let m = ForgeMixer()
        #expect(m.addBus("X", send: "Nao existe") == nil)
        for i in 1..<ForgeMixer.maxBuses { #expect(m.addBus("b\(i)") == i) }
        #expect(m.addBus("a mais") == nil, "limite de \(ForgeMixer.maxBuses) buses")
        #expect(m.busIndex("b3") == 3 && m.busIndex("zzz") == nil)
    }

    @Test func maxPolyphonyCutsTheOldestVoiceOfThatSource() throws {
        let o = try Offline()
        o.mixer.play(constant(1), source: 7, maxPolyphony: 2, gain: 1)
        o.mixer.play(constant(0.5), source: 7, maxPolyphony: 2, gain: 1)
        o.mixer.play(constant(0.25), source: 7, maxPolyphony: 2, gain: 1)   // corta a de 1.0
        o.mixer.play(constant(0.125), source: 9, maxPolyphony: 1, gain: 1)  // outra fonte: não interfere
        _ = try o.block()
        #expect(abs(try o.block().l - c * (0.5 + 0.25 + 0.125)) < 1e-4)
    }

    @Test func pauseSilencesPausableVoicesOnly() throws {
        let o = try Offline()
        let finite = Sound(samples: [Float](repeating: 1, count: 512 * 4))
        o.mixer.play(finite, gain: 0.5)                       // pausável
        o.mixer.play(constant(0.25), pausable: false)         // música de menu: continua
        _ = try o.block()
        o.mixer.setPaused(true)
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.25) < 1e-4, "só a voz não pausável soa")
        for _ in 0..<10 { _ = try o.block() }                 // a pausada não consome as amostras
        o.mixer.setPaused(false)
        _ = try o.block()
        #expect(abs(try o.block().l - c * 0.75) < 1e-4, "voltou de onde parou")
    }

    @Test func sampleAccurateDelayAcrossBlocksAndLoop() throws {
        let o = try Offline()
        o.mixer.play(constant(1, frames: 100), pan: -1, loop: true, delayFrames: 700)
        _ = try o.block()                                     // quadros 0–511: nada
        _ = try o.engine.renderOffline(512, to: o.buffer)     // 512–1023: começa em 700
        let ch = o.buffer.floatChannelData![0]
        #expect(ch[187] == 0 && abs(ch[188] - 1) < 1e-5 && ch[1023 - 512] != 0, "começa no quadro 700 e repete")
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
        #expect(b.l < 0.01 && b.r > 0.9, "tudo à direita: \(b)")
        o.mixer.setVoice(id, gain: 0.5, pan: -1)
        _ = try o.block()
        let c2 = try o.block()
        #expect(c2.r < 0.01 && abs(c2.l - 0.5) < 0.01, "metade à esquerda: \(c2)")
    }
}
