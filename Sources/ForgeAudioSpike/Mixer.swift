// Copyright © 2026 Luan Aiezza.

import AVFoundation
import os

/// Loaded sound: mono samples in stable memory (the audio thread only holds the pointer).
public final class Sound: @unchecked Sendable {
    public let frameCount: Int
    public let sampleRate: Double
    let samples: UnsafeMutablePointer<Float>

    public init(samples source: [Float], sampleRate: Double = 48000) {
        frameCount = source.count; self.sampleRate = sampleRate
        samples = .allocate(capacity: max(1, source.count))
        source.withUnsafeBufferPointer { if let b = $0.baseAddress { samples.update(from: b, count: source.count) } }
    }
    deinit { samples.deallocate() }

    /// Test sine tone.
    public static func sine(hz: Double, seconds: Double, rate: Double = 48000) -> Sound {
        Sound(samples: (0..<Int(seconds * rate)).map { Float(sin(2 * .pi * hz * Double($0) / rate)) }, sampleRate: rate)
    }
}

public struct VoiceID: Hashable, Sendable { public let raw: UInt32 }

/// Custom mixer: `AVAudioSourceNode` + voices in fixed slots.
///
/// Real-time thread rules: **no allocation, no `swift_retain`/`release`, no blocking `lock`**.
/// Commands enter through a fixed-capacity queue guarded by `os_unfair_lock`; the audio thread only uses
/// `try_lock` (if the main thread is writing, commands wait for the next block).
public final class ForgeMixer: @unchecked Sendable {
    public static let maxVoices = 128
    static let queueCapacity = 256

    struct Voice {
        var samples: UnsafePointer<Float>?
        var count = 0, position = 0, delay = 0
        var gainL: Float = 0, gainR: Float = 0
        var loop = false
        var id: UInt32 = 0
    }
    enum Op: UInt8 { case play, stop, stopAll }
    struct Command {
        var op: Op = .play
        var id: UInt32 = 0
        var samples: UnsafePointer<Float>?
        var count = 0, delay = 0
        var gain: Float = 1, pan: Float = 0
        var loop = false
    }

    private let lock = OSAllocatedUnfairLock()
    private let queue = UnsafeMutablePointer<Command>.allocate(capacity: queueCapacity)
    private var queueCount = 0          // guarded by `lock`
    private var nextID: UInt32 = 1      // guarded by `lock`
    private var droppedCommands = 0     // guarded by `lock`
    private let voices = UnsafeMutablePointer<Voice>.allocate(capacity: maxVoices)   // audio thread only
    private let local = UnsafeMutablePointer<Command>.allocate(capacity: queueCapacity)  // audio thread only
    private var retained: [Sound] = []  // keeps the samples alive (never released)
    public private(set) var node: AVAudioSourceNode!
    public let sampleRate: Double

    public init(sampleRate: Double = 48000) {
        self.sampleRate = sampleRate
        voices.initialize(repeating: Voice(), count: Self.maxVoices)
        queue.initialize(repeating: Command(), count: Self.queueCapacity)
        local.initialize(repeating: Command(), count: Self.queueCapacity)
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false)!
        node = AVAudioSourceNode(format: fmt) { [unowned self] _, _, frames, abl in
            render(frames: Int(frames), abl)
            return noErr
        }
    }

    deinit { queue.deallocate(); voices.deallocate(); local.deallocate() }

    // MARK: API (any thread except the audio thread)

    @discardableResult
    public func play(_ sound: Sound, gain: Float = 1, pan: Float = 0, loop: Bool = false, delayFrames: Int = 0) -> VoiceID {
        lock.lock(); defer { lock.unlock() }
        if !retained.contains(where: { $0 === sound }) { retained.append(sound) }
        let id = nextID; nextID &+= 1
        enqueue(Command(op: .play, id: id, samples: UnsafePointer(sound.samples), count: sound.frameCount,
                        delay: max(0, delayFrames), gain: gain, pan: pan, loop: loop))
        return VoiceID(raw: id)
    }

    public func stop(_ id: VoiceID) { lock.lock(); enqueue(Command(op: .stop, id: id.raw)); lock.unlock() }
    public func stopAll() { lock.lock(); enqueue(Command(op: .stopAll)); lock.unlock() }
    public var dropped: Int { lock.lock(); defer { lock.unlock() }; return droppedCommands }

    private func enqueue(_ c: Command) {   // with the lock held
        if queueCount == Self.queueCapacity { droppedCommands += 1; return }
        queue[queueCount] = c; queueCount += 1
    }

    // MARK: Audio thread

    /// Public so tests can call it without the engine; the `AVAudioSourceNode` calls the same function.
    public func render(frames: Int, _ abl: UnsafeMutablePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(abl)
        guard list.count >= 2, let lp = list[0].mData?.assumingMemoryBound(to: Float.self),
              let rp = list[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        applyCommands()
        for i in 0..<frames { lp[i] = 0; rp[i] = 0 }
        for v in 0..<Self.maxVoices where voices[v].samples != nil {
            let s = voices[v].samples!
            var pos = voices[v].position, delay = voices[v].delay
            let count = voices[v].count, loop = voices[v].loop
            let gl = voices[v].gainL, gr = voices[v].gainR
            var i = 0
            if delay > 0 { let skip = min(delay, frames); i = skip; delay -= skip }
            while i < frames {
                if pos >= count {
                    if loop && count > 0 { pos = 0 } else { voices[v].samples = nil; break }
                }
                let x = s[pos]
                lp[i] += x * gl; rp[i] += x * gr
                pos += 1; i += 1
            }
            voices[v].position = pos; voices[v].delay = delay
        }
    }

    private func applyCommands() {
        var n = 0
        if lock.lockIfAvailable() {   // non-blocking: if the main thread is writing, try again next block
            n = queueCount
            if n > 0 { local.update(from: queue, count: n); queueCount = 0 }
            lock.unlock()
        }
        for k in 0..<n {
            let c = local[k]
            switch c.op {
            case .play:
                guard let slot = (0..<Self.maxVoices).first(where: { voices[$0].samples == nil }) else { continue }  // no free voice: drop
                // equal-power pan
                let a = (c.pan + 1) * .pi / 4
                voices[slot] = Voice(samples: c.samples, count: c.count, position: 0, delay: c.delay,
                                     gainL: c.gain * cos(a), gainR: c.gain * sin(a), loop: c.loop, id: c.id)
            case .stop:
                for v in 0..<Self.maxVoices where voices[v].id == c.id { voices[v].samples = nil }
            case .stopAll:
                for v in 0..<Self.maxVoices { voices[v].samples = nil }
            }
        }
    }
}
