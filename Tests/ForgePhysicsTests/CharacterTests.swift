// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgePhysics

private let dt: Float = 1.0 / 60
private let gravity: Float = 980

/// Test world: floor (static rectangle) with its top at y = 80, and a 20×40 rectangular character.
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

    /// One game frame: gravity + `move_and_slide`.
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
        #expect(level.player.velocity.y == 0, "accumulated gravity resets on touching the floor (\(level.player.velocity))")
        // Rest: floor top (80) − half height (20) = 60, minus up to the margin (0.08).
        let rest = y.last!
        #expect(rest <= 60 && rest > 59.8, "rest at \(rest)")
        // No jitter after landing: variation < 0.001 over the last 120 frames.
        let tail = y.suffix(120)
        #expect(tail.max()! - tail.min()! < 0.001, "jitter of \(tail.max()! - tail.min()!)")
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
        #expect(floorFrames == 60, "lost the floor for \(60 - floorFrames) frames")
        #expect(abs((level.player.position.x - x0) - 200) < 0.01, "walked \(level.player.position.x - x0)")
        #expect(abs(level.player.position.y - level.player.position.y.rounded(.down)) >= 0)
        #expect(level.player.position.y > 59.8 && level.player.position.y <= 60)
    }

    @Test func wallStopsTheCharacterWithoutPenetrationOrJitter() {
        let level = Level(at: Vec2(0, 59.95))
        _ = level.rect(100, 20, 10, 60)       // wall with its left face at x = 90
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
        _ = level.rect(0, -80, 200, 10)       // ceiling with its bottom face at y = -70
        for _ in 0..<3 { level.step() }
        level.player.velocity.y = -700
        var hitCeiling = false
        for _ in 0..<30 {
            level.step()
            if level.player.onCeiling { hitCeiling = true; break }
        }
        #expect(hitCeiling)
        #expect(level.player.velocity.y >= 0, "vertical velocity must stop rising: \(level.player.velocity.y)")
        #expect(level.player.position.y >= -50 - 0.001, "character top below the ceiling: y = \(level.player.position.y)")
    }

    @Test func standingStillOnA30DegreeSlopeDoesNotSlideWithStopOnSlope() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // no flat floor: only the slope
        // Slope: wide rectangle rotated 30°, with its surface passing near x = 0.
        let slope = level.rect(0, 140, 1000, 20, rotation: -30 * .pi / 180)    // rises to the right
        _ = slope
        level.player.position = Vec2(0, 60)
        for _ in 0..<120 { level.step() }
        #expect(level.player.onFloor, "did not find the slope floor")
        let rest = level.player.position
        for _ in 0..<300 { level.step() }
        let drift = (level.player.position - rest).length
        #expect(drift < 0.01, "slid \(drift) px in 5 s with floor_stop_on_slope")
        #expect(abs(level.player.floorNormal.dot(Vec2(0, -1)) - cos(30 * Float.pi / 180)) < 0.001)
    }

    @Test func withoutStopOnSlopeTheCharacterSlidesDown() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // no flat floor: only the slope
        _ = level.rect(0, 140, 1000, 20, rotation: -30 * .pi / 180)
        level.player.floorStopOnSlope = false
        level.player.position = Vec2(0, 60)
        for _ in 0..<60 { level.step() }
        let rest = level.player.position
        for _ in 0..<60 { level.step() }
        #expect((level.player.position - rest).length > 5, "should slide")
    }

    @Test func walkingUpASlopeWithConstantSpeedKeepsTheSpeedAlongTheSlope() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // no flat floor: only the slope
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
        #expect(floorFrames >= 58, "on the floor for \(floorFrames)/60 frames")
        #expect(abs(travelled - 200) < 4, "with constant speed the displacement along the slope should be ≈ 200, was \(travelled)")
    }

    @Test func walkingUpASlopeWithoutConstantSpeedLosesCosineSquared() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // no flat floor: only the slope
        _ = level.rect(0, 140, 3000, 20, rotation: -30 * .pi / 180)
        level.player.position = Vec2(-100, 100)
        for _ in 0..<90 { level.step() }
        let start = level.player.position
        for _ in 0..<60 { level.step(vx: 200) }
        let dx = level.player.position.x - start.x
        // The motion (vx·dt, g·dt²) slides along the slope: component along it = vx·cos30° − g·dt·sin30°;
        // the horizontal displacement is that component × cos30° per frame (one frame of gravity counts).
        let c30 = cos(30 * Float.pi / 180), s30 = sin(30 * Float.pi / 180)
        let expected = (200 * c30 - gravity * dt * s30) * c30
        #expect(abs(dx - expected) < 0.5, "dx = \(dx), expected (200·cos30° − g·dt·sin30°)·cos30° = \(expected)")
        #expect(level.player.position.y < start.y, "should go up")
    }

    @Test func aSlopeSteeperThanTheMaxAngleIsAWallNotAFloor() {
        let level = Level()
        level.ground.transform.origin = Vec2(0, 50_000)      // no flat floor: only the slope
        _ = level.rect(60, 40, 400, 20, rotation: -60 * .pi / 180)      // 60° > 45°
        level.player.position = Vec2(-30, 0)
        for _ in 0..<120 { level.step(vx: 150) }
        #expect(!level.player.motionResults.contains { $0.angle(level.player.upDirection) <= level.player.floorMaxAngle })
    }

    @Test func floorSnapKeepsTheCharacterOnTheFloorWhenWalkingDownAStepSmallerThanTheSnapLength() {
        for (snap, expectLost) in [(Float(1), false), (Float(0), true)] {
            let level = Level(at: Vec2(0, 59.95))
            level.player.floorSnapLength = snap
            // 0.9 px step down at x = 100: the new floor's top is at y = 80.9 (one frame of gravity moves only 0.27 px).
            level.ground.transform.origin = Vec2(-1900, 100)                         // old floor ends at x = 100
            let lower = level.rect(1100, 100.9, 1000, 20)                              // new floor starts at x = 100
            _ = lower
            for _ in 0..<5 { level.step() }
            var lost = 0
            for _ in 0..<60 {
                level.step(vx: 200)
                if !level.player.onFloor { lost += 1 }
            }
            #expect((lost > 0) == expectLost, "snap \(snap): lost the floor for \(lost) frames")
        }
    }

    @Test func cancelSlidingKeepsTheTravelAlongTheMotionWhenRecoveringFromAShallowPenetration() {
        let level = Level(at: Vec2(0, 59.99))                  // 0.01 px of clearance: smaller than the 0.08 margin
        level.player.position = Vec2(0, 59.99)
        var parameters = MotionParameters(from: level.player.body.transform, motion: Vec2(10, 0), margin: 0.08)
        parameters.recoveryAsCollision = true
        var without = MotionResult(), with = MotionResult()
        level.player.moveAndCollide(parameters, &without, testOnly: true, cancelSliding: false)
        level.player.moveAndCollide(parameters, &with, testOnly: true, cancelSliding: true)
        #expect(without.travel.y < -0.001, "without canceling, recovery pushes up: \(without.travel)")
        #expect(with.travel.y == 0 && abs(with.travel.x - 10) < 0.001, "when canceling, the motion follows only the request: \(with.travel)")
    }

    @Test func walkingOffALedgeLeavesTheFloorAndFalls() {
        let level = Level(at: Vec2(0, 59.95))
        level.ground.transform.origin = Vec2(-1980, 100)       // floor ends at x = 40
        for _ in 0..<5 { level.step() }
        var left = false
        for _ in 0..<60 {
            level.step(vx: 200)
            if !level.player.onFloor { left = true }
        }
        #expect(left)
        #expect(level.player.position.y > 100, "fell: y = \(level.player.position.y)")
    }
}

