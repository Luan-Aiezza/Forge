// Copyright © 2026 Luan Aiezza.

import Foundation

struct PairKey: Hashable {
    var a: Int, shapeA: Int, b: Int, shapeB: Int
}

private let minVelocity: Float = 0.001
private let maxBiasRotation = Float.pi / 8

private func cross(_ a: Vec2, _ b: Vec2) -> Float { a.x * b.y - a.y * b.x }

/// Port of `GodotBodyPair2D` (`godot_body_pair_2d.cpp`): persistent contacts, accumulated impulses and position bias.
/// Not ported: CCD, contact reporting and one-way collision between rigid bodies (the target is the box stack).
final class BodyPair: SolverConstraint {
    var involved: [CollisionObject] { [a, b] }
    struct Contact {
        var normal = Vec2.zero
        var localA = Vec2.zero, localB = Vec2.zero
        var accNormalImpulse: Float = 0, accTangentImpulse: Float = 0
        var accBiasImpulse: Float = 0, accBiasImpulseCenterOfMass: Float = 0
        var massNormal: Float = 0, massTangent: Float = 0
        var bias: Float = 0, depth: Float = 0
        var active = false, used = false
        var rA = Vec2.zero, rB = Vec2.zero
        var bounce: Float = 0
    }

    static let maxContacts = 2

    let a: CollisionObject, b: CollisionObject
    let shapeA: Int, shapeB: Int
    let space: Space
    var collideA = false, collideB = false
    var contacts: [Contact] = []
    var offsetB = Vec2.zero
    let sepAxis = SepAxis()
    var collided = false

    init(space: Space, a: CollisionObject, shapeA: Int, b: CollisionObject, shapeB: Int) {
        self.space = space; self.a = a; self.b = b; self.shapeA = shapeA; self.shapeB = shapeB
    }

    private func addContact(_ pointA: Vec2, _ pointB: Vec2) {
        let localA = a.inverseTransform.basisXform(pointA)
        let localB = b.inverseTransform.basisXform(pointB - offsetB)

        var contact = Contact()
        contact.localA = localA
        contact.localB = localB
        contact.normal = (pointA - pointB).normalized
        contact.used = true

        // Try to reuse a nearby contact (inherits accumulated impulses: solver warm start).
        let recycle2 = space.settings.contactRecycleRadius * space.settings.contactRecycleRadius
        for i in contacts.indices {
            let c = contacts[i]
            if c.localA.distanceSquared(to: localA) < recycle2 && c.localB.distanceSquared(to: localB) < recycle2 {
                contact.accNormalImpulse = c.accNormalImpulse
                contact.accTangentImpulse = c.accTangentImpulse
                contact.accBiasImpulse = c.accBiasImpulse
                contact.accBiasImpulseCenterOfMass = c.accBiasImpulseCenterOfMass
                contacts[i] = contact
                return
            }
        }

        if contacts.count == Self.maxContacts {
            // Replace the shallowest contact if the new one is deeper.
            let ta = a.transform, tb = b.transform
            var leastDeep = -1
            var minDepth = (ta.basisXform(contact.localA) - (tb.basisXform(contact.localB) + offsetB)).dot(contact.normal)
            for i in contacts.indices {
                let c = contacts[i]
                let depth = (ta.basisXform(c.localA) - (tb.basisXform(c.localB) + offsetB)).dot(c.normal)
                if depth < minDepth { minDepth = depth; leastDeep = i }
            }
            if leastDeep > -1 { contacts[leastDeep] = contact }
            return
        }
        contacts.append(contact)
    }

    private func validateContacts() {
        let maxSeparation = space.settings.contactMaxSeparation
        let maxSeparation2 = maxSeparation * maxSeparation
        let ta = a.transform, tb = b.transform
        var i = 0
        while i < contacts.count {
            var erase = false
            if !contacts[i].used {
                erase = true                       // fell behind in the previous frame
            } else {
                contacts[i].used = false
                let c = contacts[i]
                let globalA = ta.basisXform(c.localA)
                let globalB = tb.basisXform(c.localB) + offsetB
                let depth = (globalA - globalB).dot(c.normal)
                if depth < -maxSeparation || (globalB + c.normal * depth - globalA).lengthSquared > maxSeparation2 { erase = true }
            }
            if erase {
                if i + 1 < contacts.count { contacts.swapAt(i, contacts.count - 1) }
                contacts.removeLast()
            } else {
                i += 1
            }
        }
    }

