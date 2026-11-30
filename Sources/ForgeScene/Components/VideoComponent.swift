// Copyright © 2026 Luan Aiezza.

import ForgeCore

/// Plays a video file (`VideoStreamPlayer`) as a sprite of `size` pixels (0 = the video's own size) centered on the entity. Any format
/// AVFoundation reads (mp4, mov, m4v). `playing` starts and pauses it; `time`, `duration` and `finished` report its state.
@Component("videoPlayer")
public struct VideoPlayer: Equatable {
    @Prop(assetKind: "video") public var video: AssetRef = AssetRef(path: "")
    public var autoplay = true
    public var playing = false
    public var loop = false
    @Prop(min: 0, max: 1, step: 0.01) public var volume: Float = 1
    @Prop(min: 0) public var size: SIMD2<Float> = .zero
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var time: Float = 0
    @Prop(usage: .readOnly) public var duration: Float = 0
    @Prop(usage: .readOnly) public var finished = false
    public init() {}
}
