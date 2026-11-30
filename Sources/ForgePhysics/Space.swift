// Copyright © 2026 Luan Aiezza.

import Foundation

/// Uma forma anexada a um corpo, com os dados de colisão unilateral (`one_way_collision`).
public struct ShapeInstance {
    public var shape: Shape2D
    public var transform = Transform2D()
    public var disabled = false
    public var oneWay = false
    /// `CollisionShape2D.one_way_collision_margin` (padrão 1 no editor) — o servidor usa `max(margem, margem_do_teste)`.
    public var oneWayMargin: Float = 0
    /// Direção em que a forma **deixa passar para o outro lado**... no Godot é o sentido que pode empurrar: padrão (0, 1).
    public var oneWayDirection = Vec2(0, 1)
    public init(_ shape: Shape2D, transform: Transform2D = Transform2D()) { self.shape = shape; self.transform = transform }
}

public enum BodyMode { case `static`, kinematic, rigid }

public final class CollisionObject {
    public let id: Int
    public var mode: BodyMode
    public var transform: Transform2D {
        didSet { space?.moved.insert(id) }
    }
    public var shapes: [ShapeInstance] {
        didSet { space?.moved.insert(id) }
    }
    weak var space: Space?
    public var layer: UInt32 = 1
    public var mask: UInt32 = 1
    public var linearVelocity = Vec2.zero
    public var angularVelocity: Float = 0
    public var centerOfMass = Vec2.zero
    public var collisionPriority: Float = 1
    public var exceptions: Set<Int> = []
    /// Marca `CharacterBody`s (a parede deles não empresta velocidade de plataforma).
    public var isCharacter = false
    /// Trava a rotação (inércia infinita), como `RigidBody2D.lock_rotation`.
    public var lockRotation = false {
        didSet { massDirty = true }
    }

    // MARK: dinâmica (corpos rígidos; ver `Rigid.swift`)
    public var mass: Float = 1
    public var gravityScale: Float = 1
    public var linearDamp: Float = 0
    public var angularDamp: Float = 0
    public var friction: Float = 1
    public var bounce: Float = 0
    public var canSleep = true
    public internal(set) var active = true
    public var constantLinearVelocity = Vec2.zero
    public var constantAngularVelocity: Float = 0
    /// Cinemático: transformação desejada no fim do passo; a velocidade sai da diferença.
    public var kinematicTarget: Transform2D?
    var invMass: Float = 1, invInertia: Float = 0, inertia: Float = 0
    var biasedLinearVelocity = Vec2.zero, biasedAngularVelocity: Float = 0
    var prevLinearVelocity = Vec2.zero, prevAngularVelocity: Float = 0
    var stillTime: Float = 0
    var massDirty = true

    init(id: Int, mode: BodyMode, transform: Transform2D, shapes: [ShapeInstance]) {
        self.id = id; self.mode = mode; self.transform = transform; self.shapes = shapes
    }

    public var inverseTransform: Transform2D { transform.affineInverse }
    func shapeTransform(_ i: Int) -> Transform2D { transform * shapes[i].transform }
    func shapeAABB(_ i: Int) -> Rect2 { shapeTransform(i).xform(shapes[i].shape.aabb) }

    /// `GodotCollisionObject2D::collides_with`: só olha a camada do outro contra a máscara deste.
    func collides(with other: CollisionObject) -> Bool { other.layer & mask != 0 }

    /// Velocidade do ponto de contato (`body_get_direct_state(...)->get_velocity_at_local_position`).
    /// Acorda o corpo (`set_sleep_state(false)`): necessário depois de mudar velocidade ou posição de fora do solver.
    public func wake() { active = true; stillTime = 0 }

    public func velocity(atLocal local: Vec2) -> Vec2 {
        Vec2(-angularVelocity * local.y, angularVelocity * local.x) + linearVelocity
    }
}

