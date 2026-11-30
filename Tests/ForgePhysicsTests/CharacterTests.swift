// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgePhysics

private let dt: Float = 1.0 / 60
private let gravity: Float = 980

/// Mundo de teste: chão (retângulo estático) cujo topo está em y = 80, e um personagem retangular 20×40.
private struct Level {
    let space = Space()
    var player: CharacterBody
    var ground: CollisionObject

    init(characterShape: Shape2D = RectangleShape(halfExtents: Vec2(10, 20)), at origin: Vec2 = Vec2(0, 0)) {
        let space = Space()
        ground = space.addBody(.static, at: Vec2(0, 100), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(2000, 20)))])
        player = CharacterBody(space: space, at: origin, shapes: [ShapeInstance(characterShape)])
        self.space.settings = space.settings
        self.space2 = space
    }
    let space2: Space

    func rect(_ x: Float, _ y: Float, _ hx: Float, _ hy: Float, rotation: Float = 0) -> CollisionObject {
        space2.addBody(.static, at: Vec2(x, y), rotation: rotation, shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(hx, hy)))])
    }

    /// Um quadro do jogo: gravidade + `move_and_slide`.
    @discardableResult
    func step(vx: Float? = nil, gravityOn: Bool = true) -> Bool {
        if let vx { player.velocity.x = vx }
        if gravityOn { player.velocity.y += gravity * dt }
        return player.moveAndSlide(delta: dt)
    }
}

@Suite struct CharacterGroundedTests {
    @Test func fallsOntoFlatFloorAndRestsWithoutJitter() {
        let level = Level(at: Vec2(0, 0))
        var y: [Float] = []
        for _ in 0..<240 { level.step(); y.append(level.player.position.y) }
        #expect(level.player.onFloor && !level.player.onWall && !level.player.onCeiling)
        #expect(level.player.floorNormal == Vec2(0, -1))
        #expect(level.player.velocity.y == 0, "o acúmulo de gravidade zera ao tocar o chão (\(level.player.velocity))")
        // Repouso: topo do chão (80) − meia altura (20) = 60, menos até a margem (0,08).
        let rest = y.last!
        #expect(rest <= 60 && rest > 59.8, "repouso em \(rest)")
        // Sem tremor depois de pousar: variação < 0,001 nos últimos 120 quadros.
        let tail = y.suffix(120)
        #expect(tail.max()! - tail.min()! < 0.001, "tremor de \(tail.max()! - tail.min()!)")
    }

    @Test func walkingOnFlatFloorKeepsTheFloorAndTheExactSpeed() {
        let level = Level(at: Vec2(0, 59.95))
        for _ in 0..<5 { level.step() }
        let x0 = level.player.position.x
        var floorFrames = 0
        for _ in 0..<60 {
            level.step(vx: 200)
            if level.player.onFloor { floorFrames += 1 }
        }
        #expect(floorFrames == 60, "perdeu o chão em \(60 - floorFrames) quadros")
        #expect(abs((level.player.position.x - x0) - 200) < 0.01, "andou \(level.player.position.x - x0)")
        #expect(abs(level.player.position.y - level.player.position.y.rounded(.down)) >= 0)
        #expect(level.player.position.y > 59.8 && level.player.position.y <= 60)
    }

    @Test func wallStopsTheCharacterWithoutPenetrationOrJitter() {
        let level = Level(at: Vec2(0, 59.95))
        _ = level.rect(100, 20, 10, 60)       // parede com a face esquerda em x = 90
        for _ in 0..<120 { level.step(vx: 200) }
        #expect(level.player.onWall && level.player.onFloor)
        #expect(level.player.position.x <= 80 && level.player.position.x > 79.8, "x = \(level.player.position.x)")
        #expect(level.player.wallNormal == Vec2(-1, 0))
        let before = level.player.position
        for _ in 0..<60 { level.step(vx: 200) }
        #expect(abs(level.player.position.x - before.x) < 0.01 && abs(level.player.position.y - before.y) < 0.01)
    }

