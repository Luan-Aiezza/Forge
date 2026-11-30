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

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        rt.step(frames: 30)   // 0,5 s a 60 px/s = 30 px
        let hero = try #require(rt.scenes.entity("hero"))
        #expect(abs((rt.simulation.world.get(Transform.self, for: hero)?.position.x ?? 0) - 40) < 1e-3)
        let img = try ctx.render(width: 64, height: 64) { enc in rt.encode(viewport: (64, 64), into: enc) }.image!
        #expect(img[40, 20] == .init(r: 255, g: 0, b: 0) && img[10, 20] == .init(r: 0, g: 0, b: 0), "o sprite andou de x=10 para x=40")
        // a mesma sequência dá o mesmo resultado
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
        #expect(rt.simulation.world.isAlive(hud), "a entidade persistente atravessa a troca de cena")
        #expect(rt.simulation.world.count(of: Sprite.self) == 0)
        rt.load(try SceneFile.read(Array(level.utf8)))
        rt.step(frames: 60)
        _ = rt.scenes.reload(in: &rt.simulation.world)
        let hero = try #require(rt.scenes.entity("hero"))
        #expect(rt.simulation.world.get(Transform.self, for: hero)?.position == SIMD2(10, 20), "recarregar volta ao arquivo")
    }

    @Test func workEnqueuedFromAnotherThreadRunsOnTheLoop() throws {
        let rt = try makeRuntime()
        rt.load(try SceneFile.read(Array(level.utf8)))
        let done = DispatchSemaphore(value: 0)
        Thread { rt.enqueue { $0.simulation.isPaused = true }; done.signal() }.start()
        done.wait()
        #expect(rt.simulation.isPaused == false, "ainda não: só o loop aplica")
        rt.step(frames: 1)
        #expect(rt.simulation.isPaused == true)
    }

    @Test func realTimeAdvanceUsesTheFixedStepClock() throws {
        let rt = try makeRuntime()
        rt.load(try SceneFile.read(Array(level.utf8)))
        var steps = 0
        for _ in 0..<30 { steps += rt.tick(realDelta: 1.0 / 30).physicsSteps }   // 1 s de tempo real a 30 quadros/s
        #expect((59...61).contains(steps), "1 s de tempo real = ≈60 passos fixos de 60 Hz (vieram \(steps))")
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

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(rt.simulation.world.get(Transform.self, for: hero)?.position.y == 120, "o `update` do quadro seguinte ao evento vê o justPressed")
        rt.step(frames: 3)
        #expect(rt.simulation.world.get(Transform.self, for: hero)?.position.y == 120, "justPressed vale uma vez só, mesmo com a tecla segurada")
        #expect(rt.input.isPressed("go"))
        rt.inputBuffer.push(.focus(false))
        rt.step(frames: 1)
        #expect(!rt.input.isPressed("go"), "perder o foco solta as teclas")
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(abs(rt.elapsed - 2) < 1e-6, "30 passos de 1/30 s com escala 2 = 2 s de jogo")
        // cena principal ausente vira diagnóstico, não crash
        let rt2 = try GameRuntime(device: ctx.device)
        var bad = ProjectSettings(); bad.mainScene = AssetRef(path: "nao/existe.forge.json")
        #expect(rt2.apply(bad).first?.severity == .error)
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct StretchRenderTests {
    @Test func keepAspectLetterboxesAndScalesTheGame() throws {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        rt.renderer.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        var settings = ProjectSettings()
        settings.stretch = StretchPolicy(mode: .canvasItems, aspect: .keep, baseSize: SIMD2(32, 16))
        rt.apply(settings)
        var s = Sprite(); s.texture = AssetRef(path: "red.png"); s.size = SIMD2(8, 8)
        _ = rt.simulation.world.spawn(Transform(position: SIMD2(16, 8)), s)         // centro do jogo 32×16
        let img = try ctx.render(width: 64, height: 64) { rt.encode(viewport: (64, 64), into: $0) }.image!
        // janela 64×64, jogo 2:1 → faixa 64×32 centralizada (y de 16 a 48); escala 2: o sprite de 8 vira 16 no centro (32,32)
        #expect(img[32, 32] == .init(r: 255, g: 0, b: 0) && img[25, 25] == .init(r: 255, g: 0, b: 0) && img[38, 38] == .init(r: 255, g: 0, b: 0))
        #expect(img[22, 32] == .init(r: 0, g: 0, b: 0) && img[42, 32] == .init(r: 0, g: 0, b: 0), "fora do sprite")
        // sem política, o mesmo mundo é desenhado em pixels da janela
        let plain = try GameRuntime(device: ctx.device)
        plain.renderer.register("red.png", .solid(SIMD4(255, 0, 0, 255)))
        _ = plain.simulation.world.spawn(Transform(position: SIMD2(16, 8)), s)
        let img2 = try ctx.render(width: 64, height: 64) { plain.encode(viewport: (64, 64), into: $0) }.image!
        #expect(img2[16, 8] == .init(r: 255, g: 0, b: 0) && img2[32, 32] == .init(r: 0, g: 0, b: 0))
    }
}

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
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
        #expect(abs(y - 20) < 1.5, "a caixa pousou no chão (centro ≈ 20; veio \(y))")
        let img = try ctx.render(width: 32, height: 32) { rt.encode(viewport: (32, 32), into: $0) }.image!
        #expect(img[16, 20] == .init(r: 255, g: 0, b: 0), "e é desenhada onde pousou")
        #expect(img[16, 4] == .init(r: 0, g: 0, b: 0))
        // pausar o jogo congela a física
        rt.simulation.isPaused = true
        let before = rt.simulation.world.get(Transform.self, for: box)!.position
        rt.step(frames: 10)
        #expect(rt.simulation.world.get(Transform.self, for: box)!.position == before)
    }
}
