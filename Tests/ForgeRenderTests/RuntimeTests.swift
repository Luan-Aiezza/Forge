// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeInput
import ForgeMath
import ForgeScene
import ForgeTesting
@testable import ForgeRender

private struct Mover: System {
    mutating func update(_ world: inout World, _ context: inout SystemContext) {
        world.update(Transform.self) { _, t in t.position.x += 60 * Float(context.dt) }   // 60 px/s
    }
}

private let level = #"{"kind":"scene","version":1,"entities":[{"id":"hero","components":{"transform":{"position":[10,20]},"sprite":{"texture":{"path":"red.png"},"size":[8,8]}}}]}"#
private let other = #"{"kind":"scene","version":1,"entities":[{"id":"npc"}]}"#

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct RuntimeTests {
    private func makeRuntime() throws -> GameRuntime {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        rt.renderer.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        rt.simulation.updateSchedule.add(Mover())
        return rt
    }

    @Test func fixedStepsAreDeterministicAndRenderShowsTheResult() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try makeRuntime()
        #expect(rt.load(try SceneFile.read(Array(level.utf8))).isEmpty)
        rt.step(frames: 30)   // 0.5 s at 60 px/s = 30 px
        let hero = try #require(rt.scenes.entity("hero"))
        #expect(abs((rt.simulation.world.get(Transform.self, for: hero)?.position.x ?? 0) - 40) < 1e-3)
        let img = try ctx.render(width: 64, height: 64) { enc in rt.encode(viewport: (64, 64), into: enc) }.image!
        #expect(img[40, 20] == .init(r: 255, g: 0, b: 0) && img[10, 20] == .init(r: 0, g: 0, b: 0), "the sprite moved from x=10 to x=40")
        // the same sequence gives the same result
        let rt2 = try makeRuntime()
        rt2.load(try SceneFile.read(Array(level.utf8)))
        rt2.step(frames: 30)
        #expect(rt2.simulation.world.get(Transform.self, for: rt2.scenes.entity("hero")!)?.position == rt.simulation.world.get(Transform.self, for: hero)?.position)
    }

    @Test func sceneChangeKeepsPersistentEntitiesAndReloadResets() throws {
        let rt = try makeRuntime()
        rt.load(try SceneFile.read(Array(level.utf8)))
        let hud = rt.simulation.world.spawn(Persistent(), Transform())
        rt.step(frames: 60)
        rt.load(try SceneFile.read(Array(other.utf8)))
        #expect(rt.scenes.entity("hero") == nil && rt.scenes.entity("npc") != nil)
        #expect(rt.simulation.world.isAlive(hud), "the persistent entity survives the scene change")
        #expect(rt.simulation.world.count(of: Sprite.self) == 0)
        rt.load(try SceneFile.read(Array(level.utf8)))
        rt.step(frames: 60)
        _ = rt.scenes.reload(in: &rt.simulation.world)
        let hero = try #require(rt.scenes.entity("hero"))
        #expect(rt.simulation.world.get(Transform.self, for: hero)?.position == SIMD2(10, 20), "reloading goes back to the file")
    }

    @Test func workEnqueuedFromAnotherThreadRunsOnTheLoop() throws {
        let rt = try makeRuntime()
        rt.load(try SceneFile.read(Array(level.utf8)))
        let done = DispatchSemaphore(value: 0)
        Thread { rt.enqueue { $0.simulation.isPaused = true }; done.signal() }.start()
        done.wait()
        #expect(rt.simulation.isPaused == false, "not yet: only the loop applies it")
        rt.step(frames: 1)
        #expect(rt.simulation.isPaused == true)
    }

    @Test func realTimeAdvanceUsesTheFixedStepClock() throws {
        let rt = try makeRuntime()
        rt.load(try SceneFile.read(Array(level.utf8)))
        var steps = 0
        for _ in 0..<30 { steps += rt.tick(realDelta: 1.0 / 30).physicsSteps }   // 1 s of real time at 30 frames/s
        #expect((59...61).contains(steps), "1 s of real time = about 60 fixed steps at 60 Hz (got \(steps))")
    }
}

