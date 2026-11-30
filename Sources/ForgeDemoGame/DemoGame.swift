// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeInput
import ForgeMath
import ForgeRender
import ForgeScene
import Metal

/// "Coin Dash": plataforma curta feita só com o Forge (4.1) — cena em `.forge.json`, física, entrada por ações,
/// partículas, texto, câmera que segue o jogador e uma política de stretch 320×180.
public enum CoinDash {
    /// A fase como arquivo de cena (poderia ser um `.forge.json` no disco; fica aqui para o demo não depender de recursos).
    public static let level = """
    {"kind":"scene","version":1,"name":"CoinDash","entities":[
      {"id":"camera","components":{"transform":{"position":[160,90]},"camera":{"current":true}}},
      {"id":"hud","name":"Placar","parent":"camera","components":{"transform":{"position":[-150,-84]},"text":{"text":"Moedas: 0","size":12,"z":100}}},
      {"id":"ground","components":{"transform":{"position":[160,170]},"collider":{"size":[640,20]},"sprite":{"texture":{"path":"ground"},"size":[640,20]}}},
      {"id":"wallL","components":{"transform":{"position":[-5,90]},"collider":{"size":[10,400]}}},
      {"id":"wallR","components":{"transform":{"position":[325,90]},"collider":{"size":[10,400]}}},
      {"id":"plat1","components":{"transform":{"position":[100,125]},"collider":{"size":[60,8]},"sprite":{"texture":{"path":"ground"},"size":[60,8]}}},
      {"id":"plat2","components":{"transform":{"position":[220,95]},"collider":{"size":[60,8]},"sprite":{"texture":{"path":"ground"},"size":[60,8]}}},
      {"id":"player","name":"Jogador","components":{"transform":{"position":[30,140]},"sprite":{"texture":{"path":"player"},"size":[12,16],"z":10},
        "collider":{"size":[12,16]},"rigidBody":{"lockRotation":true,"friction":0,"restitution":0}}},
      {"id":"coin1","components":{"transform":{"position":[100,108]},"sprite":{"texture":{"path":"coin"},"size":[8,8],"z":5}}},
      {"id":"coin2","components":{"transform":{"position":[220,78]},"sprite":{"texture":{"path":"coin"},"size":[8,8],"z":5}}},
      {"id":"coin3","components":{"transform":{"position":[290,148]},"sprite":{"texture":{"path":"coin"},"size":[8,8],"z":5}}}
    ]}
    """

    /// Componente do jogo (não precisa de macro: não é editado no inspetor).
    struct Expires: Component { var seconds: Float }
    /// Estado do jogo, guardado no mundo (nada de globais): vive na entidade do placar.
    public struct Score: Component, Equatable { public var coins = 0; public var total = 3 }

    public static let speed: Float = 110
    public static let jumpSpeed: Float = 420

    /// Texturas procedurais (o demo não traz imagens).
    static func textures() -> [String: TextureData] {
        [
            "player": .solid(SIMD4(60, 140, 255, 255), width: 1, height: 1),
            "coin": .solid(SIMD4(255, 210, 40, 255)),
            "ground": .solid(SIMD4(70, 170, 90, 255)),
        ]
    }

