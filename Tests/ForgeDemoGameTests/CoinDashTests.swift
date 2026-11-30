// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
import ForgeCore
import ForgeInput
import ForgeScene
import ForgeTesting
@testable import ForgeDemoGame
@testable import ForgeRender

@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"), .serialized)
struct CoinDashTests {
    private func make() throws -> (GameRuntime, OffscreenContext) {
        let ctx = try #require(OffscreenContext())
        let rt = try GameRuntime(device: ctx.device)
        #expect(try CoinDash.setUp(rt).isEmpty, "a fase carrega sem diagnósticos")
        return (rt, ctx)
    }
    private func pos(_ rt: GameRuntime, _ id: String) -> SIMD2<Float> { rt.simulation.world.get(Transform.self, for: rt.scenes.entity(id)!)!.position }
    private func press(_ rt: GameRuntime, _ key: PhysicalKey, _ down: Bool) { rt.inputBuffer.push(.key(physical: key, pressed: down, echo: false, modifiers: [])) }

    @Test func theLevelLoadsAndThePlayerSettlesOnTheGround() throws {
        let (rt, _) = try make()
        rt.step(frames: 90)
        let p = pos(rt, "player")
        #expect(abs(p.y - 152) < 2, "pousa no chão (topo em 160, meia altura 8: y ≈ 152; veio \(p.y))")
        #expect(abs(p.x - 30) < 1, "sem deriva")
        #expect(CoinDash.coins(in: rt) == 0)
    }

    @Test func arrowKeysWalk() throws {
        let (rt, _) = try make()
        rt.step(frames: 90)
        press(rt, .right, true)
        rt.step(frames: 30)
        #expect(pos(rt, "player").x > 30 + 40, "andou para a direita (x = \(pos(rt, "player").x))")
        press(rt, .right, false)
        rt.step(frames: 20)
        let stopped = pos(rt, "player").x
        rt.step(frames: 10)
        #expect(abs(pos(rt, "player").x - stopped) < 1, "soltou a tecla: para (atrito zero, velocidade setada)")
        press(rt, .left, true)
        rt.step(frames: 30)
        #expect(pos(rt, "player").x < stopped - 40, "A/seta esquerda volta")
    }

    @Test func spaceJumpsOnlyFromTheGround() throws {
        let (rt, _) = try make()
        rt.step(frames: 90)                        // x = 30: nada acima do jogador
        let groundY = pos(rt, "player").y
        press(rt, .space, true)
        var apex = groundY
        for _ in 0..<40 { rt.step(frames: 1); apex = min(apex, pos(rt, "player").y) }
        #expect(apex < groundY - 35, "subiu no pulo (apex a \(groundY - apex) px)")
        press(rt, .space, false)
        rt.step(frames: 90)
        #expect(abs(pos(rt, "player").y - groundY) < 2, "voltou ao chão")
        // no ar, segurar espaço não acrescenta impulso: a velocidade vertical só cresce (gravidade)
        press(rt, .space, true)
        rt.step(frames: 12)
        let body = try #require(rt.physics.body(for: rt.scenes.entity("player")!))
        let v1 = body.linearVelocity.y
        rt.step(frames: 4)
        #expect(body.linearVelocity.y > v1, "sem pulo duplo")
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
        #expect(rt.simulation.world.get(Text.self, for: hud)?.text == "Moedas: 1")
        #expect(!rt.simulation.world.isAlive(rt.scenes.entity("coin1")!), "a moeda some")
        #expect(rt.simulation.world.count(of: ParticleEmitter.self) == 1, "estouro de partículas")
        // o estouro desenha por cima do mundo
        let img = try ctx.render(width: 640, height: 360) { rt.encode(viewport: (640, 360), into: $0) }.image!
        #expect(img.pixels.contains { $0 != 0 })
        rt.step(frames: 90)                                   // 1,5 s: as partículas expiram sozinhas
        #expect(rt.simulation.world.count(of: ParticleEmitter.self) == 0)
        teleport(to: "coin2"); rt.step(frames: 2)
        teleport(to: "coin3"); rt.step(frames: 2)
        #expect(CoinDash.coins(in: rt) == 3 && rt.simulation.world.get(Text.self, for: hud)?.text == "Fase completa!")
    }

    @Test func theWholeSceneRendersWithTheStretchPolicy() throws {
        let (rt, ctx) = try make()
        rt.step(frames: 90)
        // janela 640×360 (2× o jogo 320×180): jogador azul perto de (30, 142) × 2
        let img = try ctx.render(width: 640, height: 360) { rt.encode(viewport: (640, 360), into: $0) }.image!
        #expect(img[60, 304] == .init(r: 60, g: 140, b: 255), "o jogador (12×16 → 24×32 px na janela, centro em (60, 304))")
        #expect(img[300, 345] == .init(r: 70, g: 170, b: 90), "o chão verde")
        // e o HUD (texto) aparece no canto da tela: algum pixel claro nas primeiras linhas, à esquerda
        var lit = 0
        for y in 0..<40 { for x in 0..<200 where img[x, y].r > 150 && img[x, y].g > 150 && img[x, y].b > 150 { lit += 1 } }
        #expect(lit > 20, "texto do placar visível (\(lit) pixels claros)")
    }
}
