// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeTesting

private struct Position: Component { var x: Float; var y: Float }
private struct Velocity: Component { var dx: Float; var dy: Float }
private struct Health: Component { var hp: Int }

/// A named benchmark. `run` returns the already-measured result.
struct BenchmarkCase {
    var name: String
    var requiresGPU = false
    var run: () -> BenchmarkResult
}

private func makeWorld(count: Int) -> World {
    var world = World()
    for i in 0..<count {
        world.spawn(Position(x: Float(i), y: 0), Velocity(dx: 1, dy: 0.5), Health(hp: i))
    }
    return world
}

private struct MoveSystem: System {
    mutating func update(_ world: inout World, _ context: inout SystemContext) {
        let dt = Float(context.dt)
        world.update(Position.self, Velocity.self) { _, p, v in p.x += v.dx * dt; p.y += v.dy * dt }
    }
}

private struct DamageSystem: System {
    mutating func update(_ world: inout World, _ context: inout SystemContext) {
        world.update(Health.self) { _, h in h.hp &+= 1 }
    }
}

private struct CountSystem: System {
    mutating func update(_ world: inout World, _ context: inout SystemContext) {
        var total = 0
        world.forEach(Health.self) { _, h in total &+= h.hp }
        if total == .min { context.commands.spawn(Health(hp: 0)) }   // keeps the compiler from discarding the loop
    }
}

enum Suite {
    static var cpu: [BenchmarkCase] {
        [
            BenchmarkCase(name: "ecs.spawn3.100k") {
                Benchmark.measure("ecs.spawn3.100k", warmup: 2, iterations: 8, setup: { World() }, run: { world in
                    for i in 0..<100_000 { world.spawn(Position(x: Float(i), y: 0), Velocity(dx: 1, dy: 0), Health(hp: i)) }
                })
            },
            BenchmarkCase(name: "ecs.update2.100k") {
                var world = makeWorld(count: 100_000)
                return Benchmark.measure("ecs.update2.100k", iterations: 40) {
                    world.update(Position.self, Velocity.self) { _, p, v in p.x += v.dx; p.y += v.dy }
                }
            },
            BenchmarkCase(name: "ecs.forEach1.100k") {
                let world = makeWorld(count: 100_000)
                var sink: Float = 0
                let result = Benchmark.measure("ecs.forEach1.100k", iterations: 40) {
                    var sum: Float = 0
                    world.forEach(Position.self) { _, p in sum += p.x }
                    sink += sum
                }
                if sink.isNaN { print("nan") }
                return result
            },
            BenchmarkCase(name: "ecs.snapshotWrite.100k") {
                var world = makeWorld(count: 100_000)
                return Benchmark.measure("ecs.snapshotWrite.100k", iterations: 40) {
                    let snapshot = world
                    world.update(Position.self) { _, p in p.x += 1 }
                    _ = snapshot.entityCount
                }
            },
            BenchmarkCase(name: "ecs.destroy.50k") {
                Benchmark.measure(
                    "ecs.destroy.50k", warmup: 1, iterations: 8,
                    setup: { () -> (World, [Entity]) in
                        var world = World()
                        let ids = (0..<50_000).map { i in world.spawn(Position(x: Float(i), y: 0), Velocity(dx: 1, dy: 0), Health(hp: i)) }
                        return (world, ids)
                    }, run: { state in
                        for id in state.1 { state.0.destroy(id) }
                    })
            },
        ]
    }

    static var simulation: [BenchmarkCase] {
        [
            BenchmarkCase(name: "sim.step.1000frames.10k") {
                Benchmark.measure(
                    "sim.step.1000frames.10k", warmup: 1, iterations: 6,
                    setup: { () -> Simulation in
                        var sim = Simulation()
                        sim.world = makeWorld(count: 10_000)
                        sim.fixedSchedule.add(MoveSystem())
                        sim.fixedSchedule.add(DamageSystem())
                        sim.updateSchedule.add(CountSystem())
                        return sim
                    }, run: { sim in sim.step(frames: 1000) })
            },
            BenchmarkCase(name: "clock.advance.100k") {
                Benchmark.measure("clock.advance.100k", iterations: 20, setup: { FixedStepClock() }, run: { clock in
                    var steps = 0
                    for _ in 0..<100_000 { steps &+= clock.advance(realDelta: 1.0 / 144).physicsSteps }
                    if steps < 0 { print(steps) }
                })
            },
        ]
    }

    static var hierarchy: [BenchmarkCase] {
        [
            BenchmarkCase(name: "hierarchy.build.10k") {
                Benchmark.measure("hierarchy.build.10k", warmup: 1, iterations: 8, setup: { World() }, run: { world in
                    var ids: [Entity] = []
                    for i in 0..<10_000 {
                        let e = world.spawn()
                        world.setParent(e, to: i == 0 ? nil : ids[(i - 1) / 4])
                        ids.append(e)
                    }
                })
            },
            BenchmarkCase(name: "hierarchy.treeOrder.rebuild.10k") {
                var world = World()
                var ids: [Entity] = []
                for i in 0..<10_000 {
                    let e = world.spawn()
                    world.setParent(e, to: i == 0 ? nil : ids[(i - 1) / 4])
                    ids.append(e)
                }
                let probe = ids[5_000]
                return Benchmark.measure("hierarchy.treeOrder.rebuild.10k", iterations: 20) {
                    world.insert(ChildOrder(index: 0), to: probe)   // invalidates the cache, forcing a rebuild
                    _ = world.treeOrder()
                }
            },
        ]
    }

    static var gpu: [BenchmarkCase] {
        [10_000, 100_000].map { count in
            let name = "gpu.quads.\(count / 1000)k.1920x1080"
            return BenchmarkCase(name: name, requiresGPU: true) {
                guard let context = OffscreenContext(), let renderer = try? QuadRenderer(context: context) else {
                    return Benchmark.measureReported(name, iterations: 1) { 0 }
                }
                let quads = QuadScenes.scatter(count: count, width: 1920, height: 1080)
                return Benchmark.measureReported(name, iterations: 30) {
                    let frame = try? context.render(width: 1920, height: 1080, readback: false) { encoder in
                        renderer.encode(quads, viewport: (1920, 1080), into: encoder)
                    }
                    return frame?.gpuMilliseconds ?? 0
                }
            }
        }
    }

    static var all: [BenchmarkCase] { cpu + simulation + hierarchy + gpu }
}