    @Test func jumpingIntoACeilingSetsOnCeilingAndStopsTheAscent() {
        let level = Level(at: Vec2(0, 59.95))
        _ = level.rect(0, -80, 200, 10)       // teto com a face de baixo em y = -70
        for _ in 0..<3 { level.step() }
        level.player.velocity.y = -700
        var hitCeiling = false
        for _ in 0..<30 {
            level.step()
            if level.player.onCeiling { hitCeiling = true; break }
        }
        #expect(hitCeiling)
        #expect(level.player.velocity.y >= 0, "a velocidade vertical deve deixar de subir: \(level.player.velocity.y)")
        #expect(level.player.position.y >= -50 - 0.001, "topo do personagem abaixo do teto: y = \(level.player.position.y)")
    }

    @Test func standingStillOnA30DegreeSlopeDoesNotSlideWithStopOnSlope() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // sem o chão plano: só a rampa
        // Rampa: retângulo largo girado 30°, com a superfície passando por perto de x = 0.
        let slope = level.rect(0, 140, 1000, 20, rotation: -30 * .pi / 180)    // sobe para a direita
        _ = slope
        level.player.position = Vec2(0, 60)
        for _ in 0..<120 { level.step() }
        #expect(level.player.onFloor, "não achou o chão da rampa")
        let rest = level.player.position
        for _ in 0..<300 { level.step() }
        let drift = (level.player.position - rest).length
        #expect(drift < 0.01, "deslizou \(drift) px em 5 s com floor_stop_on_slope")
        #expect(abs(level.player.floorNormal.dot(Vec2(0, -1)) - cos(30 * Float.pi / 180)) < 0.001)
    }

    @Test func withoutStopOnSlopeTheCharacterSlidesDown() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // sem o chão plano: só a rampa
        _ = level.rect(0, 140, 1000, 20, rotation: -30 * .pi / 180)
        level.player.floorStopOnSlope = false
        level.player.position = Vec2(0, 60)
        for _ in 0..<60 { level.step() }
        let rest = level.player.position
        for _ in 0..<60 { level.step() }
        #expect((level.player.position - rest).length > 5, "deveria escorregar")
    }

    @Test func walkingUpASlopeWithConstantSpeedKeepsTheSpeedAlongTheSlope() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // sem o chão plano: só a rampa
        _ = level.rect(0, 140, 3000, 20, rotation: -30 * .pi / 180)
        level.player.floorConstantSpeed = true
        level.player.position = Vec2(-100, 100)
        for _ in 0..<90 { level.step() }
        let start = level.player.position
        var floorFrames = 0
        for _ in 0..<60 {
            level.step(vx: 200)
            if level.player.onFloor { floorFrames += 1 }
        }
        let travelled = (level.player.position - start).length
        #expect(floorFrames >= 58, "no chão em \(floorFrames)/60 quadros")
        #expect(abs(travelled - 200) < 4, "com velocidade constante o deslocamento ao longo da rampa deveria ser ≈ 200, foi \(travelled)")
    }

    @Test func walkingUpASlopeWithoutConstantSpeedLosesCosineSquared() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // sem o chão plano: só a rampa
        _ = level.rect(0, 140, 3000, 20, rotation: -30 * .pi / 180)
        level.player.position = Vec2(-100, 100)
        for _ in 0..<90 { level.step() }
        let start = level.player.position
        for _ in 0..<60 { level.step(vx: 200) }
        let dx = level.player.position.x - start.x
        // O movimento (vx·dt, g·dt²) desliza ao longo da rampa: componente ao longo dela = vx·cos30° − g·dt·sin30°;
        // o deslocamento horizontal é essa componente × cos30° por quadro (a gravidade de 1 quadro entra na conta).
        let c30 = cos(30 * Float.pi / 180), s30 = sin(30 * Float.pi / 180)
        let expected = (200 * c30 - gravity * dt * s30) * c30
        #expect(abs(dx - expected) < 0.5, "dx = \(dx), esperado (200·cos30° − g·dt·sin30°)·cos30° = \(expected)")
        #expect(level.player.position.y < start.y, "devia subir")
    }

    @Test func aSlopeSteeperThanTheMaxAngleIsAWallNotAFloor() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // sem o chão plano: só a rampa
        _ = level.rect(60, 40, 400, 20, rotation: -60 * .pi / 180)      // 60° > 45°
        level.player.position = Vec2(-30, 0)
        for _ in 0..<120 { level.step(vx: 150) }
        #expect(!level.player.motionResults.contains { $0.angle(level.player.upDirection) <= level.player.floorMaxAngle })
    }

    @Test func floorSnapKeepsTheCharacterOnTheFloorWhenWalkingDownAStepSmallerThanTheSnapLength() {
        for (snap, expectLost) in [(Float(1), false), (Float(0), true)] {
            let level = Level(at: Vec2(0, 59.95))
            level.player.floorSnapLength = snap
            // Degrau de 0,9 px para baixo em x = 100: o chão novo tem o topo em y = 80,9 (a gravidade de 1 quadro move só 0,27 px).
            level.ground.transform.origin = Vec2(-1900, 100)                         // chão antigo termina em x = 100
            let lower = level.rect(1100, 100.9, 1000, 20)                              // chão novo começa em x = 100
            _ = lower
            for _ in 0..<5 { level.step() }
            var lost = 0
            for _ in 0..<60 {
                level.step(vx: 200)
                if !level.player.onFloor { lost += 1 }
            }
            #expect((lost > 0) == expectLost, "snap \(snap): perdeu o chão em \(lost) quadros")
        }
    }

    @Test func cancelSlidingKeepsTheTravelAlongTheMotionWhenRecoveringFromAShallowPenetration() {
        let level = Level(at: Vec2(0, 59.99))                  // 0,01 px de folga: menor que a margem de 0,08
        level.player.position = Vec2(0, 59.99)
        var parameters = MotionParameters(from: level.player.body.transform, motion: Vec2(10, 0), margin: 0.08)
        parameters.recoveryAsCollision = true
        var without = MotionResult(), with = MotionResult()
        level.player.moveAndCollide(parameters, &without, testOnly: true, cancelSliding: false)
        level.player.moveAndCollide(parameters, &with, testOnly: true, cancelSliding: true)
        #expect(without.travel.y < -0.001, "sem cancelar, a recuperação empurra para cima: \(without.travel)")
        #expect(with.travel.y == 0 && abs(with.travel.x - 10) < 0.001, "cancelando, o movimento segue só o pedido: \(with.travel)")
    }

    @Test func walkingOffALedgeLeavesTheFloorAndFalls() {
        let level = Level(at: Vec2(0, 59.95))
        level.ground.transform.origin = Vec2(-1980, 100)       // chão termina em x = 40
        for _ in 0..<5 { level.step() }
        var left = false
        for _ in 0..<60 {
            level.step(vx: 200)
            if !level.player.onFloor { left = true }
        }
        #expect(left)
        #expect(level.player.position.y > 100, "caiu: y = \(level.player.position.y)")
    }
}

