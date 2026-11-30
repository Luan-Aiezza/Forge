// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeScene

/// Executa `AnimatedSprite`: avança o tempo, escolhe o quadro e escreve o recorte (`region`) no `Sprite` da mesma entidade.
/// Se o `Sprite` não tem textura, usa a imagem do próprio recurso.
public final class AnimationSystem {
    public var loader: (AssetRef) -> SpriteFrames?
    private var cache: [String: SpriteFrames] = [:]
    public private(set) var missing: Set<String> = []

    public init(loader: @escaping (AssetRef) -> SpriteFrames? = { _ in nil }) { self.loader = loader }

    public func register(_ path: String, _ frames: SpriteFrames) { cache[path] = frames }

    private func frames(for ref: AssetRef) -> SpriteFrames? {
        if let f = cache[ref.path] { return f }
        guard let f = loader(ref) else { missing.insert(ref.path); return nil }
        cache[ref.path] = f
        return f
    }

    public func update(_ world: inout World, dt: Double) {
        var work: [(Entity, AnimatedSprite)] = []
        world.forEach(AnimatedSprite.self) { e, a in work.append((e, a)) }
        for (e, var a) in work {
            guard !a.frames.isNone, let resource = frames(for: a.frames) else { continue }
            let anim = resource.animation(named: a.animation) ?? resource.animations.first?.animation
            guard let anim else { continue }
            let seq = resource.sequence(of: anim)
            guard !seq.isEmpty else { continue }
            let durations = seq.map { max(resource.frames[$0].duration, 0.001) }
            let total = durations.reduce(0, +)
            if a.playing, !a.finished, dt > 0 { a.time += Float(dt) * a.speed }
            if a.time >= total {
                if anim.loop { a.time = a.time.truncatingRemainder(dividingBy: total) } else { a.time = total; a.finished = true; a.playing = false }
            }
            var index = seq.count - 1, acc: Float = 0
            if !a.finished {
                for (i, d) in durations.enumerated() { acc += d; if a.time < acc { index = i; break } }
            }
            a.frame = seq[index]
            world.insert(a, to: e)
            if var s = world.get(Sprite.self, for: e) {
                let region = resource.frames[seq[index]].region
                if s.region != region || (s.texture.isNone && !resource.image.isEmpty) {
                    s.region = region
                    if s.texture.isNone, !resource.image.isEmpty { s.texture = AssetRef(path: resource.image) }
                    world.insert(s, to: e)
                }
            }
        }
    }
}
