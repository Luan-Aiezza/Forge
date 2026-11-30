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
        #expect(a.frameCount == 24000, "0.5 s at 44.1 kHz becomes 24,000 frames at 48 kHz (got \(a.frameCount))")
        #expect(abs(a.samples[1000] - 0.5) < 0.02)
        let b = try #require(SoundLoader.load(stereo))
        #expect(b.frameCount == 12000 && abs(b.samples[100]) < 1e-3, "stereo (+x, -x) downmixes to about 0")
        try Data([1, 2, 3, 4]).write(to: dir.appendingPathComponent("garbage.wav"))
        #expect(SoundLoader.load(dir.appendingPathComponent("garbage.wav")) == nil && SoundLoader.load(dir.appendingPathComponent("missing.wav")) == nil)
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
        var src = AudioSource(); src.stream = AssetRef(path: "boom.wav"); src.autoplay = true; src.bus = "Effects"; src.volume = 0.5
        let e = world.spawn(src)
        audio.update(world)
        _ = try level()
        let c = Float(cos(Double.pi / 4))
        #expect(abs(try level() - 0.5 * c) < 1e-4, "played at the component volume, on the bus created on demand")
        #expect(mixer.busIndex("Effects") == 1)
        audio.update(world); audio.update(world)           // must not play again
        #expect(abs(try level() - 0.5 * c) < 1e-4)
        world.destroy(e)
        audio.update(world)
        _ = try level()
        #expect(try level() == 0, "destroying the entity stops the sound")

        var ghost = AudioSource(); ghost.stream = AssetRef(path: "absent.wav"); ghost.autoplay = true
        _ = world.spawn(ghost)
        audio.update(world)
        #expect(audio.missing == ["absent.wav"])
    }
}
