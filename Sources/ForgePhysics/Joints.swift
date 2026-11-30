// Copyright © 2026 Luan Aiezza.

import ForgeMath
import Foundation

// Port das juntas do GodotPhysics2D (`modules/godot_physics_2d/godot_joints_2d.cpp`, baseado nas restrições do Chipmunk, © 2007 Scott
// Lembcke, licença MIT — ver THIRD_PARTY_NOTICES.md): `PinJoint2D`, `GrooveJoint2D` e `DampedSpringJoint2D`.

/// Qualquer restrição resolvida pelo solver por ilha: contatos (`BodyPair`) e juntas.
protocol SolverConstraint: AnyObject {
    /// Corpos ligados (o solver une ilhas por eles).
    var involved: [CollisionObject] { get }
    func setup(step: Float) -> Bool
    func preSolve(step: Float) -> Bool
    func solve(step: Float)
}

private func crossV(_ a: Vec2, _ b: Vec2) -> Float { a.x * b.y - a.y * b.x }
private func perp(_ v: Vec2, _ s: Float) -> Vec2 { Vec2(s * v.y, -s * v.x) }   // `custom_cross` do Godot

/// Base: força e viés máximos, viés de correção (0 = o do espaço).
public class Joint2D {
    public var maxForce: Float = .greatestFiniteMagnitude
    /// 0 = usa `settings.constraintBias` do espaço.
    public var bias: Float = 0
    public var maxBias: Float = .greatestFiniteMagnitude
    unowned let space: Space
    init(space: Space) { self.space = space }
    func effectiveBias() -> Float { bias == 0 ? space.settings.constraintBias : bias }
}

private func kScalar(_ a: CollisionObject, _ b: CollisionObject?, _ rA: Vec2, _ rB: Vec2, _ n: Vec2) -> Float {
    var value = a.invMass
    let rcnA = crossV(rA - a.centerOfMass, n)
    value += a.invInertia * rcnA * rcnA
    if let b {
        value += b.invMass
        let rcn = crossV(rB - b.centerOfMass, n)
        value += b.invInertia * rcn * rcn
    }
    return value
}

private func relativeVelocity(_ a: CollisionObject, _ b: CollisionObject?, _ rA: Vec2, _ rB: Vec2) -> Vec2 {
    let sum = a.linearVelocity - perp(rA - a.centerOfMass, a.angularVelocity)
    if let b { return (b.linearVelocity - perp(rB - b.centerOfMass, b.angularVelocity)) - sum }
    return -sum
}

/// `GodotPinJoint2D`: prende um ponto dos dois corpos (ou de um corpo e do mundo), com maciez, limite angular e motor.
public final class PinJoint: Joint2D, SolverConstraint {
    let a: CollisionObject, b: CollisionObject?
    var anchorA: Vec2, anchorB: Vec2
    public var softness: Float = 0
    public var angularLimitEnabled = false
    public var angularLimitLower: Float = 0, angularLimitUpper: Float = 0
    public var motorEnabled = false
    public var motorTargetVelocity: Float = 0
    private var m0 = Vec2.zero, m1 = Vec2.zero   // colunas de M = K⁻¹
    private var rA = Vec2.zero, rB = Vec2.zero
    private var biasVec = Vec2.zero, p = Vec2.zero
    private var jnMax: Float = 0, iSum: Float = 0, biasVelocity: Float = 0, jAcc: Float = 0
    private var isAtLimit = false, dynamicA = false, dynamicB = false
    private var initialAngle: Float = 0

    var involved: [CollisionObject] { b.map { [a, $0] } ?? [a] }

    init(space: Space, at point: Vec2, a: CollisionObject, b: CollisionObject?) {
        self.a = a; self.b = b
        anchorA = a.transform.affineInverse.xform(point)
        anchorB = b.map { $0.transform.affineInverse.xform(point) } ?? point
        super.init(space: space)
        if let b { initialAngle = (b.transform.origin - a.transform.origin).angle }
    }

    func setup(step: Float) -> Bool {
        dynamicA = a.mode == .rigid
        dynamicB = b?.mode == .rigid
        if !dynamicA && !dynamicB { return false }
        rA = a.transform.basisXform(anchorA)
        rB = b.map { $0.transform.basisXform(anchorB) } ?? anchorB
        let invM = a.invMass + (b?.invMass ?? 0)
        let r1 = rA - a.centerOfMass
        var k0 = Vec2(invM + a.invInertia * r1.y * r1.y, -a.invInertia * r1.x * r1.y)
        var k1 = Vec2(-a.invInertia * r1.x * r1.y, invM + a.invInertia * r1.x * r1.x)
        if let b {
            let r2 = rB - b.centerOfMass
            k0 += Vec2(b.invInertia * r2.y * r2.y, -b.invInertia * r2.x * r2.y)
            k1 += Vec2(-b.invInertia * r2.x * r2.y, b.invInertia * r2.x * r2.x)
        }
        k0.x += softness; k1.y += softness
        let det = k0.x * k1.y - k1.x * k0.y
        guard det != 0 else { return false }
        m0 = Vec2(k1.y, -k0.y) / det; m1 = Vec2(-k1.x, k0.x) / det
        let gA = rA + a.transform.origin
        let gB = b.map { rB + $0.transform.origin } ?? rB
        biasVec = (gB - gA) * (-effectiveBias() * (1 / step))
        jnMax = maxForce * step
        return true
    }

