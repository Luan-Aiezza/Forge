// Copyright © 2026 Luan Aiezza.

import AVFoundation
import ForgeCore
import ForgeScene

/// Decodes an audio file to mono `Float` at the mixer's sample rate (downmixes channels and resamples).
public enum SoundLoader {
    public static let maxSeconds = 600.0

    public static func load(_ url: URL, sampleRate: Double = 48000) -> Sound? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0,
              Double(file.length) / file.processingFormat.sampleRate <= maxSeconds,
              let chunk = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192) else { return nil }
        // A single `read(into:)` can return fewer frames than `length` (seen with freshly written WAVs), so read in chunks.
        let channels = Int(file.processingFormat.channelCount)
        var mono: [Float] = []
        mono.reserveCapacity(Int(file.length))
        while file.framePosition < file.length {
            do { try file.read(into: chunk, frameCount: 8192) } catch { return nil }
            let n = Int(chunk.frameLength)
            guard n > 0, let data = chunk.floatChannelData else { break }
            for i in 0..<n {
                var sum: Float = 0
                for ch in 0..<channels { sum += data[ch][i] }
                mono.append(sum / Float(channels))
            }
        }
        let n = mono.count
        guard n > 0 else { return nil }
        let sourceRate = file.processingFormat.sampleRate
        guard sourceRate != sampleRate else { return Sound(samples: mono, sampleRate: sampleRate) }
        // Linear resampling: exact output length and deterministic (good enough for effects; music should already be at the mixer rate).
        let count = Int((Double(n) * sampleRate / sourceRate).rounded())
        var out = [Float](repeating: 0, count: count)
        let step = sourceRate / sampleRate
        for i in 0..<count {
            let p = Double(i) * step
            let i0 = min(Int(p), n - 1), i1 = min(i0 + 1, n - 1)
            let f = Float(p - Double(i0))
            out[i] = mono[i0] + (mono[i1] - mono[i0]) * f
        }
        return Sound(samples: out, sampleRate: sampleRate)
    }
}

/// Connects the `AudioSource` component to the mixer: `autoplay` plays once when the entity appears;
/// `play(_:)` and `stop(_:)` control it manually. Sounds are cached by asset path.
public final class AudioSystem {
    public let mixer: ForgeMixer
    public var loader: (AssetRef) -> Sound?
    private var cache: [String: Sound] = [:]
    private var playing: [Entity: VoiceID] = [:]
    private var autoplayed: Set<Entity> = []
    public private(set) var missing: Set<String> = []

    public init(mixer: ForgeMixer, root: URL? = nil) {
        self.mixer = mixer
        loader = { ref in root.flatMap { r in AssetRef.isValidPath(ref.path) ? SoundLoader.load(r.appendingPathComponent(ref.path), sampleRate: mixer.sampleRate) : nil } }
    }

    public func register(_ path: String, _ sound: Sound) { cache[path] = sound }

    private func sound(for ref: AssetRef) -> Sound? {
        if let s = cache[ref.path] { return s }
        guard let s = loader(ref) else { missing.insert(ref.path); return nil }
        cache[ref.path] = s
        return s
    }

    /// Plays the entity's source (honoring `bus`, `volume`, `loop` and `maxPolyphony`). `false` if there is no sound.
    @discardableResult
    public func play(_ entity: Entity, in world: World) -> Bool {
        guard let src = world.get(AudioSource.self, for: entity), !src.stream.isNone, let s = sound(for: src.stream) else { return false }
        var bus = src.bus
        if mixer.busIndex(bus) == nil { mixer.addBus(bus) ; bus = mixer.busIndex(bus) == nil ? ForgeMixer.mainBusName : bus }
        var gain = src.volume, pan: Float = 0
        if src.spatial, let g = world.get(GlobalTransform.self, for: entity) {
            (gain, pan) = Self.spatialGainPan(volume: src.volume, source: g.matrix.origin, listener: listenerPosition(world), maxDistance: src.maxDistance)
        }
        playing[entity] = mixer.play(s, bus: bus, source: entity.index &+ 1, maxPolyphony: src.maxPolyphony, gain: gain, pan: pan, loop: src.loop)
        return true
    }

    public func stop(_ entity: Entity) { playing.removeValue(forKey: entity).map(mixer.stop) }

    /// Gain and pan of a spatial source: quadratic falloff up to `maxDistance`; pan = horizontal offset relative to the max distance.
    static func spatialGainPan(volume: Float, source: SIMD2<Float>, listener: SIMD2<Float>, maxDistance: Float) -> (gain: Float, pan: Float) {
        let d = source - listener
        let dist = (d.x * d.x + d.y * d.y).squareRoot()
        let f = max(0, 1 - dist / max(maxDistance, 1))
        return (volume * f * f, max(-1, min(1, d.x / (maxDistance * 0.5))))
    }

    private func listenerPosition(_ world: World) -> SIMD2<Float> {
        var pos: SIMD2<Float>?
        world.forEach(AudioListener.self) { e, l in
            if pos == nil, l.current, let g = world.get(GlobalTransform.self, for: e) { pos = g.matrix.origin }
        }
        if let pos { return pos }
        var cam: SIMD2<Float>?
        world.forEach(Camera.self) { e, c in
            if cam == nil, c.current, let g = world.get(GlobalTransform.self, for: e) { cam = g.matrix.origin + c.offset }
        }
        return cam ?? .zero
    }

    /// Call once per frame: plays `autoplay` sources that have not played yet and stops sounds of destroyed entities.
    public func update(_ world: World) {
        world.forEach(AudioSource.self) { e, src in
            if src.autoplay, !autoplayed.contains(e) { autoplayed.insert(e); play(e, in: world) }
        }
        for e in Array(playing.keys) where !world.isAlive(e) { stop(e) }
        let listener = listenerPosition(world)
        for (e, voice) in playing {   // spatial sources follow the source and listener positions
            guard let src = world.get(AudioSource.self, for: e), src.spatial, let g = world.get(GlobalTransform.self, for: e) else { continue }
            let gp = Self.spatialGainPan(volume: src.volume, source: g.matrix.origin, listener: listener, maxDistance: src.maxDistance)
            mixer.setVoice(voice, gain: gp.gain, pan: gp.pan)
        }
        autoplayed = autoplayed.filter { world.isAlive($0) }
    }
}
