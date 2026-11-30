// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeInput
import ForgeScene
import ForgeTesting
@testable import ForgeDemoGame
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requires a Metal GPU"), .serialized)
struct CoinDashTests {
    private func make() throws -> (GameRuntime, OffscreenContext) {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        #expect(try CoinDash.setUp(rt).isEmpty, "the level loads without diagnostics")
        return (rt, ctx)
    }
    private func pos(_ rt: GameRuntime, _ id: String) -> SIMD2<Float> { rt.simulation.world.get(Transform.self, for: rt.scenes.entity(id)!)!.position }
    private func press(_ rt: GameRuntime, _ key: PhysicalKey, _ down: Bool) { rt.inputBuffer.push(.key(physical: key, pressed: down, echo: false, modifiers: [])) }

    @Test func theLevelLoadsAndThePlayerSettlesOnTheGround() throws {
        let (rt, _) = try make()
        rt.step(frames: 90)
        let p = pos(rt, "player")
        #expect(abs(p.y - 152) < 2, "rests on the ground (top at 160, half height 8: y ≈ 152; got \(p.y))")
        #expect(abs(p.x - 30) < 1, "no drift")
        #expect(CoinDash.coins(in: rt) == 0)
    }

    @Test func arrowKeysWalk() throws {
        let (rt, _) = try make()
        rt.step(frames: 90)
        press(rt, .right, true)
        rt.step(frames: 30)
        #expect(pos(rt, "player").x > 30 + 40, "walked right (x = \(pos(rt, "player").x))")
        press(rt, .right, false)
        rt.step(frames: 20)
        let stopped = pos(rt, "player").x
        rt.step(frames: 10)
        #expect(abs(pos(rt, "player").x - stopped) < 1, "key released: stops (zero friction, velocity set)")
        press(rt, .left, true)
        rt.step(frames: 30)
        #expect(pos(rt, "player").x < stopped - 40, "A/left arrow walks back")
    }

    @Test func spaceJumpsOnlyFromTheGround() throws {
        let (rt, _) = try make()
        rt.step(frames: 90)                        // x = 30: nothing above the player
        let groundY = pos(rt, "player").y
        press(rt, .space, true)
        var apex = groundY
        for _ in 0..<40 { rt.step(frames: 1); apex = min(apex, pos(rt, "player").y) }
        #expect(apex < groundY - 35, "rose during the jump (apex \(groundY - apex) px up)")
        press(rt, .space, false)
        rt.step(frames: 90)
        #expect(abs(pos(rt, "player").y - groundY) < 2, "back on the ground")
        // Holding space in the air adds no impulse: vertical velocity only grows (gravity).
        press(rt, .space, true)
        rt.step(frames: 12)
        let body = try #require(rt.physics.body(for: rt.scenes.entity("player")!))
        let v1 = body.linearVelocity.y
        rt.step(frames: 4)
        #expect(body.linearVelocity.y > v1, "no double jump")
    }

    @Test func collectingCoinsUpdatesTheHUDSpawnsParticlesAndFinishesTheLevel() throws {
        let (rt, ctx) = try make()
        rt.step(frames: 60)
        func teleport(to coin: String) {
            var t = rt.simulation.world.get(Transform.self, for: rt.scenes.entity("player")!)!
            t.position = pos(rt, coin)
            rt.simulation.world.insert(t, to: rt.scenes.entity("player")!)
        }
        teleport(to: "coin1")
        rt.step(frames: 2)
        #expect(CoinDash.coins(in: rt) == 1)
        let hud = try #require(rt.scenes.entity("hud"))
        #expect(rt.simulation.world.get(Text.self, for: hud)?.text == "Coins: 1")
        #expect(!rt.simulation.world.isAlive(rt.scenes.entity("coin1")!), "the coin disappears")
        #expect(rt.simulation.world.count(of: ParticleEmitter.self) == 1, "particle burst")
        // the burst draws over the world
        let img = try ctx.render(width: 640, height: 360) { rt.encode(viewport: (640, 360), into: $0) }.image!
        #expect(img.pixels.contains { $0 != 0 })
        rt.step(frames: 90)                                   // 1.5 s: the particles expire on their own
        #expect(rt.simulation.world.count(of: ParticleEmitter.self) == 0)
        teleport(to: "coin2"); rt.step(frames: 2)
        teleport(to: "coin3"); rt.step(frames: 2)
        #expect(CoinDash.coins(in: rt) == 3 && rt.simulation.world.get(Text.self, for: hud)?.text == "Level complete!")
    }

    @Test func theWholeSceneRendersWithTheStretchPolicy() throws {
        let (rt, ctx) = try make()
        rt.step(frames: 90)
        // 640×360 window (2× the 320×180 game): blue player near (30, 142) × 2
        let img = try ctx.render(width: 640, height: 360) { rt.encode(viewport: (640, 360), into: $0) }.image!
        #expect(img[60, 304] == .init(r: 60, g: 140, b: 255), "the player (12×16 → 24×32 px in the window, centered at (60, 304))")
        #expect(img[300, 345] == .init(r: 70, g: 170, b: 90), "the green ground")
        // The HUD text shows in the top-left corner: some light pixels in the first rows.
        var lit = 0
        for y in 0..<40 { for x in 0..<200 where img[x, y].r > 150 && img[x, y].g > 150 && img[x, y].b > 150 { lit += 1 } }
        #expect(lit > 20, "scoreboard text visible (\(lit) light pixels)")
    }
}
