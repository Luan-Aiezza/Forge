// Copyright © 2026 Luan Aiezza.

import Foundation

public typealias Vector2 = SIMD2<Float>

extension SIMD2 where Scalar == Float {
    public var length: Float { (x * x + y * y).squareRoot() }
    public var lengthSquared: Float { x * x + y * y }

    /// Vetor nulo continua nulo (como no Godot).
    public var normalized: Vector2 {
        let l2 = lengthSquared
        if l2 != 0 { let l = l2.squareRoot(); return Vector2(x / l, y / l) }
        return self
    }
    public func dot(_ o: Vector2) -> Float { x * o.x + y * o.y }
    public func cross(_ o: Vector2) -> Float { x * o.y - y * o.x }
    /// Ângulo com o eixo X (radianos; com Y para baixo cresce no sentido horário na tela).
    public var angle: Float { atan2f(y, x) }
    public func angle(to o: Vector2) -> Float { atan2f(cross(o), dot(o)) }
    public func rotated(_ a: Float) -> Vector2 {
        let s = sinf(a), c = cosf(a)
        return Vector2(x * c - y * s, x * s + y * c)
    }
    public var orthogonal: Vector2 { Vector2(y, -x) }
    public func distance(to o: Vector2) -> Float { (self - o).length }
    public func lerp(to o: Vector2, _ t: Float) -> Vector2 { self + (o - self) * t }
    public func moveToward(_ to: Vector2, _ delta: Float) -> Vector2 {
        let d = to - self
        let l = d.length
        return l <= delta || l < FMath.epsilon ? to : self + d / l * delta
    }
    public func isEqualApprox(_ o: Vector2) -> Bool { FMath.isEqualApprox(x, o.x) && FMath.isEqualApprox(y, o.y) }
    public func project(onto b: Vector2) -> Vector2 { b * (dot(b) / b.lengthSquared) }
    public func reflected(_ normal: Vector2) -> Vector2 { normal * 2 * dot(normal) - self }
    public func slide(_ normal: Vector2) -> Vector2 { self - normal * dot(normal) }
    public func bounce(_ normal: Vector2) -> Vector2 { -reflected(normal) }
    public static func fromAngle(_ a: Float) -> Vector2 { Vector2(cosf(a), sinf(a)) }
    public func limitLength(_ maxLength: Float) -> Vector2 {
        let l = length
        return l > 0 && maxLength < l ? self / l * maxLength : self
    }
}