    func preSolve(step: Float) -> Bool {
        if dynamicA { a.applyImpulse(-p, rA) }
        if let b, dynamicB { b.applyImpulse(p, rB) }
        var iLocal = a.invInertia
        if let b { iLocal += b.invInertia }
        iSum = 1 / iLocal
        if angularLimitEnabled, let b {
            let diff = (b.transform.origin - a.transform.origin).rotated(-initialAngle)
            let dist = diff.angle
            var pdist: Float = 0
            if dist > angularLimitUpper { pdist = dist - angularLimitUpper } else if dist < angularLimitLower { pdist = dist - angularLimitLower }
            let errorBias: Float = pow(0.85, 60)
            let raw: Float = (-1 - pow(errorBias, step)) * pdist / step
            biasVelocity = -min(max(raw, -maxBias), maxBias)
            if abs(biasVelocity) <= 1e-5 { jAcc = 0; isAtLimit = false } else { isAtLimit = true }
        } else {
            biasVelocity = 0
        }
        return true
    }

    func solve(step: Float) {
        let vA = a.linearVelocity - perp(rA - a.centerOfMass, a.angularVelocity)
        var relVel = -vA
        if let b {
            let vB: Vec2 = b.linearVelocity - perp(rB - b.centerOfMass, b.angularVelocity)
            relVel = vB - vA
        }
        if (angularLimitEnabled || motorEnabled), let b {
            var wr = b.angularVelocity - a.angularVelocity
            if motorEnabled { wr -= motorTargetVelocity }
            let jMax = jnMax
            var j = -(biasVelocity + wr) * iSum
            let jOld = jAcc
            if angularLimitEnabled && isAtLimit {
                jAcc = biasVelocity < 0 ? min(max(jOld + j, 0), jMax) : min(max(jOld + j, -jMax), 0)
            } else {
                jAcc = min(max(jOld + j, -jMax), jMax)
            }
            j = jAcc - jOld
            a.angularVelocity += a.invInertia * (-j * a.invInertia)   // `apply_torque_impulse(−j · inv_inertia)` (o Godot aplica inv_inertia duas vezes)
            b.angularVelocity += b.invInertia * (j * b.invInertia)
        }
        let rhs = biasVec - relVel - Vec2(softness, softness) * p
        let impulse = m0 * rhs.x + m1 * rhs.y
        if dynamicA { a.applyImpulse(-impulse, rA) }
        if let b, dynamicB { b.applyImpulse(impulse, rB) }
        p += impulse
    }
}

/// `GodotDampedSpringJoint2D`: mola amortecida entre dois pontos.
public final class DampedSpringJoint: Joint2D, SolverConstraint {
    let a: CollisionObject, b: CollisionObject
    let anchorA: Vec2, anchorB: Vec2
    public var restLength: Float
    public var stiffness: Float = 20
    public var damping: Float = 1
    private var rA = Vec2.zero, rB = Vec2.zero, n = Vec2.zero, j = Vec2.zero
    private var nMass: Float = 0, targetVrn: Float = 0, vCoef: Float = 0
    private var dynamicA = false, dynamicB = false

    var involved: [CollisionObject] { [a, b] }

    init(space: Space, anchorA pa: Vec2, anchorB pb: Vec2, a: CollisionObject, b: CollisionObject) {
        self.a = a; self.b = b
        anchorA = a.transform.affineInverse.xform(pa); anchorB = b.transform.affineInverse.xform(pb)
        restLength = (pb - pa).length
        super.init(space: space)
    }

    func setup(step: Float) -> Bool {
        dynamicA = a.mode == .rigid; dynamicB = b.mode == .rigid
        if !dynamicA && !dynamicB { return false }
        rA = a.transform.basisXform(anchorA); rB = b.transform.basisXform(anchorB)
        let delta = (b.transform.origin + rB) - (a.transform.origin + rA)
        let dist = delta.length
        n = dist > 0 ? delta / dist : .zero
        let k = kScalar(a, b, rA, rB, n)
        nMass = 1 / k
        targetVrn = 0
        vCoef = 1 - exp(-damping * step * k)
        j = n * ((restLength - dist) * stiffness) * step
        return true
    }

