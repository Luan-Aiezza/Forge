// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgePhysics

private let dt: Float = 1.0 / 60

private func box(_ space: Space, x: Float, y: Float, half: Float = 20, mass: Float = 1, rotation: Float = 0) -> CollisionObject {
    let b = space.addBody(.rigid, at: Vec2(x, y), rotation: rotation, shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(half, half)))])
    b.mass = mass
    return b
}

private func makeFloor(_ space: Space, y: Float = 100, rotation: Float = 0, x: Float = 0) -> CollisionObject {
    space.addBody(.static, at: Vec2(x, y), rotation: rotation, shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(2000, 20)))])
}

@Suite struct RigidStackTests {
    @Test func aSingleBoxLandsRestsAndFallsAsleep() {
        let space = Space()
        _ = makeFloor(space)                                  // topo em y = 80
        let b = box(space, x: 0, y: 0)
        var asleepAt: Int?
        for frame in 0..<600 {
            space.step(dt)
            if asleepAt == nil, !b.active { asleepAt = frame }
        }
        // Repouso: a base afunda até `contact_max_allowed_penetration` (0,3) no chão, então o centro fica entre 60 e 60,3.
        #expect(b.transform.origin.y >= 59.99 && b.transform.origin.y <= 60.31, "y = \(b.transform.origin.y)")
        #expect(abs(b.transform.origin.x) < 0.01 && abs(b.rotation) < 0.001)
        #expect(asleepAt != nil && asleepAt! < 300, "dormiu no quadro \(String(describing: asleepAt))")
    }

    @Test(arguments: [3, 5, 8])
    func aStackOfBoxesStaysStandingAndAsleep(count: Int) {
        let space = Space()
        _ = makeFloor(space)
        let boxes = (0..<count).map { box(space, x: 0, y: 60 - Float($0) * 40) }       // já encostadas
        var maxDrift: Float = 0, maxTilt: Float = 0
        for _ in 0..<900 {
            space.step(dt)
            for b in boxes {
                maxDrift = max(maxDrift, abs(b.transform.origin.x))
                maxTilt = max(maxTilt, abs(b.rotation))
            }
        }
        // Altura total: cada contato pode penetrar até contact_max_allowed_penetration (0,3).
        let top = boxes.last!.transform.origin.y
        let expectedTop = 60 - Float(count - 1) * 40
        #expect(top >= expectedTop - 0.01 && top <= expectedTop + 0.35 * Float(count), "topo em \(top), esperado ≈ \(expectedTop)")
        #expect(maxDrift < 2, "deriva horizontal de \(maxDrift) px")
        #expect(maxTilt < 0.02, "inclinou \(maxTilt) rad")
        #expect(boxes.allSatisfy { !$0.active }, "toda a pilha deveria dormir depois de 15 s")
        #expect(boxes.allSatisfy { $0.linearVelocity.length < 2 })
    }

    @Test func aStackDroppedFromAFewPixelsSettlesWithoutExploding() {
        let space = Space()
        _ = makeFloor(space)
        let boxes = (0..<5).map { box(space, x: 0, y: 55 - Float($0) * 48) }        // 8 px de vão entre cada
        var maxSpeed: Float = 0
        for _ in 0..<900 {
            space.step(dt)
            for b in boxes { maxSpeed = max(maxSpeed, b.linearVelocity.length) }
        }
        #expect(boxes.allSatisfy { abs($0.transform.origin.x) < 1 }, "caiu de lado")
        #expect(maxSpeed < 600, "velocidade máxima \(maxSpeed)")
        let gaps = zip(boxes, boxes.dropFirst()).map { $1.transform.origin.y - $0.transform.origin.y }
        #expect(gaps.allSatisfy { $0 < -39.5 && $0 > -40.4 }.self || gaps.allSatisfy { abs(abs($0) - 40) < 0.5 }, "vãos \(gaps)")
        #expect(boxes.allSatisfy { !$0.active })
    }

    @Test func aBoxOnASlopeWithFrictionStaysAndWithoutFrictionSlides() {
        for (friction, shouldSlide) in [(Float(1), false), (Float(0), true)] {
            let space = Space()
            let slope = makeFloor(space, y: 140, rotation: -20 * .pi / 180)           // 20°: tan = 0,36
            slope.friction = friction
            let b = box(space, x: 0, y: 0)
            b.friction = friction
            for _ in 0..<120 { space.step(dt) }
            let rest = b.transform.origin
            for _ in 0..<120 { space.step(dt) }
            let moved = (b.transform.origin - rest).length
            #expect((moved > 20) == shouldSlide, "atrito \(friction): moveu \(moved) px em 2 s")
        }
    }

