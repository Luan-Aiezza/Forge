// Copyright © 2026 Luan Aiezza.

import Foundation

public enum MotionMode { case grounded, floating }
public enum PlatformOnLeave { case addVelocity, addUpwardVelocity, doNothing }

/// Port de `CharacterBody2D` (`scene/2d/physics/character_body_2d.cpp`) e de `PhysicsBody2D::move_and_collide`
/// (`physics_body_2d.cpp:74-126`), com os mesmos valores padrão (`character_body_2d.h:114-135`).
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

    /// Limiar de ângulo do chão (`FLOOR_ANGLE_THRESHOLD`): evita erro numérico quando o ângulo é exatamente o limite.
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

        // Restaura a direção do movimento original para não deslizar por causa da recuperação,
        // mas só se a profundidade for baixa o bastante para não atravessar.
        if cancelSliding {
            let motionLength = parameters.motion.length
            var precision: Float = 0.001
            if colliding {
                // A profundidade é calculada no avanço inseguro, então mesmo em repouso pode passar um pouco da margem.
                precision += motionLength * (result.collisionUnsafeFraction - result.collisionSafeFraction)
                if result.collisionDepth > parameters.margin + precision { cancelSliding = false }
            }
            if cancelSliding {
                // Com movimento nulo, a recuperação é o movimento resultante.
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
                // Menos atraso entre a velocidade real do corpo e a que foi guardada.
                if let platform = space.object(id: pid) {
                    let local = gt.origin - platform.transform.origin
                    currentPlatformVelocity = platform.velocity(atLocal: local)
                } else {
                    currentPlatformVelocity = .zero    // corpo removido: invalida o chão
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
            parameters.recoveryAsCollision = true       // também reporta colisões geradas só pela recuperação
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
            // Soma a última velocidade da plataforma ao sair dela.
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

        // Sem deslizar na primeira tentativa, para manter estável o movimento no chão.
        var slidingEnabled = !floorStopOnSlope
        // A velocidade constante só vale na primeira vez em que o deslize é habilitado.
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

                // Teto móvel: a velocidade vertical vira, no mínimo, a da plataforma.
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

                // Só verificações do movimento no chão.
                if floorBlockOnWall, onWall, motionSlideUp.dot(result.collisionNormal) <= 0 {
                    // Evita avançar contra a parede se `floor_block_on_wall`.
                    if wasOnFloor, !onFloor, !velDirFacingUp {
                        // Se o movimento é grande, o corpo pode ser impedido de chegar às paredes.
                        if result.travel.length <= margin + cmpEpsilon {
                            var gt = body.transform
                            gt.origin -= result.travel
                            body.transform = gt
                        }
                        // Determina se está no chão.
                        snapOnFloor(wasOnFloor: true, velDirFacingUp: false, wallAsFloor: true)
                        velocity = .zero
                        lastMotion = .zero
                        motion = .zero
                        break
                    } else if !onFloor {
                        // Impede escalar uma rampa ao avançar contra a parede.
                        motion = upDirection * upDirection.dot(result.remainder)
                        motion = motion.slide(result.collisionNormal)
                    } else {
                        motion = result.remainder
                    }
                }
                // Velocidade constante quando a rampa sobe.
                else if floorConstantSpeed, isOnFloorOnly, canApplyConstantSpeed, wasOnFloor, motion.dot(result.collisionNormal) < 0 {
                    canApplyConstantSpeed = false
                    let motionSlideNorm = result.remainder.slide(result.collisionNormal).normalized
                    motion = motionSlideNorm * (motionSlideUp.length - result.travel.slide(upDirection).length - lastTravel.slide(upDirection).length)
                }
                // Deslize normal (a última parte trata de não deslizar no teto).
                else if (slidingEnabled || !onFloor), (!onCeiling || slideOnCeiling || !velDirFacingUp), !applyCeilingVelocity {
                    let slideMotion = result.remainder.slide(result.collisionNormal)
                    motion = slideMotion.dot(velocity) > 0 ? slideMotion : .zero
                    if slideOnCeiling, onCeiling {
                        // Desliza só na direção do movimento de entrada; senão para, para não tremer contra a parede.
                        if velDirFacingUp {
                            velocity = velocity.slide(result.collisionNormal)
                        } else {
                            // Evita acelerar na rampa ao cair.
                            velocity = upDirection * upDirection.dot(velocity)
                        }
                    }
                }
                // Sem deslize na primeira tentativa, para manter o movimento no chão estável.
                else {
                    motion = result.remainder
                    if onCeiling, !slideOnCeiling, velDirFacingUp {
                        velocity = velocity.slide(upDirection)
                        motion = motion.slide(upDirection)
                    }
                }

                lastTravel = result.travel
            }
            // Ao descer uma rampa sem colidir o corpo fica no ar: garante a velocidade constante só se ainda
            // estiver no chão depois do snap.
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

        // Escala a velocidade horizontal conforme a inclinação da parede.
        if isOnWallOnly, let first = motionResults.first, motionSlideUp.dot(first.collisionNormal) < 0 {
            let slideMotion = velocity.slide(first.collisionNormal)
            if motionSlideUp.dot(slideMotion) < 0 {
                velocity = upDirection * upDirection.dot(velocity)
            } else {
                // Mantém o movimento vertical da velocidade e soma o horizontal da projeção.
                velocity = upDirection * upDirection.dot(velocity) + slideMotion.slide(upDirection)
            }
        }

        // Zera o acúmulo de gravidade ao tocar o chão.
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

    // MARK: chão

    public func applyFloorSnap() { applyFloorSnap(wallAsFloor: false) }

    private func applyFloorSnap(wallAsFloor: Bool) {
        if onFloor { return }

        // Gruda pelo menos a margem de colisão, para manter o estado do chão consistente.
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

                // Só move ao longo do eixo "para cima": `move_and_collide` pode desviar o corpo ao destravá-lo.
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
        if motionMode == .grounded, r.angle(upDirection) <= floorMaxAngle + floorAngleThreshold {          // chão
            onFloor = true
            floorNormal = r.collisionNormal
            setPlatformData(r)
        } else if motionMode == .grounded, r.angle(-upDirection) <= floorMaxAngle + floorAngleThreshold {   // teto
            onCeiling = true
        } else {
            onWall = true
            wallNormal = r.collisionNormal
            // Não aplica a velocidade da parede quando o colisor é um CharacterBody.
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
