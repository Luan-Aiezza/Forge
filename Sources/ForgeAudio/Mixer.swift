// Copyright © 2026 Luan Aiezza.

import AVFoundation
import os

/// A loaded sound: mono samples in stable memory (the audio thread only holds the pointer).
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

    public static func sine(hz: Double, seconds: Double, rate: Double = 48000) -> Sound {
        Sound(samples: (0..<Int(seconds * rate)).map { Float(sin(2 * .pi * hz * Double($0) / rate)) }, sampleRate: rate)
    }
}

public struct VoiceID: Hashable, Sendable { public let raw: UInt32 }

/// Audio mixer: an `AVAudioSourceNode` with voices in fixed slots and **buses**.
///
/// - Bus 0 is **Master** (always present); the others are named, with volume, mute and a `send` to another bus
///   (the target must have a **lower** index, which rules out cycles by construction).
/// - `maxPolyphony` per source: past the limit, the source's **oldest** voice is cut (Godot's policy).
/// - `isPaused`: silence without advancing voices (pausing the game pauses pausable audio).
/// - Real time: no allocation, no retain/release; commands go through a fixed queue taken with `try_lock` on the audio thread.
public final class ForgeMixer: @unchecked Sendable {
    public static let maxVoices = 128
    public static let maxBuses = 16
    static let queueCapacity = 256
    public static let mainBusName = "Master"

    struct Voice {
        var samples: UnsafePointer<Float>?
        var count = 0, position = 0, delay = 0
        var gain: Float = 0, pan: Float = 0
        var loop = false
        var id: UInt32 = 0
        var bus = 0
        var source: UInt32 = 0
        var age: UInt32 = 0
        var pausable = true
    }
    struct Bus { var volume: Float = 1, muted = false, send = 0, active = false }

    enum Operation: UInt8 { case play, stop, stopAll, busVolume, busMute, busSend, pause, voice }
    struct Command {
        var op: Operation = .play
        var id: UInt32 = 0
        var samples: UnsafePointer<Float>?
        var count = 0, delay = 0
        var gain: Float = 1, pan: Float = 0
        var loop = false
        var bus = 0
        var source: UInt32 = 0
        var maxPolyphony = 0
        var pausable = true
        var flag = false
    }

    private let lock = OSAllocatedUnfairLock()
    private let queue = UnsafeMutablePointer<Command>.allocate(capacity: queueCapacity)
    private var queueCount = 0
    private var nextID: UInt32 = 1
    private var droppedCommands = 0
    private var busNames: [String] = [mainBusName]            // main thread only
    private let voices = UnsafeMutablePointer<Voice>.allocate(capacity: maxVoices)
    private let buses = UnsafeMutablePointer<Bus>.allocate(capacity: maxBuses)
    private let local = UnsafeMutablePointer<Command>.allocate(capacity: queueCapacity)
    private let scratch: UnsafeMutablePointer<Float>         // maxBuses x 2 channels x 4096 frames
    static let scratchFrames = 4096
    private var paused = false                               // audio thread only
    private var ageCounter: UInt32 = 0
    private var retained: [Sound] = []
    public private(set) var node: AVAudioSourceNode!
    public let sampleRate: Double