    func setup(step: Float) -> Bool {
        if a.exceptions.contains(b.id) || b.exceptions.contains(a.id) { collided = false; return false }
        collideA = a.mode == .rigid && a.collides(with: b)
        collideB = b.mode == .rigid && b.collides(with: a)
        if !collideA && !collideB { collided = false; return false }

        // A's local coordinates avoid numeric errors in detection.
        offsetB = b.transform.origin - a.transform.origin
        validateContacts()

        let offsetA = a.transform.origin
        var xformAu = a.transform; xformAu.origin = .zero
        let xformA = xformAu * a.shapes[shapeA].transform
        var xformBu = b.transform; xformBu.origin -= offsetA
        let xformB = xformBu * b.shapes[shapeB].transform

        collided = space.solve(
            a.shapes[shapeA].shape, xformA, .zero, b.shapes[shapeB].shape, xformB, .zero,
            callback: { [self] pa, pb in addContact(pa, pb) }, sepAxis: sepAxis)
        return collided
    }

    func preSolve(step: Float) -> Bool {
        if !collided { return false }

        let maxPenetration = space.settings.contactMaxAllowedPenetration
        let bias = space.settings.contactBias
        let invDt = 1 / step
        var doProcess = false

        let ta = a.transform, tb = b.transform
        let invInertiaA = collideA ? a.invInertia : 0, invInertiaB = collideB ? b.invInertia : 0
        let invMassA = collideA ? a.invMass : 0, invMassB = collideB ? b.invMass : 0

        for i in contacts.indices {
            contacts[i].active = false
            var c = contacts[i]
            let globalA = ta.basisXform(c.localA)
            let globalB = tb.basisXform(c.localB) + offsetB
            let depth = (globalA - globalB).dot(c.normal)
            if depth <= 0 { contacts[i] = c; continue }

            c.rA = globalA - a.worldCenterOfMass
            c.rB = globalB - b.worldCenterOfMass - offsetB

            // Effective normal and tangent mass, and bias.
            let rnA = c.rA.dot(c.normal), rnB = c.rB.dot(c.normal)
            var kNormal = invMassA + invMassB
            kNormal += invInertiaA * (c.rA.dot(c.rA) - rnA * rnA) + invInertiaB * (c.rB.dot(c.rB) - rnB * rnB)
            c.massNormal = 1 / kNormal

            let tangent = c.normal.orthogonal
            let rtA = c.rA.dot(tangent), rtB = c.rB.dot(tangent)
            var kTangent = invMassA + invMassB
            kTangent += invInertiaA * (c.rA.dot(c.rA) - rtA * rtA) + invInertiaB * (c.rB.dot(c.rB) - rtB * rtB)
            c.massTangent = 1 / kTangent

            c.bias = -bias * invDt * min(0, -depth + maxPenetration)
            c.depth = depth

            // Apply the accumulated impulse (warm start).
            let p = c.accNormalImpulse * c.normal + c.accTangentImpulse * tangent
            if collideA { a.applyImpulse(-p, c.rA + a.worldCenterOfMass) }
            if collideB { b.applyImpulse(p, c.rB + b.worldCenterOfMass) }

            c.bounce = min(max(a.bounce + b.bounce, 0), 1)
            if c.bounce != 0 {
                let crA = Vec2(-a.prevAngularVelocity * c.rA.y, a.prevAngularVelocity * c.rA.x)
                let crB = Vec2(-b.prevAngularVelocity * c.rB.y, b.prevAngularVelocity * c.rB.x)
                let dv = b.prevLinearVelocity + crB - a.prevLinearVelocity - crA
                c.bounce *= dv.dot(c.normal)
            }

            c.active = true
            doProcess = true
            contacts[i] = c
        }
        return doProcess
    }

