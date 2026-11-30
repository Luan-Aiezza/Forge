// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeCore

struct Position: Component, Equatable { var x: Float; var y: Float }
struct Velocity: Component, Equatable { var dx: Float; var dy: Float }
struct Health: Component, Equatable { var hp: Int }

@Suite struct EntityLifecycle {
    @Test func spawnAndDestroy() {
        var w = World()
        let a = w.spawn(), b = w.spawn()
        #expect(w.entityCount == 2 && w.isAlive(a) && w.isAlive(b))
        let first = w.destroy(a)
        #expect(first)
        #expect(!w.isAlive(a) && w.isAlive(b) && w.entityCount == 1)
        let second = w.destroy(a)
        #expect(!second)
    }

    @Test func staleHandleDoesNotAliasReusedIndex() {
        var w = World()
        let old = w.spawn(Position(x: 1, y: 1))
        w.destroy(old)
        let new = w.spawn(Position(x: 9, y: 9))
        #expect(new.index == old.index && new.generation != old.generation)
        #expect(w.get(Position.self, for: old) == nil)
        #expect(w.get(Position.self, for: new) == Position(x: 9, y: 9))
        w.insert(Health(hp: 1), to: old)  // ignorado
        #expect(!w.has(Health.self, new))
    }

    @Test func destroyRemovesAllComponents() {
        var w = World()
        let e = w.spawn(Position(x: 0, y: 0), Velocity(dx: 1, dy: 1))
        w.destroy(e)
        #expect(w.count(of: Position.self) == 0 && w.count(of: Velocity.self) == 0)
    }

    @Test func forEachEntitySkipsDead() {
        var w = World()
        let a = w.spawn(), b = w.spawn(), c = w.spawn()
        w.destroy(b)
        var seen: [Entity] = []
        w.forEachEntity { seen.append($0) }
        #expect(seen == [a, c])
    }
}

@Suite struct Components {
    @Test func insertGetReplaceRemove() {
        var w = World()
        let e = w.spawn()
        w.insert(Position(x: 1, y: 2), to: e)
        #expect(w[e, Position.self] == Position(x: 1, y: 2))
        w.insert(Position(x: 3, y: 4), to: e)
        #expect(w.count(of: Position.self) == 1)
        #expect(w[e, Position.self] == Position(x: 3, y: 4))
        let removed = w.remove(Position.self, from: e)
        let removedAgain = w.remove(Position.self, from: e)
        #expect(removed && !removedAgain)
        #expect(w[e, Position.self] == nil)
    }

    @Test func subscriptNilRemoves() {
        var w = World()
        let e = w.spawn(Health(hp: 5))
        w[e, Health.self] = nil
        #expect(!w.has(Health.self, e))
    }

    @Test func swapRemoveKeepsOtherEntitiesIntact() {
        var w = World()
        let es = (0..<10).map { w.spawn(Health(hp: $0)) }
        w.remove(Health.self, from: es[3])
        w.remove(Health.self, from: es[0])
        w.destroy(es[9])
        for (i, e) in es.enumerated() {
            let expected: Int? = [0, 3, 9].contains(i) ? nil : i
            #expect(w.get(Health.self, for: e)?.hp == expected)
        }
        #expect(w.count(of: Health.self) == 7)
    }

    @Test func spawnWithMultipleComponents() {
        var w = World()
        let e = w.spawn(Position(x: 1, y: 1), Velocity(dx: 2, dy: 2), Health(hp: 3))
        #expect(w.has(Position.self, e) && w.has(Velocity.self, e) && w.has(Health.self, e))
    }
}

@Suite struct Queries {
    @Test func updateOneMutatesInPlace() {
        var w = World()
        let e = w.spawn(Health(hp: 10))
        w.update(Health.self) { _, h in h.hp -= 3 }
        #expect(w[e, Health.self]?.hp == 7)
    }

    @Test func updateTwoOnlyVisitsIntersection() {
        var w = World()
        let moving = w.spawn(Position(x: 0, y: 0), Velocity(dx: 1, dy: 2))
        let still = w.spawn(Position(x: 5, y: 5))
        let ghost = w.spawn(Velocity(dx: 9, dy: 9))
        var visited = 0
        w.update(Position.self, Velocity.self) { _, p, v in
            visited += 1
            p.x += v.dx; p.y += v.dy
        }
        #expect(visited == 1)
        #expect(w[moving, Position.self] == Position(x: 1, y: 2))
        #expect(w[still, Position.self] == Position(x: 5, y: 5))
        #expect(w[ghost, Velocity.self] == Velocity(dx: 9, dy: 9))
    }

    @Test func updateTwoWorksWhicheverSetIsSmaller() {
        var w = World()
        for _ in 0..<5 { w.spawn(Velocity(dx: 1, dy: 0)) }
        let e = w.spawn(Position(x: 0, y: 0), Velocity(dx: 3, dy: 0))
        w.update(Position.self, Velocity.self) { _, p, v in p.x += v.dx }
        #expect(w[e, Position.self]?.x == 3)
    }

    @Test func queryOnMissingTypeIsNoOp() {
        var w = World()
        w.spawn(Position(x: 0, y: 0))
        var n = 0
        w.forEach(Health.self) { _, _ in n += 1 }
        w.update(Position.self, Health.self) { _, _, _ in n += 1 }
        #expect(n == 0)
    }
}

@Suite struct ValueSemantics {
    @Test func snapshotIsIsolatedFromLaterWrites() {
        var w = World()
        let e = w.spawn(Position(x: 1, y: 1))
        let snapshot = w
        w.update(Position.self) { _, p in p.x = 100 }
        w.insert(Health(hp: 1), to: e)
        w.destroy(w.spawn())
        #expect(snapshot[e, Position.self]?.x == 1)
        #expect(!snapshot.has(Health.self, e))
        #expect(w[e, Position.self]?.x == 100)
    }

    @Test func writingToSnapshotDoesNotAffectOriginal() {
        var w = World()
        let e = w.spawn(Position(x: 1, y: 1))
        var copy = w
        copy.remove(Position.self, from: e)
        copy.destroy(e)
        #expect(w[e, Position.self] == Position(x: 1, y: 1) && w.isAlive(e))
    }
}

@Suite struct Deferred {
    @Test func commandsApplyAfterIteration() {
        var w = World()
        for hp in [0, 5, 0] { w.spawn(Health(hp: hp)) }
        var cmds = Commands()
        w.forEach(Health.self) { e, h in if h.hp == 0 { cmds.destroy(e) } }
        #expect(w.entityCount == 3)
        cmds.apply(to: &w)
        #expect(w.entityCount == 1 && cmds.isEmpty)
    }

    @Test func scheduleRunsSystemsInOrder() {
        struct Gravity: System {
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                let dt = context.dt
                world.update(Velocity.self) { _, v in v.dy -= Float(10 * dt) }
            }
        }
        struct Integrate: System {
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                let dt = context.dt
                world.update(Position.self, Velocity.self) { _, p, v in p.y += v.dy * Float(dt) }
            }
        }
        var w = World()
        let e = w.spawn(Position(x: 0, y: 0), Velocity(dx: 0, dy: 0))
        var s = Schedule()
        s.add(Gravity()); s.add(Integrate())
        var ctx = SystemContext(dt: 1, unscaledDt: 1, phase: .update)
        s.run(stage: .main, &w, &ctx)
        #expect(w[e, Position.self]?.y == -10)
    }
}