    public init(sampleRate: Double = 48000) {
        self.sampleRate = sampleRate
        voices.initialize(repeating: Voice(), count: Self.maxVoices)
        buses.initialize(repeating: Bus(), count: Self.maxBuses)
        buses[0].active = true
        queue.initialize(repeating: Command(), count: Self.queueCapacity)
        local.initialize(repeating: Command(), count: Self.queueCapacity)
        scratch = .allocate(capacity: Self.maxBuses * 2 * Self.scratchFrames)
        scratch.initialize(repeating: 0, count: Self.maxBuses * 2 * Self.scratchFrames)
        let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 2, interleaved: false)!
        node = AVAudioSourceNode(format: fmt) { [unowned self] _, _, frames, abl in
            render(frames: Int(frames), abl)
            return noErr
        }
    }

    deinit { queue.deallocate(); voices.deallocate(); buses.deallocate(); local.deallocate(); scratch.deallocate() }

    // MARK: buses (main thread)

    /// Creates a bus (or returns the existing one). `send` must already exist (lower index). `nil` if there is no room.
    @discardableResult
    public func addBus(_ name: String, send: String = ForgeMixer.mainBusName, volume: Float = 1) -> Int? {
        lock.lock(); defer { lock.unlock() }
        if let i = busNames.firstIndex(of: name) { return i }
        guard busNames.count < Self.maxBuses, let target = busNames.firstIndex(of: send) else { return nil }
        busNames.append(name)
        let i = busNames.count - 1
        enqueue(Command(op: .busSend, bus: i, source: UInt32(target), flag: true))
        enqueue(Command(op: .busVolume, gain: volume, bus: i))
        return i
    }

    public func busIndex(_ name: String) -> Int? { lock.lock(); defer { lock.unlock() }; return busNames.firstIndex(of: name) }
    public func setVolume(_ volume: Float, bus name: String) {
        lock.lock(); defer { lock.unlock() }
        if let i = busNames.firstIndex(of: name) { enqueue(Command(op: .busVolume, gain: volume, bus: i)) }
    }
    public func setMuted(_ muted: Bool, bus name: String) {
        lock.lock(); defer { lock.unlock() }
        if let i = busNames.firstIndex(of: name) { enqueue(Command(op: .busMute, bus: i, flag: muted)) }
    }
    /// Pauses **pausable** audio (voices played with `pausable: true`); the others keep playing.
    public func setPaused(_ paused: Bool) { lock.lock(); enqueue(Command(op: .pause, flag: paused)); lock.unlock() }

    // MARK: voices (main thread)

    /// - `source`: identifies the player (an `AudioSource`); `maxPolyphony` counts only that source's voices (0 = unlimited).
    @discardableResult
    public func play(_ sound: Sound, bus: String = ForgeMixer.mainBusName, source: UInt32 = 0, maxPolyphony: Int = 0, gain: Float = 1,
                     pan: Float = 0, loop: Bool = false, delayFrames: Int = 0, pausable: Bool = true) -> VoiceID {
        lock.lock(); defer { lock.unlock() }
        if !retained.contains(where: { $0 === sound }) { retained.append(sound) }
        let id = nextID; nextID &+= 1
        enqueue(Command(op: .play, id: id, samples: UnsafePointer(sound.samples), count: sound.frameCount, delay: max(0, delayFrames),
                        gain: gain, pan: pan, loop: loop, bus: busNames.firstIndex(of: bus) ?? 0, source: source,
                        maxPolyphony: max(0, maxPolyphony), pausable: pausable))
        return VoiceID(raw: id)
    }

    /// Changes gain and pan of a playing voice (positional sound following source and listener).
    public func setVoice(_ id: VoiceID, gain: Float, pan: Float) {
        lock.lock(); enqueue(Command(op: .voice, id: id.raw, gain: gain, pan: pan)); lock.unlock()
    }

    public func stop(_ id: VoiceID) { lock.lock(); enqueue(Command(op: .stop, id: id.raw)); lock.unlock() }
    public func stopAll() { lock.lock(); enqueue(Command(op: .stopAll)); lock.unlock() }
    public var dropped: Int { lock.lock(); defer { lock.unlock() }; return droppedCommands }

    private func enqueue(_ c: Command) {   // lock held
        if queueCount == Self.queueCapacity { droppedCommands += 1; return }
        queue[queueCount] = c; queueCount += 1
    }

    // MARK: audio thread

    /// Public so tests can call it without the engine; the `AVAudioSourceNode` calls the same function.
    public func render(frames: Int, _ abl: UnsafeMutablePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(abl)
        guard list.count >= 2, let lp = list[0].mData?.assumingMemoryBound(to: Float.self),
              let rp = list[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        applyCommands()
        let n = min(frames, Self.scratchFrames)
        for b in 0..<Self.maxBuses where buses[b].active {
            let l = scratch + (b * 2) * Self.scratchFrames, r = l + Self.scratchFrames
            for i in 0..<n { l[i] = 0; r[i] = 0 }
        }
        for v in 0..<Self.maxVoices where voices[v].samples != nil {
            if paused && voices[v].pausable { continue }
            let s = voices[v].samples!
            var pos = voices[v].position, delay = voices[v].delay
            let count = voices[v].count, loop = voices[v].loop
            let a = (voices[v].pan + 1) * .pi / 4   // equal-power pan
            let gl = voices[v].gain * cos(a), gr = voices[v].gain * sin(a)
            let b = voices[v].bus
            let l = scratch + (b * 2) * Self.scratchFrames, r = l + Self.scratchFrames
            var i = 0
            if delay > 0 { let skip = min(delay, n); i = skip; delay -= skip }
            while i < n {
                if pos >= count {
                    if loop && count > 0 { pos = 0 } else { voices[v].samples = nil; break }
                }
                let x = s[pos]
                l[i] += x * gl; r[i] += x * gr
                pos += 1; i += 1
            }
            voices[v].position = pos; voices[v].delay = delay
        }
        // Buses back to front: each sums into its target (lower index); Master finishes last.
        for b in stride(from: Self.maxBuses - 1, through: 1, by: -1) where buses[b].active {
            let g: Float = buses[b].muted ? 0 : buses[b].volume
            let l = scratch + (b * 2) * Self.scratchFrames, r = l + Self.scratchFrames
            let t = buses[b].send
            let tl = scratch + (t * 2) * Self.scratchFrames, tr = tl + Self.scratchFrames
            for i in 0..<n { tl[i] += l[i] * g; tr[i] += r[i] * g }
        }
        let mg: Float = buses[0].muted ? 0 : buses[0].volume
        let ml = scratch, mr = scratch + Self.scratchFrames
        for i in 0..<n { lp[i] = ml[i] * mg; rp[i] = mr[i] * mg }
        if frames > n { for i in n..<frames { lp[i] = 0; rp[i] = 0 } }
    }

    private func applyCommands() {
        var n = 0
        if lock.lockIfAvailable() {   // never block: if the main thread is writing, try again next block
            n = queueCount
            if n > 0 { local.update(from: queue, count: n); queueCount = 0 }
            lock.unlock()
        }
        for k in 0..<n { apply(local[k]) }
    }

    private func apply(_ c: Command) {
        switch c.op {
        case .play:
            if c.maxPolyphony > 0 {
                var active = 0, oldest = -1
                for v in 0..<Self.maxVoices where voices[v].samples != nil && voices[v].source == c.source {
                    active += 1
                    if oldest < 0 || voices[v].age < voices[oldest].age { oldest = v }
                }
                if active >= c.maxPolyphony, oldest >= 0 { voices[oldest].samples = nil }   // cut the oldest
            }
            guard let slot = (0..<Self.maxVoices).first(where: { voices[$0].samples == nil }) else { return }
            ageCounter &+= 1
            voices[slot] = Voice(samples: c.samples, count: c.count, position: 0, delay: c.delay, gain: c.gain, pan: c.pan, loop: c.loop,
                                 id: c.id, bus: min(max(c.bus, 0), Self.maxBuses - 1), source: c.source, age: ageCounter, pausable: c.pausable)
        case .stop: for v in 0..<Self.maxVoices where voices[v].id == c.id { voices[v].samples = nil }
        case .stopAll: for v in 0..<Self.maxVoices { voices[v].samples = nil }
        case .busVolume: buses[c.bus].volume = max(0, c.gain); buses[c.bus].active = true
        case .busMute: buses[c.bus].muted = c.flag
        case .busSend: buses[c.bus].send = Int(c.source); buses[c.bus].active = true
        case .pause: paused = c.flag
        case .voice: for v in 0..<Self.maxVoices where voices[v].id == c.id && voices[v].samples != nil { voices[v].gain = c.gain; voices[v].pan = min(max(c.pan, -1), 1) }
        }
    }
}