public struct MotionParameters {
    public var from: Transform2D
    public var motion: Vec2
    public var margin: Float
    public var collideSeparationRay = false
    public var recoveryAsCollision = false
    public var excludeBodies: Set<Int> = []
    public init(from: Transform2D, motion: Vec2, margin: Float) { self.from = from; self.motion = motion; self.margin = margin }
}

public struct MotionResult {
    public var travel = Vec2.zero
    public var remainder = Vec2.zero
    public var collisionPoint = Vec2.zero
    public var collisionNormal = Vec2.zero
    public var colliderVelocity = Vec2.zero
    public var collisionDepth: Float = 0
    public var collisionSafeFraction: Float = 0
    public var collisionUnsafeFraction: Float = 0
    public var collisionLocalShape = 0
    public var colliderID: Int?
    public var colliderShape = 0
    public init() {}

    /// `MotionResult::get_angle`: `acos` sem limitar (um produto escalar levemente > 1 vira NaN, como no Godot).
    public func angle(_ up: Vec2) -> Float { acos(collisionNormal.dot(up)) }
}

/// Parâmetros do espaço usados pelo teste de movimento (valores padrão dos Project Settings do Godot).
public struct SpaceSettings {
    /// `physics/2d/solver/contact_max_allowed_penetration` = 0,3.
    public var contactMaxAllowedPenetration: Float = 0.3
    public var lastStep: Float = 1.0 / 60
    // Demais Project Settings de física 2D (`servers/physics_2d/physics_server_2d.cpp:354-368`).
    public var gravity = Vec2(0, 980)
    public var defaultLinearDamp: Float = 0.1
    public var defaultAngularDamp: Float = 1.0
    public var solverIterations = 16
    public var contactRecycleRadius: Float = 1.0
    public var contactMaxSeparation: Float = 1.5
    public var contactBias: Float = 0.8
    /// `physics/2d/solver/default_constraint_bias`: correção de posição das juntas (0,2).
    public var constraintBias: Float = 0.2
    public var sleepThresholdLinear: Float = 2.0
    public var sleepThresholdAngular: Float = 8 * Float(Double.pi / 180)
    public var timeBeforeSleep: Float = 0.5
    public init() {}
}

private let testMotionMarginMinValue: Float = 0.0001
private let testMotionMinContactDepthFactor: Float = 0.05

/// Dados do callback de contato do servidor (`CollCbkData` + `_shape_col_cbk`).
private final class CollCbk {
    var validDir = Vec2.zero
    var validDepth: Float = 0
    var max = 0
    var amount = 0
    var passed = 0
    var invalidByDir = 0
    var ptr: [Vec2]

    init(max: Int) { self.max = max; ptr = [Vec2](repeating: .zero, count: max * 2) }

    func add(_ a: Vec2, _ b: Vec2) {
        if max == 0 { return }
        let rel = a - b
        let rel2 = rel.lengthSquared
        if validDir != .zero {
            if validDepth < 10e20 {
                if rel2 > validDepth * validDepth || (rel2 > cmpEpsilon && validDir.dot(rel.normalized) < cmpEpsilon) {
                    invalidByDir += 1
                    return
                }
            } else if rel2 > 0 && validDir.dot(rel.normalized) < cmpEpsilon {
                return
            }
        }
        if amount == max {
            var minDepth: Float = 1e20
            var minIdx = 0
            for i in 0..<amount {
                let d = ptr[i * 2].distanceSquared(to: ptr[i * 2 + 1])
                if d < minDepth { minDepth = d; minIdx = i }
            }
            if rel2 < minDepth { return }
            ptr[minIdx * 2] = a; ptr[minIdx * 2 + 1] = b
            passed += 1
        } else {
            ptr[amount * 2] = a; ptr[amount * 2 + 1] = b
            amount += 1
            passed += 1
        }
    }
}

/// `_RestCallbackData2D` + `_rest_cbk_result`: guarda o contato mais profundo.
private final class RestCbk {
    var object: CollisionObject?
    var bestObject: CollisionObject?
    var localShape = 0, bestLocalShape = 0, shape = 0, bestShape = 0
    var bestContact = Vec2.zero, bestNormal = Vec2.zero
    var bestLen: Float = 0
    var validDir = Vec2.zero
    var validDepth: Float = 0
    var minAllowedDepth: Float = 0