    func solve(step: Float) {
        if !collided { return }
        let maxBiasAV = maxBiasRotation / step
        let invMassA = collideA ? a.invMass : 0, invMassB = collideB ? b.invMass : 0

        for i in contacts.indices where contacts[i].active {
            var c = contacts[i]

            // Relative velocity at the contact.
            let crA = Vec2(-a.angularVelocity * c.rA.y, a.angularVelocity * c.rA.x)
            let crB = Vec2(-b.angularVelocity * c.rB.y, b.angularVelocity * c.rB.x)
            let dv = b.linearVelocity + crB - a.linearVelocity - crA

            var crbA = Vec2(-a.biasedAngularVelocity * c.rA.y, a.biasedAngularVelocity * c.rA.x)
            var crbB = Vec2(-b.biasedAngularVelocity * c.rB.y, b.biasedAngularVelocity * c.rB.x)
            var dbv = b.biasedLinearVelocity + crbB - a.biasedLinearVelocity - crbA

            let vn = dv.dot(c.normal)
            var vbn = dbv.dot(c.normal)

            let tangent = c.normal.orthogonal
            let vt = dv.dot(tangent)

            let jbn = (c.bias - vbn) * c.massNormal
            let jbnOld = c.accBiasImpulse
            c.accBiasImpulse = max(jbnOld + jbn, 0)

            let jb = c.normal * (c.accBiasImpulse - jbnOld)
            if collideA { a.applyBiasImpulse(-jb, c.rA + a.worldCenterOfMass, maxDeltaAV: maxBiasAV) }
            if collideB { b.applyBiasImpulse(jb, c.rB + b.worldCenterOfMass, maxDeltaAV: maxBiasAV) }

            crbA = Vec2(-a.biasedAngularVelocity * c.rA.y, a.biasedAngularVelocity * c.rA.x)
            crbB = Vec2(-b.biasedAngularVelocity * c.rB.y, b.biasedAngularVelocity * c.rB.x)
            dbv = b.biasedLinearVelocity + crbB - a.biasedLinearVelocity - crbA
            vbn = dbv.dot(c.normal)

            if abs(-vbn + c.bias) > minVelocity {
                let jbnCom = (-vbn + c.bias) / (invMassA + invMassB)
                let jbnOldCom = c.accBiasImpulseCenterOfMass
                c.accBiasImpulseCenterOfMass = max(jbnOldCom + jbnCom, 0)
                let jbCom = c.normal * (c.accBiasImpulseCenterOfMass - jbnOldCom)
                if collideA { a.applyBiasImpulse(-jbCom, a.worldCenterOfMass, maxDeltaAV: 0) }
                if collideB { b.applyBiasImpulse(jbCom, b.worldCenterOfMass, maxDeltaAV: 0) }
            }

            let jn = -(c.bounce + vn) * c.massNormal
            let jnOld = c.accNormalImpulse
            c.accNormalImpulse = max(jnOld + jn, 0)

            let friction = abs(min(a.friction, b.friction))
            let jtMax = friction * c.accNormalImpulse
            let jt = -vt * c.massTangent
            let jtOld = c.accTangentImpulse
            c.accTangentImpulse = min(max(jtOld + jt, -jtMax), jtMax)

            let j = c.normal * (c.accNormalImpulse - jnOld) + tangent * (c.accTangentImpulse - jtOld)
            if collideA { a.applyImpulse(-j, c.rA + a.worldCenterOfMass) }
            if collideB { b.applyImpulse(j, c.rB + b.worldCenterOfMass) }
            contacts[i] = c
        }
    }
}

extension CollisionObject {
    var worldCenterOfMass: Vec2 { transform.basisXform(centerOfMass) }

    func applyImpulse(_ impulse: Vec2, _ position: Vec2) {
        linearVelocity += impulse * invMass
        angularVelocity += invInertia * cross(position - worldCenterOfMass, impulse)
    }

    func applyBiasImpulse(_ impulse: Vec2, _ position: Vec2, maxDeltaAV: Float) {
        biasedLinearVelocity += impulse * invMass
        if maxDeltaAV != 0 {
            var delta = invInertia * cross(position - worldCenterOfMass, impulse)
            if maxDeltaAV > 0 && delta > maxDeltaAV { delta = maxDeltaAV }
            biasedAngularVelocity += delta
        }
    }

    var rotation: Float { atan2(transform.c0.y, transform.c0.x) }

