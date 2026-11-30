// Copyright © 2026 Luan Aiezza.

import AVFoundation

/// Alternativa A do S9: um `AVAudioPlayerNode` por voz, mixado pelo `AVAudioMixerNode` do sistema.
public final class PlayerNodeMixer: @unchecked Sendable {
    private let engine: AVAudioEngine
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [ObjectIdentifier: AVAudioPCMBuffer] = [:]
    private let mono: AVAudioFormat
    private var next = 0

    public init(engine: AVAudioEngine, voices: Int, sampleRate: Double = 48000) {
        self.engine = engine
        mono = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
        for _ in 0..<voices {
            let p = AVAudioPlayerNode()
            engine.attach(p)
            engine.connect(p, to: engine.mainMixerNode, format: mono)
            players.append(p)
        }
    }

    private func buffer(for sound: Sound) -> AVAudioPCMBuffer {
        if let b = buffers[ObjectIdentifier(sound)] { return b }
        let b = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(sound.frameCount))!
        b.frameLength = AVAudioFrameCount(sound.frameCount)
        b.floatChannelData![0].update(from: sound.samples, count: sound.frameCount)
        buffers[ObjectIdentifier(sound)] = b
        return b
    }

    /// Rodízio simples entre os players (round-robin): sem voz livre, a mais antiga é cortada.
    @discardableResult
    public func play(_ sound: Sound, gain: Float = 1, pan: Float = 0, loop: Bool = false, delayFrames: Int = 0) -> Int {
        let i = next; next = (next + 1) % players.count
        let p = players[i]
        p.stop()
        p.volume = gain; p.pan = pan
        p.scheduleBuffer(buffer(for: sound), at: nil, options: loop ? .loops : [], completionHandler: nil)
        if delayFrames > 0 {
            p.play(at: AVAudioTime(sampleTime: AVAudioFramePosition(delayFrames), atRate: mono.sampleRate))
        } else {
            p.play()
        }
        return i
    }

    public func stopAll() { players.forEach { $0.stop() } }
}