@Suite struct CharacterPlatformTests {
    private func moving(_ level: Level, velocity: Vec2, x: Float = 0, y: Float = 100) -> CollisionObject {
        let p = level.space2.addBody(.kinematic, at: Vec2(x, y), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(100, 10)))])
        p.linearVelocity = velocity
        return p
    }

    /// One frame with platforms: the player acts first; then the server integrates the kinematic bodies.
    @discardableResult
    private func frame(_ level: Level, _ platform: CollisionObject, vx: Float = 0) -> Float {
        level.step(vx: vx)
        let gap = (platform.transform.origin.y - 10) - (level.player.position.y + 20)    // before the server moves the platform
        platform.transform.origin += platform.linearVelocity * dt
        return gap
    }

    @Test func aHorizontalPlatformCarriesTheCharacter() {
        let level = Level(at: Vec2(0, 0))
        level.ground.transform.origin = Vec2(0, 1000)          // moves the floor out of the way
        let platform = moving(level, velocity: Vec2(100, 0), y: 100)      // top at y = 90
        level.player.position = Vec2(0, 69.9)
        for _ in 0..<10 { frame(level, platform) }
        let x0 = level.player.position.x
        for _ in 0..<120 { frame(level, platform) }
        let carried = level.player.position.x - x0
        #expect(level.player.onFloor)
        #expect(abs(carried - 200) < 2, "the platform moved 200 px in 2 s; the character was carried by \(carried)")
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
            #expect(offFloor == 0, "direction \(direction): left the floor for \(offFloor) frames")
            #expect(gaps.allSatisfy { $0 >= -0.2 && $0 < 0.5 }, "direction \(direction): clearance between feet and platform from \(gaps.min()!) to \(gaps.max()!)")
        }
    }

    @Test func leavingAMovingPlatformKeepsItsVelocity() {
        let level = Level(at: Vec2(0, 0))
        level.ground.transform.origin = Vec2(0, 5000)
        let platform = moving(level, velocity: Vec2(100, 0), y: 100)
        level.player.position = Vec2(0, 69.9)
        for _ in 0..<30 { frame(level, platform) }
        level.player.velocity.y = -300                 // jumps
        frame(level, platform)
        #expect(!level.player.onFloor)
        #expect(abs(level.player.velocity.x - 100) < 0.001, "on leaving, adds the platform velocity (default platform_on_leave): \(level.player.velocity)")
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
        _ = oneWayPlatform(level)                     // top at y = 15
        for _ in 0..<120 { level.step() }
        #expect(level.player.onFloor)
        #expect(level.player.position.y <= -5 && level.player.position.y > -5.2, "y = \(level.player.position.y)")
    }

    @Test func passesThroughFromBelowWhenJumping() {
        let level = Level(at: Vec2(0, 59.95))
        _ = oneWayPlatform(level)                     // body between y = 15 and 25; player below, on the floor
        for _ in 0..<3 { level.step() }
        level.player.velocity.y = -700
        var minY: Float = 1000
        var hitCeiling = false
        for _ in 0..<150 {
            level.step()
            minY = min(minY, level.player.position.y)
            if level.player.onCeiling { hitCeiling = true }
        }
        #expect(!hitCeiling, "a one-way platform must not hit the head of someone jumping from below")
        #expect(minY < 0, "should pass upward (min y = \(minY))")
        #expect(level.player.onFloor && level.player.position.y < 0, "and land on top of it afterwards: y = \(level.player.position.y)")
    }

    @Test func doesNotBlockSidewaysMotion() {
        let level = Level(at: Vec2(-150, 0))
        _ = oneWayPlatform(level, y: 0)               // the player is at platform height, coming from the side
        level.ground.transform.origin = Vec2(0, 5000)
        level.player.velocity = .zero
        for _ in 0..<120 { level.step(vx: 200, gravityOn: false) }
        #expect(level.player.position.x > 100, "passed through sideways: x = \(level.player.position.x)")
    }
}
