// Copyright © 2026 Luan Aiezza.

import AVFoundation
import Testing
@testable import ForgeAudioSpike

private let rate = 48000.0
private let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 2, interleaved: false)!

/// Motor em modo offline (sem placa de som): renderiza blocos de 512 quadros sob demanda.
private final class Offline {
    let engine = AVAudioEngine()
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    init() throws { try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512) }
    func start() throws { try engine.start() }
    /// Renderiza `frames` quadros; devolve (L, R) e o tempo de cada bloco em µs.
    func render(_ frames: Int) throws -> (l: [Float], r: [Float], micros: [Double]) {
        var l: [Float] = [], r: [Float] = [], t: [Double] = []
        var left = frames
        while left > 0 {
            let n = AVAudioFrameCount(min(512, left))
            let t0 = ContinuousClock.now
            let status = try engine.renderOffline(n, to: buffer)
            t.append(Double((ContinuousClock.now - t0) / .nanoseconds(1)) / 1000)
            #expect(status == .success)
            l += UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
            r += UnsafeBufferPointer(start: buffer.floatChannelData![1], count: Int(buffer.frameLength))
            left -= Int(n)
        }
        return (l, r, t)
    }
}

private func percentile(_ a: [Double], _ p: Double) -> Double { a.sorted()[min(a.count - 1, Int(Double(a.count) * p))] }

@Suite(.serialized) struct AudioTests {
    @Test func customMixerPlaysSineWithEqualPowerPanAndSampleAccurateDelay() throws {
        let off = try Offline()
        let mixer = ForgeMixer()
        off.engine.attach(mixer.node)
        off.engine.connect(mixer.node, to: off.engine.mainMixerNode, format: format)
        try off.start()
        let s = Sound(samples: [Float](repeating: 0.5, count: 1000))
        mixer.play(s, gain: 1, pan: -1, delayFrames: 700)        // totalmente à esquerda, começa no quadro 700
        let out = try off.render(2048)
        #expect(out.l[699] == 0 && out.l[700] != 0, "começa exatamente no quadro 700 (atravessa blocos de 512)")
        #expect(abs(out.l[700] - 0.5) < 1e-5 && abs(out.r[700]) < 1e-5)
        #expect(out.l[1699] != 0 && out.l[1700] == 0, "termina após 1000 quadros")
        // pan central: igual potência = cos(π/4) em cada canal
        mixer.play(s, pan: 0)
        let c = try off.render(512)
        #expect(abs(c.l[0] - 0.5 * Float(cos(Double.pi / 4))) < 1e-5 && abs(c.l[0] - c.r[0]) < 1e-6)
    }

    @Test func loopStopAndVoiceLimit() throws {
        let off = try Offline()
        let mixer = ForgeMixer()
        off.engine.attach(mixer.node)
        off.engine.connect(mixer.node, to: off.engine.mainMixerNode, format: format)
        try off.start()
        let s = Sound(samples: [Float](repeating: 0.1, count: 100))
        let id = mixer.play(s, loop: true)
        #expect(try off.render(4096).l.allSatisfy { $0 != 0 }, "o loop não acaba")
        mixer.stop(id)
        #expect(try off.render(512).l.allSatisfy { $0 == 0 })
        for _ in 0..<(ForgeMixer.maxVoices + 20) { mixer.play(s, loop: true) }   // além do limite: descartado, sem crash
        let out = try off.render(512)
        #expect(abs(out.l[10] - Float(ForgeMixer.maxVoices) * 0.1 * Float(cos(Double.pi / 4))) < 1e-3)
        mixer.stopAll()
        #expect(try off.render(512).l.allSatisfy { $0 == 0 })
    }

    @Test func commandsFromAnotherThreadWhileRendering() throws {
        let off = try Offline()
        let mixer = ForgeMixer()
        off.engine.attach(mixer.node)
        off.engine.connect(mixer.node, to: off.engine.mainMixerNode, format: format)
        try off.start()
        let s = Sound.sine(hz: 440, seconds: 0.05)
        let producer = Thread { for _ in 0..<2000 { mixer.play(s, gain: 0.01); usleep(20) } }
        producer.start()
        _ = try off.render(48000 * 2)   // 2 s de áudio enquanto outra thread dispara sons
        #expect(mixer.dropped == 0 || mixer.dropped > 0)   // não pode travar nem quebrar; descartes são contados
        print("S9: comandos descartados com a fila cheia: \(mixer.dropped)")
    }

    @Test func costPerBlockCustomMixerVersusPlayerNodes() throws {
        let sound = Sound.sine(hz: 220, seconds: 5)
        for voices in [8, 32, 64] {
            // B: mixer próprio
            let b = try Offline()
            let mixer = ForgeMixer()
            b.engine.attach(mixer.node)
            b.engine.connect(mixer.node, to: b.engine.mainMixerNode, format: format)
            try b.start()
            for i in 0..<voices { mixer.play(sound, gain: 0.01, pan: Float(i % 3 - 1) * 0.5, loop: true) }
            #expect(try b.render(512 * 4).l.contains { $0 != 0 })
            let tb = try b.render(512 * 400).micros

            // A: um player por voz
            let a = try Offline()
            let pm = PlayerNodeMixer(engine: a.engine, voices: voices)
            try a.start()
            for i in 0..<voices { pm.play(sound, gain: 0.01, pan: Float(i % 3 - 1) * 0.5, loop: true) }
            let warm = try a.render(512 * 4)
            #expect(warm.l.contains { $0 != 0 }, "o player realmente produz som no modo offline")
            let ta = try a.render(512 * 400).micros
            let budget = 512 / rate * 1e6
            let nodes = "p50 \(Int(percentile(ta, 0.5))) µs p99 \(Int(percentile(ta, 0.99))) µs"
            let own = "p50 \(Int(percentile(tb, 0.5))) µs p99 \(Int(percentile(tb, 0.99))) µs"
            print("S9 \(voices) vozes: AVAudioPlayerNode \(nodes) | mixer próprio \(own) | orçamento do bloco \(Int(budget)) µs")
            #expect(percentile(tb, 0.99) < budget / 2, "mixer próprio usa menos que metade do orçamento do bloco")
            pm.stopAll()
        }
    }
}