    /// Configura o runtime: ações de entrada, texturas, projeto e sistemas do jogo, e carrega a fase.
    @discardableResult
    public static func setUp(_ runtime: GameRuntime) throws -> [Diagnostic] {
        for (path, data) in textures() { runtime.renderer.register(path, data) }
        var project = ProjectSettings()
        project.stretch = StretchPolicy(mode: .canvasItems, aspect: .keep, baseSize: SIMD2(320, 180))
        project.clearColor = SIMD4(0.1, 0.12, 0.2, 1)
        runtime.apply(project)
        runtime.defineAction("left", ActionDefinition([.key(.left), .key(.a), .gamepadAxis(.leftX, direction: -1)]))
        runtime.defineAction("right", ActionDefinition([.key(.right), .key(.d), .gamepadAxis(.leftX, direction: 1)]))
        runtime.defineAction("jump", ActionDefinition([.key(.space), .key(.up), .gamepadButton(.a)]))
        let diagnostics = runtime.load(try SceneFile.read(Array(level.utf8)))
        if let hud = runtime.scenes.entity("hud") { runtime.simulation.world.insert(Score(), to: hud) }
        runtime.simulation.fixedSchedule.add(ClosureSystem { [unowned runtime] world, dt in control(runtime, &world, dt) })
        runtime.simulation.updateSchedule.add(ClosureSystem { [unowned runtime] world, dt in collect(runtime, &world, dt) })
        return diagnostics
    }

    // MARK: sistemas

    /// Movimento horizontal por velocidade e pulo só com o jogador apoiado (velocidade vertical ≈ 0).
    static func control(_ rt: GameRuntime, _ world: inout World, _ dt: Double) {
        guard let player = rt.scenes.entity("player"), let body = rt.physics.body(for: player) else { return }
        let dir = rt.input.strength("right") - rt.input.strength("left")
        var v = body.linearVelocity
        v.x = dir * speed
        if rt.input.isPressed("jump"), abs(v.y) < 2 { v.y = -jumpSpeed }
        if v != body.linearVelocity { rt.physics.setVelocity(of: player, v) }   // acorda o corpo se ele estiver dormindo
        // câmera segue o jogador, presa à fase
        if let cam = rt.scenes.entity("camera"), var t = world.get(Transform.self, for: cam), let p = world.get(Transform.self, for: player) {
            t.position.x = min(max(p.position.x, 160), 160)   // a fase cabe numa tela: câmera fixa (troque o intervalo ao crescer a fase)
            t.position.y = 90
            world.insert(t, to: cam)
        }
    }

    /// Coleta moedas por proximidade, atualiza o placar e solta partículas que somem sozinhas.
    static func collect(_ rt: GameRuntime, _ world: inout World, _ dt: Double) {
        guard let player = rt.scenes.entity("player"), let p = world.get(Transform.self, for: player)?.position else { return }
        var taken: [(Entity, SIMD2<Float>)] = []
        for (id, e) in rt.scenes.loaded.entityByID where id.hasPrefix("coin") && world.isAlive(e) {
            if let c = world.get(Transform.self, for: e)?.position, (c - p).lengthSquared < 14 * 14 { taken.append((e, c)) }
        }
        for (coin, at) in taken.sorted(by: { $0.0.index < $1.0.index }) {
            world.destroy(coin)
            var burst = ParticleEmitter()
            burst.birthRate = 200; burst.maxParticles = 12; burst.lifetime = 0.4; burst.speed = 60; burst.speedRange = 30
            burst.angleRange = .pi; burst.startColor = SIMD4(1, 0.85, 0.2, 1); burst.alphaSpeed = -2.5
            _ = world.spawn(Transform(position: at), burst, Expires(seconds: 1))
            if let hud = rt.scenes.entity("hud"), var score = world.get(Score.self, for: hud), var text = world.get(Text.self, for: hud) {
                score.coins += 1
                text.text = score.coins == score.total ? "Fase completa!" : "Moedas: \(score.coins)"
                world.insert(score, to: hud)
                world.insert(text, to: hud)
            }
        }
        world.update(Expires.self) { _, x in x.seconds -= Float(dt) }
        var expired: [Entity] = []
        world.forEach(Expires.self) { e, x in if x.seconds <= 0 { expired.append(e) } }
        for e in expired { world.destroy(e) }
    }

    /// Moedas coletadas no runtime dado.
    public static func coins(in runtime: GameRuntime) -> Int {
        runtime.scenes.entity("hud").flatMap { runtime.simulation.world.get(Score.self, for: $0)?.coins } ?? 0
    }
}
