// Copyright © 2026 Luan Aiezza.

import ForgeCore

public enum TimerSystem {
    /// Advances every `timer`: applies `autostart` once, raises `timedOut` for one step on reaching zero and restarts unless `oneShot`.
    /// Call once per fixed step with the step's `dt`.
    public static func update(_ world: inout World, dt: Double) {
        var changed: [(Entity, CountdownTimer)] = []
        world.forEach(CountdownTimer.self) { e, t in
            var t = t
            let before = t
            t.timedOut = false
            if !t.started { t.started = true; if t.autostart { t.running = true; t.timeLeft = t.waitTime } }
            if t.running {
                t.timeLeft -= Float(dt)
                if t.timeLeft <= 0 {
                    t.timedOut = true
                    if t.oneShot { t.running = false; t.timeLeft = 0 } else { t.timeLeft += t.waitTime; if t.timeLeft <= 0 { t.timeLeft = t.waitTime } }
                }
            }
            if t != before { changed.append((e, t)) }
        }
        for (e, t) in changed { world.insert(t, to: e) }
    }

    /// `Timer.start()` (with optional time) and `stop()`.
    public static func start(_ e: Entity, in world: inout World, waitTime: Float? = nil) {
        guard var t = world.get(CountdownTimer.self, for: e) else { return }
        if let w = waitTime, w > 0 { t.waitTime = w }
        t.started = true; t.running = true; t.timeLeft = t.waitTime; t.timedOut = false
        world.insert(t, to: e)
    }

    public static func stop(_ e: Entity, in world: inout World) {
        guard var t = world.get(CountdownTimer.self, for: e) else { return }
        t.running = false; t.timeLeft = 0
        world.insert(t, to: e)
    }
}
