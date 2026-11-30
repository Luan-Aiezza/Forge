// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeMath
import ForgeScene

/// Executa `animationPlayer`: avança o tempo e escreve, por `FieldPath`, o valor de cada trilha no componente da entidade-alvo.
/// `float`, `vec2` e `color` interpolam linearmente; `int`, `bool`, `string`, enumerações e referências mudam no quadro-chave
/// (e qualquer trilha `nearest` também). Trilhas com alvo ou caminho inexistente ficam em `errors` (uma vez) e são puladas.
public final class AnimationPlayerSystem {
    public var loader: (AssetRef) -> AnimationLibrary?
    private var cache: [String: AnimationLibrary] = [:]
    private var parsed: [String: [(time: Float, value: FieldValue)]] = [:]
    public private(set) var missing: Set<String> = []
    public private(set) var errors: [String: String] = [:]

    public init(loader: @escaping (AssetRef) -> AnimationLibrary? = { _ in nil }) { self.loader = loader }

    public func register(_ path: String, _ library: AnimationLibrary) { cache[path] = library }

    private func library(for ref: AssetRef) -> AnimationLibrary? {
        if let l = cache[ref.path] { return l }
        guard let l = loader(ref) else { missing.insert(ref.path); return nil }
        cache[ref.path] = l
        return l
    }

    private func resolve(_ target: String, from e: Entity, in world: inout World, ids: [String: Entity]) -> Entity? {
        if target.isEmpty { return e }
        if target.hasPrefix("@") { return ids[String(target.dropFirst())].flatMap { world.isAlive($0) ? $0 : nil } }
        var cur = e
        for part in target.split(separator: "/") {
            guard let next = world.children(of: cur).first(where: { world.get(SceneIdentity.self, for: $0)?.name == String(part) }) else { return nil }
            cur = next
        }
        return cur
    }

    private static func lerp(_ a: FieldValue, _ b: FieldValue, _ t: Float) -> FieldValue? {
        switch (a, b) {
        case (.float(let x), .float(let y)): return .float(x + (y - x) * t)
        case (.vec2(let x), .vec2(let y)): return .vec2(x + (y - x) * t)
        case (.color(let x), .color(let y)): return .color(x + (y - x) * t)
        default: return nil
        }
    }

    public func update(_ world: inout World, dt: Double, registry: ComponentRegistry, entityByID: [String: Entity]) {
        var players: [(Entity, AnimationPlayer)] = []
        world.forEach(AnimationPlayer.self) { e, p in players.append((e, p)) }
        for (e, var p) in players {
            guard !p.library.isNone, let lib = library(for: p.library), let anim = lib.animation(named: p.animation) ?? lib.animations.first?.animation else { continue }
            if p.playing, !p.finished, dt > 0 { p.time += Float(dt) * p.speed }
            if p.time >= anim.length {
                if anim.loop { p.time = p.time.truncatingRemainder(dividingBy: anim.length) } else { p.time = anim.length; p.finished = true; p.playing = false }
            }
            world.insert(p, to: e)
            let name = lib.animation(named: p.animation) != nil ? p.animation : (lib.animations.first?.name ?? "")
            for (ti, track) in anim.tracks.enumerated() {
                let tag = "\(p.library.path)/\(name)#\(ti)"
                guard errors[tag] == nil else { continue }
                guard let path = FieldPath(track.path), let d = registry.descriptor(named: path.component), let fi = d.fieldIndex(path.field) else {
                    errors[tag] = "caminho `\(track.path)` não existe no registro"; continue
                }
                guard let target = resolve(track.target, from: e, in: &world, ids: entityByID) else { errors[tag] = "alvo `\(track.target)` não encontrado"; continue }
                let type: FieldType = path.sub != nil ? .float : d.fields[fi].type
                if parsed[tag] == nil {
                    let keys = track.keys.compactMap { k in FieldValue(json: k.value, as: type).map { (time: k.time, value: $0) } }
                    guard keys.count == track.keys.count else { errors[tag] = "valor de quadro-chave incompatível com \(type.rawValue)"; continue }
                    parsed[tag] = keys
                }
                guard let keys = parsed[tag], !keys.isEmpty else { continue }
                let t = p.time
                var value = keys[0].value
                if t >= keys[keys.count - 1].time {
                    value = keys[keys.count - 1].value
                } else if t > keys[0].time, let hi = keys.firstIndex(where: { $0.time > t }) {
                    let a = keys[hi - 1], b = keys[hi]
                    value = a.value
                    if track.interpolation == .linear, b.time > a.time, let v = Self.lerp(a.value, b.value, (t - a.time) / (b.time - a.time)) { value = v }
                }
                if let current = try? registry.get(path, of: target, in: world), current == value { continue }
                do { try registry.set(path, of: target, in: &world, to: value) } catch { errors[tag] = "\(error)" }
            }
        }
    }
}
