// Copyright © 2026 Luan Aiezza.

import Foundation

public enum MotionMode { case grounded, floating }
public enum PlatformOnLeave { case addVelocity, addUpwardVelocity, doNothing }

/// Port of `CharacterBody2D` (`scene/2d/physics/character_body_2d.cpp`) and `PhysicsBody2D::move_and_collide`
/// (`physics_body_2d.cpp:74-126`), with the same defaults (`character_body_2d.h:114-135`).
public final class CharacterBody {
    public let body: CollisionObject
    let space: Space

    public var velocity = Vec2.zero
    public var motionMode = MotionMode.grounded
    public var platformOnLeave = PlatformOnLeave.addVelocity
    public var margin: Float = 0.08
    public var floorConstantSpeed = false
    public var floorStopOnSlope = true
    public var floorBlockOnWall = true
    public var slideOnCeiling = true
    public var maxSlides = 4
    public var floorMaxAngle: Float = 45 * Float(Double.pi / 180)
    public var floorSnapLength: Float = 1
    public var wallMinSlideAngle: Float = 15 * Float(Double.pi / 180)
    public var upDirection = Vec2(0, -1)
    public var platformFloorLayers = UInt32.max
    public var platformWallLayers: UInt32 = 0

    public private(set) var onFloor = false, onWall = false, onCeiling = false
    public private(set) var floorNormal = Vec2.zero, wallNormal = Vec2.zero
    public private(set) var platformVelocity = Vec2.zero
    public private(set) var lastMotion = Vec2.zero
    public private(set) var realVelocity = Vec2.zero
    public private(set) var motionResults: [MotionResult] = []

    private var platformID: Int?
    private var platformLayer: UInt32 = 0
    private var previousPosition = Vec2.zero

    /// `FLOOR_ANGLE_THRESHOLD`: avoids numeric error when the angle is exactly at the limit.
    private let floorAngleThreshold: Float = 0.01

    public init(space: Space, at origin: Vec2, shapes: [ShapeInstance]) {
        self.space = space
        body = space.addBody(.kinematic, at: origin, shapes: shapes)
        body.isCharacter = true
    }

    public var position: Vec2 {
        get { body.transform.origin }
        set { body.transform.origin = newValue }
    }

    public var isOnFloorOnly: Bool { onFloor && !onWall && !onCeiling }
    public var isOnWallOnly: Bool { onWall && !onFloor && !onCeiling }

    // MARK: move_and_collide

    @discardableResult
    func moveAndCollide(_ parameters: MotionParameters, _ result: inout MotionResult, testOnly: Bool, cancelSliding: Bool) -> Bool {
        var cancelSliding = cancelSliding
        let colliding = space.testBodyMotion(body, parameters, result: &result)

        // Restore the original motion direction so recovery does not cause sliding,
        // but only if the depth is low enough not to tunnel through.
        if cancelSliding {
            let motionLength = parameters.motion.length
            var precision: Float = 0.001
            if colliding {
                // Depth is computed on the unsafe advance, so even at rest it can slightly exceed the margin.
                precision += motionLength * (result.collisionUnsafeFraction - result.collisionSafeFraction)
                if result.collisionDepth > parameters.margin + precision { cancelSliding = false }
            }
            if cancelSliding {
                // With zero motion, the recovery is the resulting motion.
                var motionNormal = Vec2.zero
                if motionLength > cmpEpsilon { motionNormal = parameters.motion / motionLength }
                let projectedLength = result.travel.dot(motionNormal)
                let recovery = result.travel - motionNormal * projectedLength
                if recovery.length < parameters.margin + precision {
                    result.travel = motionNormal * projectedLength
                    result.remainder = parameters.motion - result.travel
                }
            }
        }

        if !testOnly {
            var gt = parameters.from
            gt.origin += result.travel
            body.transform = gt
        }
        return colliding
    }

    // MARK: move_and_slide