@Suite struct CharacterPlatformTests {
    private func moving(_ level: Level, velocity: Vec2, x: Float = 0, y: Float = 100) -> CollisionObject {
        let p = level.space2.addBody(.kinematic, at: Vec2(x, y), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(100, 10)))])
        p.linearVelocity = velocity
        return p
    }

    /// Um quadro com plataformas: o jogador age primeiro; depois o servidor integra os corpos cinemáticos.
    @discardableResult
    private func frame(_ level: Level, _ platform: CollisionObject, vx: Float = 0) -> Float {
        level.step(vx: vx)
        let gap = (platform.transform.origin.y - 10) - (level.player.position.y + 20)    // antes de o servidor mover a plataforma
        platform.transform.origin += platform.linearVelocity * dt
        return gap
    }

    @Test func aHorizontalPlatformCarriesTheCharacter() {
        let level = Level(at: Vec2(0, 0))
        level.ground.transform.origin = Vec2(0, 1000)          // tira o chão do caminho
        let platform = moving(level, velocity: Vec2(100, 0), y: 100)      // topo em y = 90
        level.player.position = Vec2(0, 69.9)
        for _ in 0..<10 { frame(level, platform) }
        let x0 = level.player.position.x
        for _ in 0..<120 { frame(level, platform) }
        let carried = level.player.position.x - x0
        #expect(level.player.onFloor)
        #expect(abs(carried - 200) < 2, "a plataforma andou 200 px em 2 s; o personagem foi levado por \(carried)")
        #expect(abs(level.player.platformVelocity.x - 100) < 0.001)
    }

    @Test func aVerticalPlatformKeepsTheCharacterOnTopWhileRisingAndFalling() {
        for direction: Float in [-1, 1] {
            let level = Level(at: Vec2(0, 0))
            level.ground.transform.origin = Vec2(0, 5000)
            let platform = moving(level, velocity: Vec2(0, 60 * direction), y: 100)
            level.player.position = Vec2(0, 69.9)
            for _ in 0..<5 { frame(level, platform) }
            var offFloor = 0
            var gaps: [Float] = []
            for _ in 0..<120 {
                gaps.append(frame(level, platform))
                if !level.player.onFloor { offFloor += 1 }
            }
            #expect(offFloor == 0, "direção \(direction): saiu do chão em \(offFloor) quadros")
            #expect(gaps.allSatisfy { $0 >= -0.2 && $0 < 0.5 }, "direção \(direction): folga entre pés e plataforma de \(gaps.min()!) a \(gaps.max()!)")
        }
    }

    @Test func leavingAMovingPlatformKeepsItsVelocity() {
        let level = Level(at: Vec2(0, 0))
        level.ground.transform.origin = Vec2(0, 5000)
        let platform = moving(level, velocity: Vec2(100, 0), y: 100)
        level.player.position = Vec2(0, 69.9)
        for _ in 0..<30 { frame(level, platform) }
        level.player.velocity.y = -300                 // pula
        frame(level, platform)
        #expect(!level.player.onFloor)
        #expect(abs(level.player.velocity.x - 100) < 0.001, "ao sair, soma a velocidade da plataforma (platform_on_leave padrão): \(level.player.velocity)")
    }
}