    /// `GodotBody2D::update_mass_properties` for rigid bodies (center of mass at the shapes' origin).
    func updateMassProperties() {
        switch mode {
        case .rigid:
            var totalArea: Float = 0
            for i in shapes.indices where !shapes[i].disabled {
                let r = shapes[i].shape.aabb
                totalArea += r.size.x * r.size.y
            }
            inertia = 0
            for i in shapes.indices where !shapes[i].disabled {
                let area = shapes[i].shape.aabb.size.x * shapes[i].shape.aabb.size.y
                if area == 0 { continue }
                let massNew = area * mass / totalArea
                let mtx = shapes[i].transform
                let scale = Vec2(mtx.c0.length, mtx.c1.length)
                let origin = mtx.origin - Vec2.zero
                inertia += shapes[i].shape.momentOfInertia(massNew, scale) + massNew * origin.lengthSquared
            }
            invInertia = inertia > 0 && !lockRotation ? 1 / inertia : 0   // `lock_rotation`: no inertia, no rotation
            invMass = mass != 0 ? 1 / mass : 0
        case .kinematic, .static:
            invInertia = 0
            invMass = 0
        }
        massDirty = false
    }

    func sleepTest(_ step: Float, _ s: SpaceSettings) -> Bool {
        if mode != .rigid { return true }
        if !canSleep { return false }
        if abs(angularVelocity) < s.sleepThresholdAngular
            && abs(linearVelocity.lengthSquared) < s.sleepThresholdLinear * s.sleepThresholdLinear {
            stillTime += step
            return stillTime > s.timeBeforeSleep
        }
        stillTime = 0
        return false
    }
}

extension Shape2D {
    /// `get_moment_of_inertia(mass, scale)` of each shape (`godot_shape_2d.cpp`).
    func momentOfInertia(_ mass: Float, _ scale: Vec2) -> Float {
        switch self {
        case let s as SegmentShape: return mass * (s.a * scale).distanceSquared(to: s.b * scale) / 12
        case let s as CircleShape:
            let a = s.radius * scale.x, b = s.radius * scale.y
            return mass * (a * a + b * b) / 4
        case let s as RectangleShape:
            let he2 = s.halfExtents * 2 * scale
            return mass * he2.dot(he2) / 12
        case let s as CapsuleShape:
            let he2 = Vec2(s.radius * 2, s.height) * scale
            return mass * he2.dot(he2) / 12
        case let s as ConvexPolygonShape:
            var r = Rect2(position: s.points[0] * scale, size: .zero)
            for p in s.points { r.expand(to: p * scale) }
            return mass * r.size.dot(r.size) / 12
        default: return 0
        }
    }
}

extension Space {
    /// One physics step (`GodotStep2D::step`): forces → pairs → contacts → solver → velocities → sleep.
    public func step(_ delta: Float) {
        for o in objects where o.massDirty { o.updateMassProperties() }
        settings.lastStep = delta

        let active = objects.filter { $0.mode != .static && $0.active }

        // integrate forces
        for body in active { integrateForces(body, delta) }

        // pairs (creation order defines resolution order; Godot gets it from the BVH)
        updatePairs()

        // islands: active bodies linked by pairs; static bodies do not link islands
        var islandOf: [Int: Int] = [:]
        var islands: [[CollisionObject]] = []
        var constraintsByBody: [Int: [SolverConstraint]] = [:]
        for key in pairOrder {
            guard let pair = pairs[key] else { continue }
            constraintsByBody[pair.a.id, default: []].append(pair)
            constraintsByBody[pair.b.id, default: []].append(pair)
        }
        for joint in joints {   // joints also link bodies into the same island
            guard let c = joint as? SolverConstraint else { continue }
            for body in c.involved { constraintsByBody[body.id, default: []].append(c) }
        }
        var islandPairs: [[SolverConstraint]] = []
        var visitedPairs = Set<ObjectIdentifier>()
        for start in active where islandOf[start.id] == nil {
            var bodies: [CollisionObject] = []
            var cons: [SolverConstraint] = []
            var stack = [start]
            islandOf[start.id] = islands.count
            while let body = stack.popLast() {
                if body.mode == .rigid { bodies.append(body) }
                for pair in constraintsByBody[body.id] ?? [] where !visitedPairs.contains(ObjectIdentifier(pair)) {
                    visitedPairs.insert(ObjectIdentifier(pair))
                    cons.append(pair)
                    for other in pair.involved where other !== body {
                        if other.mode == .static || islandOf[other.id] != nil { continue }
                        islandOf[other.id] = islands.count
                        stack.append(other)
                    }
                }
            }
            islands.append(bodies)
            islandPairs.append(cons)
        }

        // prepare / pre-solve / solve
        for i in islandPairs.indices {
            islandPairs[i] = islandPairs[i].filter { $0.setup(step: delta) }
        }
        for i in islandPairs.indices {
            islandPairs[i] = islandPairs[i].filter { $0.preSolve(step: delta) }
        }
        for island in islandPairs {
            for _ in 0..<settings.solverIterations { for pair in island { pair.solve(step: delta) } }
        }

        // integrate velocities
        for body in active { integrateVelocities(body, delta) }

        // sleep / wake islands
        for island in islands {
            var canSleep = true
            for body in island where !body.sleepTest(delta, settings) { canSleep = false }
            for body in island where body.active == canSleep { body.active = !canSleep; body.stillTime = 0 }
        }
    }