    func add(_ a: Vec2, _ b: Vec2) {
        let contactRel = b - a
        let len = contactRel.length
        if len < minAllowedDepth { return }
        if len <= bestLen { return }
        let normal = contactRel / len
        if validDir != .zero {
            if len > validDepth { return }
            if validDir.dot(normal) > -cmpEpsilon { return }
        }
        bestLen = len
        bestContact = b
        bestNormal = normal
        bestObject = object
        bestShape = shape
        bestLocalShape = localShape
    }
}

/// Port de `GodotSpace2D::test_body_motion` (`godot_space_2d.cpp:527-1000`) sobre uma busca linear (sem BVH).
public final class Space {
    public var settings = SpaceSettings()
    public private(set) var objects: [CollisionObject] = []
    // broadphase (ver Broadphase.swift)
    var byID: [Int: CollisionObject] = [:]
    var tree = AABBTree()
    var leafNode: [Int: Int] = [:]
    var leafCounts: [Int: Int] = [:]
    var fat: [Int: Rect2] = [:]
    var moved: Set<Int> = []
    private var nextID = 1
    var pairs: [PairKey: BodyPair] = [:]
    var pairOrder: [PairKey] = []
    private(set) var joints: [Joint2D] = []
    func addJoint(_ j: Joint2D) { joints.append(j) }
    func removeJoint(_ j: Joint2D) { joints.removeAll { $0 === j } }

    public init() {}

    @discardableResult
    public func addBody(_ mode: BodyMode, at origin: Vec2 = .zero, rotation: Float = 0, shapes: [ShapeInstance]) -> CollisionObject {
        let body = CollisionObject(id: nextID, mode: mode, transform: Transform2D(rotation: rotation, origin: origin), shapes: shapes)
        nextID += 1
        objects.append(body)
        body.space = self
        byID[body.id] = body
        moved.insert(body.id)
        return body
    }

    public func object(id: Int) -> CollisionObject? { byID[id] }

    /// Pares de corpos **em contato** no último passo, com o impulso normal acumulado (a "força" da batida).
    public func touchingPairs() -> [(a: Int, b: Int, impulse: Float)] {
        var byBodies: [PairKey: Float] = [:]
        for (key, pair) in pairs where pair.collided {
            let impulse = pair.contacts.filter(\.active).map(\.accNormalImpulse).reduce(0, +)
            let k = PairKey(a: min(key.a, key.b), shapeA: 0, b: max(key.a, key.b), shapeB: 0)
            byBodies[k] = max(byBodies[k] ?? 0, impulse)
        }
        return byBodies.map { (a: $0.key.a, b: $0.key.b, impulse: $0.value) }.sorted { ($0.a, $0.b) < ($1.a, $1.b) }
    }

    /// Remove o corpo e todos os pares de contato que o envolvem.
    public func removeBody(_ body: CollisionObject) {
        objects.removeAll { $0 === body }
        dropFromBroadphase(body.id)
        byID[body.id] = nil
        body.space = nil
        let dead = pairs.keys.filter { $0.a == body.id || $0.b == body.id }
        for k in dead { pairs[k] = nil }
        pairOrder.removeAll { $0.a == body.id || $0.b == body.id }
    }

    /// `_cull_aabb_for_body`: pares (objeto, índice da forma) cuja caixa intersecta `aabb` e que o corpo enxerga.
    private func cull(for body: CollisionObject, _ aabb: Rect2) -> [(object: CollisionObject, shape: Int)] {
        var out: [(CollisionObject, Int)] = []
        for (o, i) in shapes(touching: aabb) where o !== body {
            if !body.collides(with: o) { continue }
            if o.exceptions.contains(body.id) || body.exceptions.contains(o.id) { continue }
            if !o.shapes[i].disabled { out.append((o, i)) }
        }
        return out
    }

