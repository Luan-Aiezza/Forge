// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

// 2D joints (`PinJoint2D`, `DampedSpringJoint2D`, `GrooveJoint2D`). The joint entity's position is the anchor point; `bodyA`/`bodyB`
// point to entities with a `collider` (file ids). Read at creation: editing fields recreates the joint.

/// Pins a point on two bodies (empty `bodyB` pins to the world), with softness, angular limit and motor.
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

/// Damped spring: A at the entity position, B `length` pixels below (local Y axis); `restLength` 0 = that length.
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

/// Groove: B slides along a segment of `length` pixels (local Y axis) attached to A; `initialOffset` = where B starts on it.
@Component("grooveJoint")
public struct GrooveJointComponent: Equatable {
    public var bodyA: Entity?
    public var bodyB: Entity?
    @Prop(min: 0) public var length: Float = 50
    @Prop(min: 0) public var initialOffset: Float = 25
    public init() {}
}
