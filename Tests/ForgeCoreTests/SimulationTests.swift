// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeCore

/// Records the order in which the frame's pieces run.
final class Recorder: @unchecked Sendable {
    var events: [String] = []
}

struct Marker: System {
    let name: String
    let recorder: Recorder
    mutating func update(_ world: inout World, _ context: inout SystemContext) {
        recorder.events.append(name)
    }
}

struct Flag: Component { var value: Int }

@Suite struct SimulationContract {
    private func makeSimulation(_ recorder: Recorder) -> Simulation {
        var sim = Simulation()
        sim.onFixedPrepare = { _ in recorder.events.append("prepare") }
        sim.physicsStep = { _, _ in recorder.events.append("physics") }
        sim.onSceneChange = { _ in recorder.events.append("scene") }
        sim.fixedSchedule.add(Marker(name: "fixed.main", recorder: recorder), stage: .main)
        sim.fixedSchedule.add(Marker(name: "fixed.late", recorder: recorder), stage: .late)
        sim.updateSchedule.add(Marker(name: "update.main", recorder: recorder), stage: .main)
        sim.updateSchedule.add(Marker(name: "update.late", recorder: recorder), stage: .late)
        return sim
    }

    @Test func orderWithinOneFrame() {
        let rec = Recorder()
        var sim = makeSimulation(rec)
        sim.step(frames: 1)
        // Physics simulates AFTER game code; the scene change sits between update's main and late.
        #expect(rec.events == [
            "prepare", "fixed.main", "fixed.late", "physics",
            "update.main", "scene", "update.late",
        ])
    }

    @Test func twoFixedStepsThenOneUpdate() {
        let rec = Recorder()
        var sim = makeSimulation(rec)
        sim.clock = FixedStepClock()
        for _ in 0..<40 { sim.advance(realDelta: 1.0 / 30) }   // warm up the regularizer: 2 steps/frame
        rec.events.removeAll()
        let frame = sim.advance(realDelta: 1.0 / 30)
        #expect(frame.physicsSteps == 2)
        let fixed = ["prepare", "fixed.main", "fixed.late", "physics"]
        #expect(rec.events == fixed + fixed + ["update.main", "scene", "update.late"])
    }

    @Test func priorityThenInsertionOrder() {
        let rec = Recorder()
        var sim = Simulation()
        sim.updateSchedule.add(Marker(name: "c", recorder: rec), priority: 5)
        sim.updateSchedule.add(Marker(name: "a", recorder: rec), priority: -1)
        sim.updateSchedule.add(Marker(name: "b1", recorder: rec), priority: 0)
        sim.updateSchedule.add(Marker(name: "b2", recorder: rec), priority: 0)
        sim.step(frames: 1)
        #expect(rec.events == ["a", "b1", "b2", "c"])
    }

    @Test func pauseStopsPausableSystemsAndThePhysicsServerForEveryone() {
        let rec = Recorder()
        var sim = Simulation()
        sim.physicsStep = { _, _ in rec.events.append("physics") }
        sim.fixedSchedule.add(Marker(name: "pausable", recorder: rec), mode: .pausable)
        sim.fixedSchedule.add(Marker(name: "always", recorder: rec), mode: .always)
        sim.fixedSchedule.add(Marker(name: "whenPaused", recorder: rec), mode: .whenPaused)

        sim.step(frames: 1)
        #expect(rec.events == ["pausable", "always", "physics"])

        rec.events.removeAll()
        sim.isPaused = true
        sim.step(frames: 1)
        // An `always` system keeps running, but the physics server does not simulate: pause applies to everyone.
        #expect(rec.events == ["always", "whenPaused"])
        #expect(sim.physicsFrames == 2)   // fixed steps keep happening
    }

    @Test func timeScaleChangesDtButNotTheNumberOfFixedSteps() {
        final class Seen: @unchecked Sendable { var dt: [Double] = []; var unscaled: [Double] = [] }
        struct Spy: System {
            let seen: Seen
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                seen.dt.append(context.dt)
                seen.unscaled.append(context.unscaledDt)
            }
        }
        let seen = Seen()
        var sim = Simulation()
        sim.fixedSchedule.add(Spy(seen: seen))
        sim.timeScale = 0.5
        for _ in 0..<60 { sim.advance(realDelta: 1.0 / 60) }
        #expect(seen.dt.count == 60)
        #expect(seen.dt.allSatisfy { abs($0 - 0.5 / 60) < 1e-12 })
        #expect(seen.unscaled.allSatisfy { abs($0 - 1.0 / 60) < 1e-12 })
    }

    @Test func deferredDestroyKeepsTheEntityAliveUntilTheEndOfTheLateStage() {
        struct Killer: System {
            let target: Entity
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                context.commands.destroy(target)
            }
        }
        struct Observer: System {
            let target: Entity
            let recorder: Recorder
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                recorder.events.append(world.isAlive(target) ? "alive" : "dead")
            }
        }
        let rec = Recorder()
        var sim = Simulation()
        let victim = sim.world.spawn(Flag(value: 1))
        sim.updateSchedule.add(Killer(target: victim), stage: .main)
        sim.updateSchedule.add(Observer(target: victim, recorder: rec), stage: .late)
        sim.step(frames: 1)
        // The `destroy` request was made in `main`, but the `late` system (timers/tweens) still sees it alive.
        #expect(rec.events == ["alive"])
        #expect(!sim.world.isAlive(victim))
    }

    @Test func spawnedByCommandsIsVisibleToTheLateStageOfTheSameFrame() {
        struct Spawner: System {
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                context.commands.spawn(Flag(value: 7))
            }
        }
        struct Counter: System {
            let recorder: Recorder
            mutating func update(_ world: inout World, _ context: inout SystemContext) {
                recorder.events.append("count=\(world.count(of: Flag.self))")
            }
        }
        let rec = Recorder()
        var sim = Simulation()
        sim.updateSchedule.add(Spawner(), stage: .main)
        sim.updateSchedule.add(Counter(recorder: rec), stage: .late)
        sim.step(frames: 2)
        #expect(rec.events == ["count=1", "count=2"])
    }

    @Test func steppingIsDeterministicAndIndependentOfRealTime() {
        func run() -> (UInt64, UInt64, Int) {
            struct Counter: System {
                mutating func update(_ world: inout World, _ context: inout SystemContext) {
                    world.update(Flag.self) { _, f in f.value += 1 }
                }
            }
            var sim = Simulation()
            let e = sim.world.spawn(Flag(value: 0))
            sim.fixedSchedule.add(Counter())
            sim.step(frames: 300)
            return (sim.physicsFrames, sim.processFrames, sim.world[e, Flag.self]!.value)
        }
        let a = run(), b = run()
        #expect(a == b)
        #expect(a.0 == 300 && a.1 == 300 && a.2 == 300)
    }

    @Test func advanceExposesInterpolationAndRawStep() {
        var sim = Simulation()
        var maxFraction = 0.0
        for _ in 0..<500 {
            let f = sim.advance(realDelta: 1.0 / 144)
            maxFraction = max(maxFraction, sim.interpolationFraction)
            #expect(sim.interpolationFraction >= 0 && sim.interpolationFraction < 1 + 1e-9)
            #expect(sim.renderStep == f.rawProcessStep)
        }
        #expect(maxFraction > 0)
    }

    @Test func hitchDiscardsStepsButRenderStepKeepsTheFullDelta() {
        var sim = Simulation()
        for _ in 0..<30 { sim.advance(realDelta: 1.0 / 60) }
        let before = sim.physicsFrames
        let frame = sim.advance(realDelta: 1.0)
        #expect(sim.physicsFrames - before == 8)
        // Rendering receives the step without the discard adjustment (like `Main::iteration`); `update` gets the reduced one.
        #expect(sim.renderStep == frame.rawProcessStep)
        #expect(frame.processStep < frame.rawProcessStep)
    }
}