    func preSolve(step: Float) -> Bool {
        if dynamicA { a.applyImpulse(-j, rA) }
        if dynamicB { b.applyImpulse(j, rB) }
        return true
    }

    func solve(step: Float) {
        let vrn = relativeVelocity(a, b, rA, rB).dot(n) - targetVrn
        let vDamp = -vrn * vCoef
        targetVrn = vrn + vDamp
        let jNew = n * (vDamp * nMass)
        if dynamicA { a.applyImpulse(-jNew, rA) }
        if dynamicB { b.applyImpulse(jNew, rB) }
    }
}

/// `GodotGrooveJoint2D`: o corpo B desliza pelo trilho (dois pontos) do corpo A.
public final class GrooveJoint: Joint2D, SolverConstraint {
    let a: CollisionObject, b: CollisionObject
    let groove1: Vec2, groove2: Vec2, anchorB: Vec2
    private var rA = Vec2.zero, rB = Vec2.zero, normal = Vec2.zero, k1 = Vec2.zero, k2 = Vec2.zero
    private var gbias = Vec2.zero, jnAcc = Vec2.zero
    private var clamp: Float = 0, jnMax: Float = 0
    private var dynamicA = false, dynamicB = false

    var involved: [CollisionObject] { [a, b] }

    init(space: Space, groove1 g1: Vec2, groove2 g2: Vec2, anchorB pb: Vec2, a: CollisionObject, b: CollisionObject) {
        self.a = a; self.b = b
        groove1 = a.transform.affineInverse.xform(g1); groove2 = a.transform.affineInverse.xform(g2)
        anchorB = b.transform.affineInverse.xform(pb)
        super.init(space: space)
    }

    func setup(step: Float) -> Bool {
        dynamicA = a.mode == .rigid; dynamicB = b.mode == .rigid
        if !dynamicA && !dynamicB { return false }
        let ta = a.transform.xform(groove1), tb = a.transform.xform(groove2)
        let n = -(tb - ta).orthogonal.normalized
        let d = ta.dot(n)
        normal = n
        rB = b.transform.basisXform(anchorB)
        let td = crossV(b.transform.origin + rB, n)
        if td <= crossV(ta, n) {
            clamp = 1; rA = ta - a.transform.origin
        } else if td >= crossV(tb, n) {
            clamp = -1; rA = tb - a.transform.origin
        } else {
            clamp = 0
            rA = ((-n.orthogonal * -td) + n * d) - a.transform.origin
        }
        // tensor de massa
        let mSum = a.invMass + b.invMass
        var k11 = mSum, k12: Float = 0, k21: Float = 0, k22 = mSum
        let r1 = rA - a.centerOfMass, r2 = rB - b.centerOfMass
        k11 += r1.y * r1.y * a.invInertia; k12 += -r1.x * r1.y * a.invInertia; k21 += -r1.x * r1.y * a.invInertia; k22 += r1.x * r1.x * a.invInertia
        k11 += r2.y * r2.y * b.invInertia; k12 += -r2.x * r2.y * b.invInertia; k21 += -r2.x * r2.y * b.invInertia; k22 += r2.x * r2.x * b.invInertia
        let det = k11 * k22 - k12 * k21
        guard det != 0 else { return false }
        k1 = Vec2(k22 / det, -k12 / det); k2 = Vec2(-k21 / det, k11 / det)
        jnMax = maxForce * step
        let delta = (b.transform.origin + rB) - (a.transform.origin + rA)
        var g = delta * (-effectiveBias() * (1 / step))
        let len = g.length
        if len > maxBias { g = g / len * maxBias }
        gbias = g
        return true
    }

    func preSolve(step: Float) -> Bool {
        if dynamicA { a.applyImpulse(-jnAcc, rA) }
        if dynamicB { b.applyImpulse(jnAcc, rB) }
        return true
    }

    func solve(step: Float) {
        let vr = relativeVelocity(a, b, rA, rB)
        let rhs = gbias - vr
        var j = Vec2(rhs.dot(k1), rhs.dot(k2))
        let jOld = jnAcc
        j += jOld
        var acc = clamp * crossV(j, normal) > 0 ? j : normal * j.dot(normal)
        let len = acc.length
        if len > jnMax { acc = acc / len * jnMax }
        jnAcc = acc
        j = jnAcc - jOld
        if dynamicA { a.applyImpulse(-j, rA) }
        if dynamicB { b.applyImpulse(j, rB) }
    }
}

extension Vec2 {
    func rotated(_ a: Float) -> Vec2 { let s = sin(a), c = cos(a); return Vec2(x * c - y * s, x * s + y * c) }
    var angle: Float { atan2(y, x) }
}
