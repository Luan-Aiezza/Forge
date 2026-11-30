// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// Scroll bar (`HScrollBar`/`VScrollBar`): drag the thumb or click the track. The thumb length is `page` over `maxValue - minValue + page`;
/// `value` goes from `minValue` to `maxValue - page`.
@Component("scrollBar")
public struct ScrollBar: Equatable {
    @Prop(animatable: true) public var value: Float = 0
    public var minValue: Float = 0
    public var maxValue: Float = 100
    @Prop(min: 0) public var page: Float = 20
    public var vertical = true
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(16, 200)
    public var trackColor: SIMD4<Float> = SIMD4(0.12, 0.12, 0.14, 1)
    public var thumbColor: SIMD4<Float> = SIMD4(0.45, 0.48, 0.58, 1)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var dragging = false
    @Prop(usage: .readOnly) public var grab: Float = 0
    @Prop(usage: .readOnly) public var changed = false
    public init() {}

    /// Thumb extent along the track as (offset from the track start, length), in pixels.
    public func thumb() -> (offset: Float, length: Float) {
        let track = vertical ? size.y : size.x
        let span = max(maxValue - minValue + page, 0.0001)
        let length = min(max(track * page / span, min(16, track)), track)
        let range = max(maxValue - minValue - page, 0)
        let t = range > 0 ? min(max((value - minValue) / range, 0), 1) : 0
        return ((track - length) * t, length)
    }
}

/// Outline of a rectangle (`ReferenceRect`): a border of `width` pixels around a `size` box centered on the entity.
@Component("referenceRect")
public struct ReferenceRect: Equatable {
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(100, 100)
    public var color: SIMD4<Float> = SIMD4(1, 0.2, 0.2, 1)
    @Prop(min: 0) public var width: Float = 2
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// On-screen stick for touch screens (`VirtualJoystick`): press inside the base and drag; `value` is the stick offset in -1...1 on both axes
/// (also bound to nothing else, so read it from a system or map it to input actions).
@Component("virtualJoystick")
public struct VirtualJoystick: Equatable {
    @Prop(min: 8) public var radius: Float = 60
    /// Fraction of the radius that counts as zero.
    @Prop(min: 0, max: 0.9, step: 0.01) public var deadzone: Float = 0.1
    public var baseColor: SIMD4<Float> = SIMD4(1, 1, 1, 0.2)
    public var stickColor: SIMD4<Float> = SIMD4(1, 1, 1, 0.6)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var active = false
    @Prop(usage: .readOnly) public var value: SIMD2<Float> = .zero
    public init() {}
}

/// Network request (`HTTPRequest`): set `url` (and `method`/`body`) and turn `request` on; the system performs it with URLSession and fills
/// `status`, `response` and `done`. `request` is cleared when the request starts.
@Component("httpRequest")
public struct HTTPRequestNode: Equatable {
    public var url: String = ""
    public var method: String = "GET"
    @Prop(multiline: true) public var body: String = ""
    public var request = false
    @Prop(min: 1) public var timeout: Float = 30
    @Prop(usage: .readOnly) public var busy = false
    @Prop(usage: .readOnly) public var done = false
    @Prop(usage: .readOnly) public var status: Int = 0
    @Prop(multiline: true, usage: .readOnly) public var response: String = ""
    @Prop(usage: .readOnly) public var error: String = ""
    public init() {}
}