    @discardableResult
    public func moveAndSlide(delta: Float) -> Bool {
        var currentPlatformVelocity = platformVelocity
        let gt = body.transform
        previousPosition = gt.origin

        if (onFloor || onWall), let pid = platformID {
            var excluded = false
            if onFloor { excluded = (platformFloorLayers & platformLayer) == 0 } else if onWall { excluded = (platformWallLayers & platformLayer) == 0 }
            if !excluded {
                // Less lag between the body's real velocity and the stored one.
                if let platform = space.object(id: pid) {
                    let local = gt.origin - platform.transform.origin
                    currentPlatformVelocity = platform.velocity(atLocal: local)
                } else {
                    currentPlatformVelocity = .zero    // body removed: invalidates the floor
                    platformID = nil
                }
            } else {
                currentPlatformVelocity = .zero
            }
        }

        motionResults.removeAll()
        lastMotion = .zero

        let wasOnFloor = onFloor
        onFloor = false
        onCeiling = false
        onWall = false

        if !currentPlatformVelocity.isZeroApprox {
            var parameters = MotionParameters(from: body.transform, motion: currentPlatformVelocity * delta, margin: margin)
            parameters.recoveryAsCollision = true       // also report collisions produced by recovery alone
            if let pid = platformID { parameters.excludeBodies.insert(pid) }
            var floorResult = MotionResult()
            if moveAndCollide(parameters, &floorResult, testOnly: false, cancelSliding: false) {
                motionResults.append(floorResult)
                setCollisionDirection(floorResult)
            }
        }

        if motionMode == .grounded {
            moveAndSlideGrounded(delta, wasOnFloor: wasOnFloor)
        } else {
            moveAndSlideFloating(delta)
        }

        realVelocity = (body.transform.origin - previousPosition) / delta

        if platformOnLeave != .doNothing {
            // Add the platform's last velocity when leaving it.
            if !onFloor && !onWall {
                if platformOnLeave == .addUpwardVelocity && currentPlatformVelocity.dot(upDirection) < 0 {
                    currentPlatformVelocity = currentPlatformVelocity.slide(upDirection)
                }
                velocity += currentPlatformVelocity
            }
        }
        return !motionResults.isEmpty
    }