@Suite struct CharacterOneWayTests {
    private func oneWayPlatform(_ level: Level, y: Float = 20) -> CollisionObject {
        var shape = ShapeInstance(RectangleShape(halfExtents: Vec2(100, 5)))
        shape.oneWay = true
        shape.oneWayMargin = 1
        return level.space2.addBody(.static, at: Vec2(0, y), shapes: [shape])
    }

    @Test func landsOnTopWhenFallingFromAbove() {
        let level = Level(at: Vec2(0, -100))
        _ = oneWayPlatform(level)                     // topo em y = 15
        for _ in 0..<120 { level.step() }
        #expect(level.player.onFloor)
        #expect(level.player.position.y <= -5 && level.player.position.y > -5.2, "y = \(level.player.position.y)")
    }

    @Test func passesThroughFromBelowWhenJumping() {
        let level = Level(at: Vec2(0, 59.95))
        _ = oneWayPlatform(level)                     // corpo entre y = 15 e 25; jogador abaixo, no chão
        for _ in 0..<3 { level.step() }
        level.player.velocity.y = -700
        var minY: Float = 1000
        var hitCeiling = false
        for _ in 0..<150 {
            level.step()
            minY = min(minY, level.player.position.y)
            if level.player.onCeiling { hitCeiling = true }
        }
        #expect(!hitCeiling, "uma plataforma unilateral não pode bater na cabeça de quem pula por baixo")
        #expect(minY < 0, "deveria atravessar para cima (y mínimo = \(minY))")
        #expect(level.player.onFloor && level.player.position.y < 0, "e pousar em cima dela depois: y = \(level.player.position.y)")
    }

    @Test func doesNotBlockSidewaysMotion() {
        let level = Level(at: Vec2(-150, 0))
        _ = oneWayPlatform(level, y: 0)               // o jogador está na altura da plataforma, vindo do lado
        level.ground.transform.origin = Vec2(0, 5000)
        level.player.velocity = .zero
        for _ in 0..<120 { level.step(vx: 200, gravityOn: false) }
        #expect(level.player.position.x > 100, "atravessou lateralmente: x = \(level.player.position.x)")
    }
}
