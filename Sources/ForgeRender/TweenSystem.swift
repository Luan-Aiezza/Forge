// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeMath
import ForgeScene

/// Easing curves for `Tween` (the most used ones from Godot's `Tween.EaseType`/`TransitionType`).
public enum Ease: String, Sendable, CaseIterable {
    case linear, sineIn, sineOut, sineInOut, quadIn, quadOut, quadInOut, cubicIn, cubicOut, cubicInOut, backOut, bounceOut, elasticOut

    /// `t` in 0...1 to eased progress (`backOut` and `elasticOut` overshoot 1 slightly).
    public func apply(_ t: Float) -> Float {
        let t = min(max(t, 0), 1)
        switch self {
        case .linear: return t
        case .sineIn: return 1 - cos(t * .pi / 2)
        case .sineOut: return sin(t * .pi / 2)
        case .sineInOut: return -(cos(.pi * t) - 1) / 2
        case .quadIn: return t * t
        case .quadOut: return 1 - (1 - t) * (1 - t)
        case .quadInOut: return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
        case .cubicIn: return t * t * t
        case .cubicOut: return 1 - pow(1 - t, 3)
        case .cubicInOut: return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
        case .backOut: let c1: Float = 1.70158, c3 = c1 + 1; return 1 + c3 * pow(t - 1, 3) + c1 * pow(t - 1, 2)
        case .bounceOut:
            let n1: Float = 7.5625, d1: Float = 2.75
            if t < 1 / d1 { return n1 * t * t }
            if t < 2 / d1 { let u = t - 1.5 / d1; return n1 * u * u + 0.75 }
            if t < 2.5 / d1 { let u = t - 2.25 / d1; return n1 * u * u + 0.9375 }
            let u = t - 2.625 / d1
            return n1 * u * u + 0.984375
        case .elasticOut:
            if t == 0 || t == 1 { return t }
            return pow(2, -10 * t) * sin((t * 10 - 0.75) * (2 * .pi / 3)) + 1
        }
    }
}

/// Godot-style `Tween`: animates one property (`component.field[.sub]`) of an entity to a value, with delay and easing. Created from
/// code (`GameRuntime.tweens.start(...)`), not a node. A new tween on the same entity and property replaces the previous one; works for
/// `float`, `vec2` and `color` (other types jump to the final value at the end).
public final class TweenSystem {
    public struct Handle: Hashable, Sendable { fileprivate let raw: Int }
    private struct Active {
        var entity: Entity; var path: FieldPath; var to: FieldValue; var from: FieldValue?
        var duration: Double; var delay: Double; var elapsed: Double = 0; var ease: Ease; var onFinish: (@Sendable () -> Void)?
    }
    private var active: [Handle: Active] = [:]
    private var nextID = 1
    public init() {}

    public var count: Int { active.count }

    /// Starts a tween. `path`: `"transform.position"`, `"sprite.tint"`, `"transform.position.x"`... Returns `nil` if the path is invalid.
    @discardableResult
    public func start(_ entity: Entity, path: String, to: FieldValue, duration: Double, delay: Double = 0, ease: Ease = .sineInOut,
                      onFinish: (@Sendable () -> Void)? = nil) -> Handle? {
        guard let fp = FieldPath(path) else { return nil }
        for (id, a) in active where a.entity == entity && a.path == fp { active[id] = nil }   // replaces the previous one
        let id = Handle(raw: nextID); nextID += 1
        active[id] = Active(entity: entity, path: fp, to: to, from: nil, duration: max(duration, 0), delay: max(delay, 0), ease: ease, onFinish: onFinish)
        return id
    }

    public func cancel(_ id: Handle) { active[id] = nil }
    public func cancelAll(of entity: Entity) { for (id, a) in active where a.entity == entity { active[id] = nil } }

    private static func lerp(_ a: FieldValue, _ b: FieldValue, _ t: Float) -> FieldValue {
        switch (a, b) {
        case (.float(let x), .float(let y)): return .float(x + (y - x) * t)
        case (.vec2(let x), .vec2(let y)): return .vec2(x + (y - x) * t)
        case (.color(let x), .color(let y)): return .color(x + (y - x) * t)
        default: return t >= 1 ? b : a
        }
    }

    /// Advances all tweens by `dt` seconds. Dead entities or missing fields cancel the tween.
    public func update(_ world: inout World, dt: Double, registry: ComponentRegistry) {
        for id in active.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var a = active[id] else { continue }
            guard world.isAlive(a.entity) else { active[id] = nil; continue }
            a.elapsed += dt
            if a.elapsed < a.delay { active[id] = a; continue }
            if a.from == nil {
                guard let current = try? registry.get(a.path, of: a.entity, in: world) else { active[id] = nil; continue }
                a.from = current
            }
            let t = a.duration > 0 ? Float(min((a.elapsed - a.delay) / a.duration, 1)) : 1
            let value = t >= 1 ? a.to : Self.lerp(a.from!, a.to, a.ease.apply(t))
            do { try registry.set(a.path, of: a.entity, in: &world, to: value) } catch { active[id] = nil; continue }
            if t >= 1 { active[id] = nil; a.onFinish?() } else { active[id] = a }
        }
    }
}