    private func moveAndSlideGrounded(_ delta: Float, wasOnFloor: Bool) {
        var motion = velocity * delta
        let motionSlideUp = motion.slide(upDirection)

        let prevFloorNormal = floorNormal

        platformID = nil
        floorNormal = .zero
        platformVelocity = .zero

        // No sliding on the first attempt, to keep ground movement stable.
        var slidingEnabled = !floorStopOnSlope
        // Constant speed only applies the first time sliding is enabled.
        var canApplyConstantSpeed = slidingEnabled
        var applyCeilingVelocity = false
        var firstSlide = true
        let velDirFacingUp = velocity.dot(upDirection) > 0
        var lastTravel = Vec2.zero

        for _ in 0..<maxSlides {
            var parameters = MotionParameters(from: body.transform, motion: motion, margin: margin)
            parameters.recoveryAsCollision = true

            let prevPosition = parameters.from.origin

            var result = MotionResult()
            var collided = moveAndCollide(parameters, &result, testOnly: false, cancelSliding: !slidingEnabled)

            lastMotion = result.travel

            if collided {
                motionResults.append(result)
                setCollisionDirection(result)

                // Moving ceiling: vertical velocity becomes at least the platform's.
                if onCeiling, result.colliderVelocity != .zero, result.colliderVelocity.dot(upDirection) < 0 {
                    if !slideOnCeiling || motion.dot(upDirection) < 0 || (result.collisionNormal + upDirection).length < 0.01 {
                        applyCeilingVelocity = true
                        let ceilingVertical = upDirection * upDirection.dot(result.colliderVelocity)
                        let motionVertical = upDirection * upDirection.dot(velocity)
                        if motionVertical.dot(upDirection) > 0 || ceilingVertical.lengthSquared > motionVertical.lengthSquared {
                            velocity = ceilingVertical + velocity.slide(upDirection)
                        }
                    }
                }

                if onFloor, floorStopOnSlope, (velocity.normalized + upDirection).length < 0.01 {
                    var gt = body.transform
                    if result.travel.length <= margin + cmpEpsilon { gt.origin -= result.travel }
                    body.transform = gt
                    velocity = .zero
                    lastMotion = .zero
                    motion = .zero
                    break
                }

                if result.remainder.isZeroApprox {
                    motion = .zero
                    break
                }

                // Floor-motion checks only.
                if floorBlockOnWall, onWall, motionSlideUp.dot(result.collisionNormal) <= 0 {
                    // Avoid advancing into the wall if `floor_block_on_wall`.
                    if wasOnFloor, !onFloor, !velDirFacingUp {
                        // With large motion, the body may be prevented from reaching walls.
                        if result.travel.length <= margin + cmpEpsilon {
                            var gt = body.transform
                            gt.origin -= result.travel
                            body.transform = gt
                        }
                        // Determine whether on floor.
                        snapOnFloor(wasOnFloor: true, velDirFacingUp: false, wallAsFloor: true)
                        velocity = .zero
                        lastMotion = .zero
                        motion = .zero
                        break
                    } else if !onFloor {
                        // Prevent climbing a slope while moving into the wall.
                        motion = upDirection * upDirection.dot(result.remainder)
                        motion = motion.slide(result.collisionNormal)
                    } else {
                        motion = result.remainder
                    }
                }
                // Constant speed when the slope goes up.
                else if floorConstantSpeed, isOnFloorOnly, canApplyConstantSpeed, wasOnFloor, motion.dot(result.collisionNormal) < 0 {
                    canApplyConstantSpeed = false
                    let motionSlideNorm = result.remainder.slide(result.collisionNormal).normalized
                    motion = motionSlideNorm * (motionSlideUp.length - result.travel.slide(upDirection).length - lastTravel.slide(upDirection).length)
                }
                // Normal slide (the last part avoids sliding on the ceiling).
                else if (slidingEnabled || !onFloor), (!onCeiling || slideOnCeiling || !velDirFacingUp), !applyCeilingVelocity {
                    let slideMotion = result.remainder.slide(result.collisionNormal)
                    motion = slideMotion.dot(velocity) > 0 ? slideMotion : .zero
                    if slideOnCeiling, onCeiling {
                        // Slide only along the input motion direction; otherwise stop, to avoid jitter against the wall.
                        if velDirFacingUp {
                            velocity = velocity.slide(result.collisionNormal)
                        } else {
                            // Avoid accelerating on the slope when falling.
                            velocity = upDirection * upDirection.dot(velocity)
                        }
                    }
                }
                // No slide on the first attempt, to keep ground movement stable.
                else {
                    motion = result.remainder
                    if onCeiling, !slideOnCeiling, velDirFacingUp {
                        velocity = velocity.slide(upDirection)
                        motion = motion.slide(upDirection)
                    }
                }

                lastTravel = result.travel
            }
            // Going down a slope without colliding leaves the body airborne: guarantee constant speed only if still
            // on the floor after the snap.
            else if floorConstantSpeed, firstSlide, onFloorIfSnapped(wasOnFloor: wasOnFloor, velDirFacingUp: velDirFacingUp) {
                canApplyConstantSpeed = false
                slidingEnabled = true
                var gt = body.transform
                gt.origin = prevPosition
                body.transform = gt

                let motionSlideNorm = motion.slide(prevFloorNormal).normalized
                motion = motionSlideNorm * motionSlideUp.length
                collided = true
            }

            canApplyConstantSpeed = !canApplyConstantSpeed && !slidingEnabled
            slidingEnabled = true
            firstSlide = false

            if !collided || motion.isZeroApprox { break }
        }

        snapOnFloor(wasOnFloor: wasOnFloor, velDirFacingUp: velDirFacingUp)

        // Scale horizontal velocity by the wall's slope.
        if isOnWallOnly, let first = motionResults.first, motionSlideUp.dot(first.collisionNormal) < 0 {
            let slideMotion = velocity.slide(first.collisionNormal)
            if motionSlideUp.dot(slideMotion) < 0 {
                velocity = upDirection * upDirection.dot(velocity)
            } else {
                // Keep the vertical motion of the velocity and add the horizontal from the projection.
                velocity = upDirection * upDirection.dot(velocity) + slideMotion.slide(upDirection)
            }
        }

        // Reset accumulated gravity on floor contact.
        if onFloor, !velDirFacingUp { velocity = velocity.slide(upDirection) }
    }