    @Test func aBouncyBallReboundsWithTheRestitutionRatio() {
        let space = Space()
        let ground = makeFloor(space)
        ground.bounce = 0            // o Godot SOMA as restituições dos dois corpos (limitada a 1): 0,5 + 0,5 seria 1
        let ball = space.addBody(.rigid, at: Vec2(0, -300), shapes: [ShapeInstance(CircleShape(radius: 10))])
        ball.bounce = 0.5
        ball.friction = 0
        // Altura de queda 370 px até o chão (topo 80 − raio 10 = 70): v = √(2·g·h).
        var minVy: Float = 0, apexAfterBounce: Float = 1e9, bounced = false
        var lastVy: Float = 0
        for _ in 0..<400 {
            space.step(dt)
            if ball.linearVelocity.y < 0 && lastVy >= 0 && !bounced { bounced = true }
            if bounced { apexAfterBounce = min(apexAfterBounce, ball.transform.origin.y) }
            minVy = min(minVy, ball.linearVelocity.y)
            lastVy = ball.linearVelocity.y
        }
        #expect(bounced)
        // Com restituição 0,5 a velocidade de saída é metade da de chegada, logo a altura do pulo é 1/4 da queda.
        let drop: Float = 70 - (-300)
        let reboundHeight = 70 - apexAfterBounce
        #expect(abs(reboundHeight - drop * 0.25) < drop * 0.08, "queda \(drop), pulo \(reboundHeight), esperado ≈ \(drop * 0.25)")
    }

    @Test func aMovedKinematicPlatformCarriesARigidBoxWithFriction() {
        let space = Space()
        let platform = space.addBody(.kinematic, at: Vec2(0, 100), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(300, 10)))])
        let b = box(space, x: 0, y: 60)
        platform.constantLinearVelocity = .zero
        for frame in 0..<30 { _ = frame; space.step(dt) }
        let x0 = b.transform.origin.x
        for _ in 0..<120 {
            var target = platform.transform
            target.origin.x += 100 * dt
            platform.kinematicTarget = target
            space.step(dt)
        }
        #expect(abs((b.transform.origin.x - x0) - 200) < 15, "a plataforma andou 200 px; a caixa acompanhou \(b.transform.origin.x - x0)")
    }
}

@Suite struct RigidCollisionPhysicsTests {
    private func world() -> Space {
        let space = Space()
        space.settings.gravity = .zero
        space.settings.defaultLinearDamp = 0
        space.settings.defaultAngularDamp = 0
        return space
    }

    private func ball(_ space: Space, x: Float, vx: Float, mass: Float = 1, bounce: Float) -> CollisionObject {
        let b = space.addBody(.rigid, at: Vec2(x, 0), shapes: [ShapeInstance(CircleShape(radius: 10))])
        b.mass = mass; b.linearVelocity = Vec2(vx, 0); b.bounce = bounce; b.friction = 0; b.canSleep = false
        return b
    }

    @Test func aHeadOnElasticCollisionOfEqualMassesExchangesTheVelocities() {
        let space = world()
        let a = ball(space, x: 0, vx: 200, bounce: 0.5), b = ball(space, x: 100, vx: 0, bounce: 0.5)    // 0,5 + 0,5 = 1
        for _ in 0..<60 { space.step(dt) }
        #expect(abs(a.linearVelocity.x) < 5 && abs(b.linearVelocity.x - 200) < 5, "A \(a.linearVelocity.x), B \(b.linearVelocity.x)")
    }

    @Test func aPerfectlyInelasticCollisionSharesTheMomentum() {
        let space = world()
        let a = ball(space, x: 0, vx: 200, bounce: 0), b = ball(space, x: 100, vx: 0, bounce: 0)
        for _ in 0..<60 { space.step(dt) }
        #expect(abs(a.linearVelocity.x - 100) < 3 && abs(b.linearVelocity.x - 100) < 3, "A \(a.linearVelocity.x), B \(b.linearVelocity.x)")
    }

    @Test func momentumIsConservedWithUnequalMasses() {
        for bounce: Float in [0, 0.5] {
            let space = world()
            let a = ball(space, x: 0, vx: 300, mass: 3, bounce: bounce), b = ball(space, x: 100, vx: -100, mass: 1, bounce: bounce)
            let before = a.mass * a.linearVelocity.x + b.mass * b.linearVelocity.x
            for _ in 0..<60 { space.step(dt) }
            let after = a.mass * a.linearVelocity.x + b.mass * b.linearVelocity.x
            #expect(abs(after - before) < 0.02 * abs(before), "bounce \(bounce): quantidade de movimento \(before) → \(after)")
        }
    }

    @Test func aMassiveStaticBodyReflectsAnElasticBallAtTheSameSpeed() {
        let space = world()
        _ = space.addBody(.static, at: Vec2(200, 0), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(10, 100)))])
        let b = ball(space, x: 0, vx: 300, bounce: 1)
        for _ in 0..<120 { space.step(dt) }
        #expect(abs(b.linearVelocity.x + 300) < 10, "vx = \(b.linearVelocity.x)")
    }

    @Test func fasterFramesStillConvergeToTheSameRestingHeight() {
        // O repouso não deve depender da taxa de física: 60 Hz × 120 Hz.
        var rests: [Float] = []
        let steps: [Float] = [1.0 / 60, 1.0 / 120]
        for step in steps {
            let space = Space()
            _ = makeFloor(space)
            let b = box(space, x: 0, y: 0)
            for _ in 0..<Int(5 / step) { space.step(step) }
            rests.append(b.transform.origin.y)
        }
        #expect(abs(rests[0] - rests[1]) < 0.35, "repouso a 60 Hz = \(rests[0]), a 120 Hz = \(rests[1])")
    }
}