private struct JumpOnPress: System {
    unowned let runtime: GameRuntime
    var fixedSeen = 0
    mutating func update(_ world: inout World, _ context: inout SystemContext) {
        let pressed: Bool
        switch context.phase {
        case .fixedUpdate: pressed = runtime.input.justPressed("go", .fixedUpdate(frame: context.frame))
        case .update: pressed = runtime.input.justPressed("go", .update(frame: context.frame))
        }
        if pressed && context.phase == .update { world.update(Transform.self) { _, t in t.position.y += 100 } }
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct RuntimeInputTests {
    @Test func eventsFromAnotherThreadReachSystemsAtTheFlushPointsExactlyOnce() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        rt.load(try SceneFile.read(Array(level.utf8)))
        rt.defineAction("go", ActionDefinition([.key(.space)]))
        rt.simulation.updateSchedule.add(JumpOnPress(runtime: rt))
        let hero = try #require(rt.scenes.entity("hero"))
        let done = DispatchSemaphore(value: 0)
        Thread { rt.inputBuffer.push(.key(physical: .space, pressed: true, echo: false, modifiers: [])); done.signal() }.start()
        done.wait()
        rt.step(frames: 1)
        #expect(rt.simulation.world.get(Transform.self, for: hero)?.position.y == 120, "the `update` of the frame after the event sees justPressed")
        rt.step(frames: 3)
        #expect(rt.simulation.world.get(Transform.self, for: hero)?.position.y == 120, "justPressed holds only once, even with the key held")
        #expect(rt.input.isPressed("go"))
        rt.inputBuffer.push(.focus(false))
        rt.step(frames: 1)
        #expect(!rt.input.isPressed("go"), "losing focus releases the keys")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct RuntimeProjectTests {
    @Test func projectFileConfiguresTheClockAndLoadsTheMainScene() throws {
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("forge-game-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("levels"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(level.utf8).write(to: dir.appendingPathComponent("levels/1.forge.json"))
        try Data(#"{"kind":"project","version":1,"name":"T","settings":{"mainScene":{"path":"levels/1.forge.json"},"physicsTicksPerSecond":30,"timeScale":2}}"#.utf8)
            .write(to: dir.appendingPathComponent("forge.project.json"))
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        #expect(try rt.loadProject(at: dir.appendingPathComponent("forge.project.json")).isEmpty)
        #expect(rt.simulation.clock.physicsTicksPerSecond == 30 && rt.simulation.timeScale == 2 && rt.scenes.entity("hero") != nil)
        rt.step(frames: 30)
        #expect(abs(rt.elapsed - 2) < 1e-6, "30 steps of 1/30 s with scale 2 = 2 s of game time")
        // a missing main scene becomes a diagnostic, not a crash
        let rt2 = try GameRuntime(device: ctx.device)
        var bad = ProjectSettings(); bad.mainScene = AssetRef(path: "missing/scene.forge.json")
        #expect(rt2.apply(bad).first?.severity == .error)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct StretchRenderTests {
    @Test func keepAspectLetterboxesAndScalesTheGame() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        rt.renderer.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        var settings = ProjectSettings()
        settings.stretch = StretchPolicy(mode: .canvasItems, aspect: .keep, baseSize: SIMD2(32, 16))
        rt.apply(settings)
        var s = Sprite(); s.texture = AssetRef(path: "red.png"); s.size = SIMD2(8, 8)
        _ = rt.simulation.world.spawn(Transform(position: SIMD2(16, 8)), s)         // game center 32x16
        let img = try ctx.render(width: 64, height: 64) { rt.encode(viewport: (64, 64), into: $0) }.image!
        // window 64x64, game 2:1 -> centered 64x32 band (y from 16 to 48); scale 2: the 8 sprite becomes 16 at center (32,32)
        #expect(img[32, 32] == .init(r: 255, g: 0, b: 0) && img[25, 25] == .init(r: 255, g: 0, b: 0) && img[38, 38] == .init(r: 255, g: 0, b: 0))
        #expect(img[22, 32] == .init(r: 0, g: 0, b: 0) && img[42, 32] == .init(r: 0, g: 0, b: 0), "outside the sprite")
        // with no policy, the same world is drawn in window pixels
        let plain = try GameRuntime(device: ctx.device)
        plain.renderer.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        _ = plain.simulation.world.spawn(Transform(position: SIMD2(16, 8)), s)
        let img2 = try ctx.render(width: 64, height: 64) { plain.encode(viewport: (64, 64), into: $0) }.image!
        #expect(img2[16, 8] == .init(r: 255, g: 0, b: 0) && img2[32, 32] == .init(r: 0, g: 0, b: 0))
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"))
struct RuntimePhysicsTests {
    @Test func collidersAndBodiesFallAndRenderThroughTheRuntime() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        rt.renderer.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        var ground = Collider(); ground.size = SIMD2(64, 8)
        _ = rt.simulation.world.spawn(Transform(position: SIMD2(16, 28)), ground)
        var s = Sprite(); s.texture = AssetRef(path: "red.png"); s.size = SIMD2(8, 8)
        var c = Collider(); c.size = SIMD2(8, 8)
        var rb = RigidBody(); rb.type = .dynamic
        let box = rt.simulation.world.spawn(Transform(position: SIMD2(16, 0)), s, c, rb)
        rt.step(frames: 120)
        let y = try #require(rt.simulation.world.get(Transform.self, for: box)).position.y
        #expect(abs(y - 20) < 1.5, "the box landed on the floor (center ~ 20; got \(y))")
        let img = try ctx.render(width: 32, height: 32) { rt.encode(viewport: (32, 32), into: $0) }.image!
        #expect(img[16, 20] == .init(r: 255, g: 0, b: 0), "and it is drawn where it landed")
        #expect(img[16, 4] == .init(r: 0, g: 0, b: 0))
        // pausing the game freezes physics
        rt.simulation.isPaused = true
        let before = rt.simulation.world.get(Transform.self, for: box)!.position
        rt.step(frames: 10)
        #expect(rt.simulation.world.get(Transform.self, for: box)!.position == before)
    }
}