    private func integrateForces(_ body: CollisionObject, _ step: Float) {
        body.prevLinearVelocity = body.linearVelocity
        body.prevAngularVelocity = body.angularVelocity
        if body.mode == .kinematic {
            let target = body.kinematicTarget ?? body.transform
            let motion = target.origin - body.transform.origin
            body.linearVelocity = body.constantLinearVelocity + motion / step
            let rot = target.rotationValue - body.transform.rotationValue
            body.angularVelocity = body.constantAngularVelocity + remainder(rot, 2 * Float.pi) / step
        } else {
            let gravity = settings.gravity * body.gravityScale
            let totalLinearDamp = settings.defaultLinearDamp + body.linearDamp
            let totalAngularDamp = settings.defaultAngularDamp + body.angularDamp
            let force = gravity * body.mass
            let damp = max(1 - step * totalLinearDamp, 0)
            let angularDamp = max(1 - step * totalAngularDamp, 0)
            body.linearVelocity *= damp
            body.angularVelocity *= angularDamp
            body.linearVelocity += body.invMass * force * step
        }
        body.biasedAngularVelocity = 0
        body.biasedLinearVelocity = .zero
    }

    private func integrateVelocities(_ body: CollisionObject, _ step: Float) {
        if body.mode == .kinematic {
            if let target = body.kinematicTarget { body.transform = target }
            return
        }
        let totalAngular = body.angularVelocity + body.biasedAngularVelocity
        let totalLinear = body.linearVelocity + body.biasedLinearVelocity
        let angle = body.rotation + totalAngular * step
        let pos = body.transform.origin + totalLinear * step
        body.transform = Transform2D(rotation: angle, origin: pos)
    }

    /// Creates and removes pairs when shape boxes start/stop overlapping.
    private func updatePairs() {
        var wanted = Set<PairKey>()
        // each moving body queries the tree; the pair is keyed (lower id, higher id), as before the broadphase
        for a in objects where a.mode != .static {
            for sa in a.shapes.indices where !a.shapes[sa].disabled {
                let boxA = a.shapeAABB(sa).grow(1)
                for (b, sb) in shapes(touching: boxA) where b !== a && !b.shapes[sb].disabled {
                    if a.mode != .rigid && b.mode != .rigid { continue }
                    wanted.insert(a.id < b.id ? PairKey(a: a.id, shapeA: sa, b: b.id, shapeB: sb) : PairKey(a: b.id, shapeA: sb, b: a.id, shapeB: sa))
                }
            }
        }
        // Remove the ones that left, keep the old ones' order and append the new ones.
        pairOrder = pairOrder.filter { wanted.contains($0) }
        for key in pairs.keys where !wanted.contains(key) { pairs[key] = nil }
        var fresh: [PairKey] = []
        for key in wanted where pairs[key] == nil {
            guard let a = object(id: key.a), let b = object(id: key.b) else { continue }
            pairs[key] = BodyPair(space: self, a: a, shapeA: key.shapeA, b: b, shapeB: key.shapeB)
            fresh.append(key)
        }
        pairOrder.append(contentsOf: fresh.sorted { ($0.a, $0.shapeA, $0.b, $0.shapeB) < ($1.a, $1.shapeA, $1.b, $1.shapeB) })
    }
}

extension Transform2D {
    var rotationValue: Float { atan2(c0.y, c0.x) }
}
