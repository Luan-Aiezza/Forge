// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

// Juntas 2D (`PinJoint2D`, `DampedSpringJoint2D`, `GrooveJoint2D`). A posição da entidade da junta é o ponto de ancoragem; `bodyA`/`bodyB`
// apontam para entidades com `collider` (ids no arquivo). Valem na criação: mexer nos campos recria a junta.

/// Prende um ponto de dois corpos (`bodyB` vazio = prende ao mundo), com maciez, limite angular e motor.
@Component("pinJoint")
public struct PinJointComponent: Equatable {
    public var bodyA: Entity?
    public var bodyB: Entity?
    @Prop(min: 0) public var softness: Float = 0
    public var angularLimit = false
    @Prop(angle: true) public var limitLower: Float = 0
    @Prop(angle: true) public var limitUpper: Float = 0
    public var motor = false
    public var motorSpeed: Float = 0
    public init() {}
}

/// Mola amortecida: A na posição da entidade, B a `length` pixels para baixo (eixo Y local) — `restLength` 0 = esse comprimento.
@Component("springJoint")
public struct SpringJointComponent: Equatable {
    public var bodyA: Entity?
    public var bodyB: Entity?
    @Prop(min: 0) public var length: Float = 50
    @Prop(min: 0) public var restLength: Float = 0
    @Prop(min: 0) public var stiffness: Float = 20
    @Prop(min: 0) public var damping: Float = 1
    public init() {}
}

/// Trilho: B desliza ao longo do segmento de `length` pixels (eixo Y local) preso a A; `initialOffset` = onde B começa nele.
@Component("grooveJoint")
public struct GrooveJointComponent: Equatable {
    public var bodyA: Entity?
    public var bodyB: Entity?
    @Prop(min: 0) public var length: Float = 50
    @Prop(min: 0) public var initialOffset: Float = 25
    public init() {}
}