    private struct ExcludedPair: Equatable { var local: Int; var object: Int; var shape: Int }

    private func oneWayValidDepth(_ obj: CollisionObject, _ idx: Int, margin: Float, dir: Vec2) -> Float {
        var depth = max(obj.shapes[idx].oneWayMargin, margin)    // nunca menos que a margem real, senão não funciona
        if obj.mode == .kinematic || obj.mode == .rigid {
            // Plataformas móveis: a margem cresce com o quanto a plataforma andou na direção.
            let motion = obj.linearVelocity * settings.lastStep
            let len = motion.length
            depth += len * max(motion.normalized.dot(-dir), 0)
        }
        return depth
    }

    /// Devolve `true` se colidiu; `result` recebe o movimento seguro, o restante e os dados do contato.
    @discardableResult
    public func testBodyMotion(_ body: CollisionObject, _ p: MotionParameters, result: inout MotionResult) -> Bool {
        result.colliderID = nil
        result.colliderShape = 0

        var bodyAABB: Rect2?
        for i in body.shapes.indices where !body.shapes[i].disabled {
            let a = body.shapeAABB(i)
            bodyAABB = bodyAABB.map { $0.merge(a) } ?? a
        }
        guard var bAABB = bodyAABB else {
            result = MotionResult()
            result.travel = p.motion
            return false
        }

        let margin = max(p.margin, testMotionMarginMinValue)
        // Desfaz a transformação conhecida pelo servidor e aplica a pedida.
        bAABB = p.from.xform(body.inverseTransform.xform(bAABB))
        bAABB = bAABB.grow(margin)

        var excluded: [ExcludedPair] = []
        let minContactDepth = margin * testMotionMinContactDepthFactor
        let motionLength = p.motion.length
        let motionNormal = p.motion / motionLength           // 0/0 = NaN quando o movimento é nulo, como no Godot

        var bodyTransform = p.from
        var recovered = false

        // PASSO 1: LIBERTAR O CORPO SE ESTIVER PRESO
        do {
            let maxResults = 32
            var recoverAttempts = 4
            repeat {
                let cbk = CollCbk(max: maxResults)
                var priorities = [Float](repeating: 0, count: maxResults)
                excluded.removeAll()
                var priorityAmount = 0
                var collided = false

                let candidates = cull(for: body, bAABB)
                for j in body.shapes.indices where !body.shapes[j].disabled {
                    let bodyShape = body.shapes[j].shape
                    let bodyShapeXform = bodyTransform * body.shapes[j].transform

                    for (obj, shapeIdx) in candidates {
                        if p.excludeBodies.contains(obj.id) { continue }
                        let colXform = obj.shapeTransform(shapeIdx)
                        let inst = obj.shapes[shapeIdx]

                        if bodyShape.allowsOneWayCollision && inst.oneWay {
                            cbk.validDir = colXform.basisXform(inst.oneWayDirection).normalized
                            cbk.validDepth = oneWayValidDepth(obj, shapeIdx, margin: margin, dir: cbk.validDir)
                            cbk.invalidByDir = 0
                        } else {
                            cbk.validDir = .zero
                            cbk.validDepth = 0
                            cbk.invalidByDir = 0
                        }

                        let currentPassed = cbk.passed
                        var didCollide = false
                        if solve(bodyShape, bodyShapeXform, .zero, inst.shape, colXform, .zero, callback: cbk.add, marginA: margin) {
                            didCollide = cbk.passed > currentPassed
                        }
                        while cbk.amount > priorityAmount {
                            priorities[priorityAmount] = obj.collisionPriority
                            priorityAmount += 1
                        }
                        if !didCollide && cbk.invalidByDir > 0 {
                            excluded.append(ExcludedPair(local: j, object: obj.id, shape: shapeIdx))
                        }
                        if didCollide { collided = true }
                    }
                }

                if !collided { break }

                var invTotalWeight: Float = 0
                for i in 0..<cbk.amount { invTotalWeight += priorities[i] }
                invTotalWeight = abs(invTotalWeight) < cmpEpsilon ? 1 : Float(cbk.amount) / invTotalWeight

                recovered = true

                var recoverMotion = Vec2.zero
                for i in 0..<cbk.amount {
                    let a = cbk.ptr[i * 2], b = cbk.ptr[i * 2 + 1]
                    // Plano em b na direção de a.
                    let n = (a - b).normalized
                    let d = n.dot(b)
                    // Profundidade sobre o movimento já recuperado.
                    let depth = n.dot(a + recoverMotion) - d
                    if depth > minContactDepth + cmpEpsilon {
                        recoverMotion -= n * (depth - minContactDepth) * 0.4 * priorities[i] * invTotalWeight
                    }
                }

                if recoverMotion == .zero {
                    collided = false
                    break
                }

                bodyTransform.origin += recoverMotion
                bAABB.position += recoverMotion
                recoverAttempts -= 1
            } while recoverAttempts > 0
        }

        var safe: Float = 1
        var unsafe: Float = 1
        var bestShape = -1

        // PASSO 2: TENTAR O MOVIMENTO
        do {
            var motionAABB = bAABB
            motionAABB.position += p.motion
            motionAABB = motionAABB.merge(bAABB)
            let candidates = cull(for: body, motionAABB)

            for bodyShapeIdx in body.shapes.indices where !body.shapes[bodyShapeIdx].disabled {
                let bodyShape = body.shapes[bodyShapeIdx].shape
                let bodyShapeXform = bodyTransform * body.shapes[bodyShapeIdx].transform

                var stuck = false
                var bestSafe: Float = 1
                var bestUnsafe: Float = 1

                for (obj, colShapeIdx) in candidates {
                    if p.excludeBodies.contains(obj.id) { continue }
                    let inst = obj.shapes[colShapeIdx]
                    if excluded.contains(ExcludedPair(local: bodyShapeIdx, object: obj.id, shape: colShapeIdx)) { continue }

                    let colXform = obj.shapeTransform(colShapeIdx)
                    // Colide se for até o fim?
                    if !solve(bodyShape, bodyShapeXform, p.motion, inst.shape, colXform, .zero, callback: nil, marginA: 0) { continue }

                    // Já começa sobreposto?
                    if solve(bodyShape, bodyShapeXform, .zero, inst.shape, colXform, .zero, callback: nil, marginA: 0) {
                        if bodyShape.allowsOneWayCollision && inst.oneWay {
                            let direction = colXform.basisXform(inst.oneWayDirection).normalized
                            if motionNormal.dot(direction) < 0 { continue }
                        }
                        stuck = true
                        break
                    }

                    // Resolução cinemática por bissecção (8 passos).
                    var low: Float = 0, hi: Float = 1, fractionCoeff: Float = 0.5
                    for k in 0..<8 {
                        let fraction = low + (hi - low) * fractionCoeff
                        let sep = SepAxis(motionNormal)      // reiniciado a cada passo (declarado dentro do laço no Godot)
                        let collided = solve(
                            bodyShape, bodyShapeXform, p.motion * fraction, inst.shape, colXform, .zero, callback: nil,
                            sepAxis: sep, marginA: 0)
                        if collided {
                            hi = fraction
                            fractionCoeff = (k == 0 || low > 0) ? 0.5 : 0.25
                        } else {
                            low = fraction
                            fractionCoeff = (k == 0 || hi < 1) ? 0.5 : 0.75
                        }
                    }

                    if bodyShape.allowsOneWayCollision && inst.oneWay {
                        let cbk = CollCbk(max: 1)
                        cbk.validDir = colXform.basisXform(inst.oneWayDirection).normalized
                        cbk.validDepth = 10e20
                        let sep2 = SepAxis(motionNormal)
                        let collided = solve(
                            bodyShape, bodyShapeXform, p.motion * (hi + settings.contactMaxAllowedPenetration), inst.shape,
                            colXform, .zero, callback: cbk.add, sepAxis: sep2, marginA: 0)
                        if !collided || cbk.amount == 0 { continue }
                    }

                    if low < bestSafe {
                        bestSafe = low
                        bestUnsafe = hi
                    }
                }

                if stuck {
                    safe = 0; unsafe = 0
                    bestShape = bodyShapeIdx
                    break
                }
                if bestSafe == 1 { continue }
                if bestSafe < safe {
                    safe = bestSafe
                    unsafe = bestUnsafe
                    bestShape = bodyShapeIdx
                }
            }
        }

        var collided = false

        if (p.recoveryAsCollision && recovered) || safe < 1 {
            if safe >= 1 { bestShape = -1 }    // sem forma vencedora no lançamento

            // Colidiu: obter a informação de repouso no avanço inseguro.
            var ugt = bodyTransform
            ugt.origin += p.motion * unsafe

            let rcd = RestCbk()
            rcd.minAllowedDepth = min(motionLength, minContactDepth)

            bAABB.position += p.motion * unsafe
            let candidates = cull(for: body, bAABB)

            let fromShape = bestShape != -1 ? bestShape : 0
            let toShape = bestShape != -1 ? bestShape + 1 : body.shapes.count

            for j in fromShape..<toShape where !body.shapes[j].disabled {
                let bodyShapeXform = ugt * body.shapes[j].transform
                let bodyShape = body.shapes[j].shape

                for (obj, shapeIdx) in candidates {
                    if p.excludeBodies.contains(obj.id) { continue }
                    if excluded.contains(ExcludedPair(local: j, object: obj.id, shape: shapeIdx)) { continue }

                    let inst = obj.shapes[shapeIdx]
                    let colXform = obj.shapeTransform(shapeIdx)

                    if bodyShape.allowsOneWayCollision && inst.oneWay {
                        rcd.validDir = colXform.basisXform(inst.oneWayDirection).normalized
                        rcd.validDepth = oneWayValidDepth(obj, shapeIdx, margin: margin, dir: rcd.validDir)
                    } else {
                        rcd.validDir = .zero
                        rcd.validDepth = 0
                    }

                    rcd.object = obj
                    rcd.shape = shapeIdx
                    rcd.localShape = j
                    _ = solve(bodyShape, bodyShapeXform, .zero, inst.shape, colXform, .zero, callback: rcd.add, marginA: margin)
                }
            }

            if rcd.bestLen != 0, let best = rcd.bestObject {
                result.colliderID = best.id
                result.colliderShape = rcd.bestShape
                result.collisionLocalShape = rcd.bestLocalShape
                result.collisionNormal = rcd.bestNormal
                result.collisionPoint = rcd.bestContact
                result.collisionDepth = rcd.bestLen
                result.collisionSafeFraction = safe
                result.collisionUnsafeFraction = unsafe

                let rel = result.collisionPoint - (best.transform.origin + best.centerOfMass)
                result.colliderVelocity = Vec2(-best.angularVelocity * rel.y, best.angularVelocity * rel.x) + best.linearVelocity

                result.travel = safe * p.motion
                result.remainder = p.motion - safe * p.motion
                result.travel += bodyTransform.origin - p.from.origin
                collided = true
            }
        }

        if !collided {
            result.travel = p.motion
            result.remainder = .zero
            result.travel += bodyTransform.origin - p.from.origin
        }
        return collided
    }

    /// `GodotCollisionSolver2D::solve` para formas convexas.
    func solve(
        _ a: Shape2D, _ ta: Transform2D, _ ma: Vec2, _ b: Shape2D, _ tb: Transform2D, _ mb: Vec2,
        callback: ContactCallback?, sepAxis: SepAxis? = nil, marginA: Float = 0, marginB: Float = 0
    ) -> Bool {
        sat2DCalculatePenetration(a, ta, ma, b, tb, mb, callback: callback, sepAxis: sepAxis, marginA: marginA, marginB: marginB)
    }
}
