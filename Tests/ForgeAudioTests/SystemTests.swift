// Copyright © 2026 Luan Aiezza.

import AVFoundation
import Testing
import ForgeCore
import ForgeScene
@testable import ForgeAudio

@Suite(.serialized) struct AudioSystemTests {
    private func writeWav(_ url: URL, rate: Double, channels: AVAudioChannelCount, seconds: Double, value: Float) throws {
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: false)!
        let frames = AVAudioFrameCount(rate * seconds)
        let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames)!
        buf.frameLength = frames
        for ch in 0..<Int(channels) { for i in 0..<Int(frames) { buf.floatChannelData![ch][i] = ch == 0 ? value : -value } }
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels,
                                                              AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true], commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buf)
    }

    @Test func decodesToMonoAtTheMixerRateAndRejectsGarbage() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-snd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let mono = dir.appendingPathComponent("m.wav"), stereo = dir.appendingPathComponent("s.wav")
        try writeWav(mono, rate: 44100, channels: 1, seconds: 0.5, value: 0.5)
        try writeWav(stereo, rate: 48000, channels: 2, seconds: 0.25, value: 0.5)
        let a = try #require(SoundLoader.load(mono))
        #expect(a.frameCount == 24000, "0,5 s a 44,1 kHz vira 24 000 quadros a 48 kHz (veio \(a.frameCount))")
        #expect(abs(a.samples[1000] - 0.5) < 0.02)
        let b = try #require(SoundLoader.load(stereo))
        #expect(b.frameCount == 12000 && abs(b.samples[100]) < 1e-3, "estéreo (+x, −x) mistura para ≈ 0")
        try Data([1, 2, 3, 4]).write(to: dir.appendingPathComponent("lixo.wav"))
        #expect(SoundLoader.load(dir.appendingPathComponent("lixo.wav")) == nil && SoundLoader.load(dir.appendingPathComponent("nao.wav")) == nil)
    }

    @Test func autoplayStartsOnceAndDestroyedEntitiesStop() throws {
        let engine = AVAudioEngine()
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false)!
        try engine.enableManualRenderingMode(.offline, format: fmt, maximumFrameCount: 512)
        let mixer = ForgeMixer()
        engine.attach(mixer.node); engine.connect(mixer.node, to: engine.mainMixerNode, format: fmt)
        try engine.start()
        let out = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 512)!
        func level() throws -> Float { _ = try engine.renderOffline(512, to: out); return out.floatChannelData![0][5] }

        let audio = AudioSystem(mixer: mixer)
        audio.register("boom.wav", Sound(samples: [Float](repeating: 1, count: 48000)))
        var world = World()
        var src = AudioSource(); src.stream = AssetRef(path: "boom.wav"); src.autoplay = true; src.bus = "Efeitos"; src.volume = 0.5
        let e = world.spawn(src)
        audio.update(world)
        _ = try level()
        let c = Float(cos(Double.pi / 4))
        #expect(abs(try level() - 0.5 * c) < 1e-4, "tocou com o volume do componente, no bus criado sob demanda")
        #expect(mixer.busIndex("Efeitos") == 1)
        audio.update(world); audio.update(world)           // não toca de novo
        #expect(abs(try level() - 0.5 * c) < 1e-4)
        world.destroy(e)
        audio.update(world)
        _ = try level()
        #expect(try level() == 0, "destruir a entidade para o som")

        var ghost = AudioSource(); ghost.stream = AssetRef(path: "ausente.wav"); ghost.autoplay = true
        _ = world.spawn(ghost)
        audio.update(world)
        #expect(audio.missing == ["ausente.wav"])
    }
}