    private func moveAndSlideFloating(_ delta: Float) {
        var motion = velocity * delta

        platformID = nil
        floorNormal = .zero
        platformVelocity = .zero

        var firstSlide = true
        for _ in 0..<maxSlides {
            var parameters = MotionParameters(from: body.transform, motion: motion, margin: margin)
            parameters.recoveryAsCollision = true

            var result = MotionResult()
            let collided = moveAndCollide(parameters, &result, testOnly: false, cancelSliding: false)
            lastMotion = result.travel

            if collided {
                motionResults.append(result)
                setCollisionDirection(result)

                if result.remainder.isZeroApprox {
                    motion = .zero
                    break
                }

                if wallMinSlideAngle != 0, result.angle(-velocity.normalized) < wallMinSlideAngle + floorAngleThreshold {
                    motion = .zero
                } else if firstSlide {
                    let motionSlideNorm = result.remainder.slide(result.collisionNormal).normalized
                    motion = motionSlideNorm * (motion.length - result.travel.length)
                } else {
                    motion = result.remainder.slide(result.collisionNormal)
                }

                if motion.dot(velocity) <= 0 { motion = .zero }
            }

            if !collided || motion.isZeroApprox { break }
            firstSlide = false
        }
    }

    // MARK: floor

    public func applyFloorSnap() { applyFloorSnap(wallAsFloor: false) }

    private func applyFloorSnap(wallAsFloor: Bool) {
        if onFloor { return }

        // Stick by at least the collision margin, to keep floor state consistent.
        let length = max(floorSnapLength, margin)

        var parameters = MotionParameters(from: body.transform, motion: -upDirection * length, margin: margin)
        parameters.recoveryAsCollision = true
        parameters.collideSeparationRay = true

        var result = MotionResult()
        if moveAndCollide(parameters, &result, testOnly: true, cancelSliding: false) {
            if result.angle(upDirection) <= floorMaxAngle + floorAngleThreshold
                || (wallAsFloor && result.angle(-upDirection) > floorMaxAngle + floorAngleThreshold) {
                onFloor = true
                floorNormal = result.collisionNormal
                setPlatformData(result)

                // Move only along the "up" axis: `move_and_collide` may deflect the body when unstuck.
                if result.travel.length > margin {
                    result.travel = upDirection * upDirection.dot(result.travel)
                } else {
                    result.travel = .zero
                }

                parameters.from.origin += result.travel
                body.transform = parameters.from
            }
        }
    }

    private func snapOnFloor(wasOnFloor: Bool, velDirFacingUp: Bool, wallAsFloor: Bool = false) {
        if onFloor || !wasOnFloor || velDirFacingUp { return }
        applyFloorSnap(wallAsFloor: wallAsFloor)
    }

    private func onFloorIfSnapped(wasOnFloor: Bool, velDirFacingUp: Bool) -> Bool {
        if upDirection == .zero || onFloor || !wasOnFloor || velDirFacingUp { return false }
        let length = max(floorSnapLength, margin)

        var parameters = MotionParameters(from: body.transform, motion: -upDirection * length, margin: margin)
        parameters.recoveryAsCollision = true
        parameters.collideSeparationRay = true

        var result = MotionResult()
        if moveAndCollide(parameters, &result, testOnly: true, cancelSliding: false) {
            if result.angle(upDirection) <= floorMaxAngle + floorAngleThreshold { return true }
        }
        return false
    }

    private func setCollisionDirection(_ r: MotionResult) {
        if motionMode == .grounded, r.angle(upDirection) <= floorMaxAngle + floorAngleThreshold {          // floor
            onFloor = true
            floorNormal = r.collisionNormal
            setPlatformData(r)
        } else if motionMode == .grounded, r.angle(-upDirection) <= floorMaxAngle + floorAngleThreshold {   // ceiling
            onCeiling = true
        } else {
            onWall = true
            wallNormal = r.collisionNormal
            // Do not apply wall velocity when the collider is a CharacterBody.
            if let id = r.colliderID, space.object(id: id)?.isCharacter != true { setPlatformData(r) }
        }
    }

    private func setPlatformData(_ r: MotionResult) {
        guard let id = r.colliderID, let platform = space.object(id: id) else { return }
        platformID = id
        platformVelocity = r.colliderVelocity
        platformLayer = platform.layer
    }
}
