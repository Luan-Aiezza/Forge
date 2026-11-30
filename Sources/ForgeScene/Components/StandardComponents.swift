// Copyright © 2026 Luan Aiezza.

// swiftlint:disable file_length

import ForgeCore

// Component data schemas. Conventions: pixels, Y down, radians,
// RGBA colors 0…1, non-premultiplied, sRGB. Defaults never change without bumping the version.

@Component("transform")
public struct Transform: Equatable {
    public var position: SIMD2<Float> = .zero
    @Prop(animatable: true, angle: true) public var rotation: Float = 0
    @Prop(animatable: true) public var scale: SIMD2<Float> = .one
    public init() {}
    public init(position: SIMD2<Float> = .zero, rotation: Float = 0, scale: SIMD2<Float> = .one) {
        self.position = position; self.rotation = rotation; self.scale = scale
    }
}

public enum BlendMode: String, FieldEnum { case alpha, add, multiply, premultiplied }

@Component("sprite")
public struct Sprite: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    /// (0, 0) = texture size.
    public var size: SIMD2<Float> = .zero
    public var offset: SIMD2<Float> = .zero
    /// Texture crop in pixels: (x, y, width, height). Width 0 = whole texture. Animations write here.
    public var region: SIMD4<Float> = .zero
    @Prop(animatable: true) public var tint: SIMD4<Float> = .one
    public var flipX = false
    public var flipY = false
    public var blend: BlendMode = .alpha
    /// Normal map (RGB, green up): with a `Light2D` in the scene, the sprite is lit by it (up to 8 lights; no shadows).
    @Prop(assetKind: "texture") public var normalMap: AssetRef = AssetRef(path: "")
    /// Specular highlight (Blinn-Phong) with `normalMap`: 0 = matte; 8…64 = increasingly glossy.
    @Prop(min: 0) public var shininess: Float = 0
    /// User MSL shader (`forge_fragment`); empty = default. A compile error falls back to the default.
    @Prop(assetKind: "shader") public var shader: AssetRef = AssetRef(path: "")
    /// Render layer: Z does not cross layers.
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

public enum TextAlign: String, FieldEnum { case left, center, right }

@Component("text")
public struct Text: Equatable {
    @Prop(multiline: true) public var text: String = ""
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 1, step: 1) public var size: Float = 16
    @Prop(animatable: true) public var color: SIMD4<Float> = .one
    public var align: TextAlign = .left
    /// 0 = no automatic wrapping.
    public var maxWidth: Float = 0
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

@Component("camera")
public struct Camera: Equatable {
    public var current = false
    @Prop(min: 0.01, animatable: true) public var zoom: Float = 1
    @Prop(animatable: true) public var offset: SIMD2<Float> = .zero
    /// Smoothing (`position_smoothing_speed`): 0 = the camera sticks to the target; higher = catches up faster (per second).
    @Prop(min: 0) public var smoothing: Float = 0
    /// World limits (`limit_left/top/right/bottom`): the view does not leave the rectangle (if it fits).
    public var limitEnabled = false
    public var limitLeft: Float = -10_000_000
    public var limitTop: Float = -10_000_000
    public var limitRight: Float = 10_000_000
    public var limitBottom: Float = 10_000_000
    /// Smoothed position (`CameraSystem` state).
    @Prop(usage: .readOnly) public var smoothed: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var smoothedValid = false
    public init() {}
}

@Component("audioSource")
public struct AudioSource: Equatable {
    @Prop(assetKind: "audio") public var stream: AssetRef = AssetRef(path: "")
    /// Destination bus (default "Master").
    public var bus: String = "Master"
    @Prop(min: 0, max: 1, step: 0.01, animatable: true) public var volume: Float = 1
    public var loop = false
    public var autoplay = false
    @Prop(min: 1) public var maxPolyphony: Int = 1
    /// `AudioStreamPlayer2D`: volume falls off with distance to the `audioListener` (or camera) and the sound pans by position.
    public var spatial = false
    /// Distance (px) at which the sound fades out.
    @Prop(min: 1) public var maxDistance: Float = 2000
    public init() {}
}

/// 2D audio listener (`AudioListener2D`): the position of the listener. With no `current`, the current camera (or the origin) is used.
@Component("audioListener")
public struct AudioListener: Equatable {
    public var current = true
    public init() {}
}

/// `polygon` (`CollisionPolygon2D`): `points` ("x y" per line), any simple polygon — physics splits it into convex triangles.
/// `none`: the body has no shape of its own — shapes come from `collisionShape` children (like `StaticBody2D` + `CollisionShape2D`).
public enum ColliderShape: String, FieldEnum { case box, circle, capsule, none, polygon }

@Component("collider")
public struct Collider: Equatable {
    public var shape: ColliderShape = .box
    public var size: SIMD2<Float> = SIMD2(32, 32)
    @Prop(min: 0) public var radius: Float = 16
    public var offset: SIMD2<Float> = .zero
    /// `shape = polygon`: vertices, one "x y" per line.
    @Prop(multiline: true) public var points: String = ""
    public var isTrigger = false
    /// Collision masks (bits), as in Godot: which layers it is on and which it collides with.
    public var layers: Int = 1
    public var mask: Int = 1
    public init() {}
}

/// Child collision shape (`CollisionShape2D`): joins the body (`collider`/`rigidBody`/`characterBody`) of the **direct parent**, at a position
/// and rotation relative to it. A body can have several (compound shapes). With `collider.shape = none`, only the children count.
@Component("collisionShape")
public struct CollisionShape: Equatable {
    public var shape: ColliderShape = .box
    public var size: SIMD2<Float> = SIMD2(32, 32)
    @Prop(min: 0) public var radius: Float = 16
    public var offset: SIMD2<Float> = .zero
    /// `shape = polygon`: vertices, one "x y" per line.
    @Prop(multiline: true) public var points: String = ""
    public var disabled = false
    public init() {}

    /// The same shape as a `Collider` (reuses the physics shape construction).
    public var asCollider: Collider {
        var c = Collider(); c.shape = shape; c.size = size; c.radius = radius; c.offset = offset; c.points = points
        return c
    }
}

public enum CharacterMotionMode: String, FieldEnum { case grounded, floating }

/// What happens to velocity when leaving a moving platform (`CharacterBody2D.platform_on_leave`).
public enum PlatformExit: String, FieldEnum { case addVelocity, addUpwardVelocity, doNothing }

/// Code-driven body with `move_and_slide` (port of `CharacterBody2D`): the game writes `velocity`; physics moves it,
/// slides along walls and slopes and fills `onFloor`/`onWall`/`onCeiling`. Needs a `collider`; does not combine with `rigidBody`.
@Component("characterBody")
public struct CharacterController: Equatable {
    public var velocity: SIMD2<Float> = .zero
    public var motionMode: CharacterMotionMode = .grounded
    /// "Up" direction (default for Y down: (0, −1)).
    public var upDirection: SIMD2<Float> = SIMD2(0, -1)
    @Prop(min: 0, angle: true) public var floorMaxAngle: Float = 0.7853982
    @Prop(min: 0) public var floorSnapLength: Float = 1
    public var floorStopOnSlope = true
    public var floorBlockOnWall = true
    public var floorConstantSpeed = false
    public var slideOnCeiling = true
    public var platformOnLeave: PlatformExit = .addVelocity
    @Prop(min: 1) public var maxSlides: Int = 4
    @Prop(min: 0, angle: true) public var wallMinSlideAngle: Float = 0.2617994
    // result of the last step (read-only in the inspector)
    @Prop(usage: .readOnly) public var onFloor = false
    @Prop(usage: .readOnly) public var onWall = false
    @Prop(usage: .readOnly) public var onCeiling = false
    @Prop(usage: .readOnly) public var floorNormal: SIMD2<Float> = .zero
    public init() {}
}

/// Frame animation (Godot's `AnimatedSprite2D`): reads a `spriteFrames` resource (from `forge import`/Aseprite) and writes the
/// crop into the same entity's `sprite` every frame.
@Component("animatedSprite")
public struct AnimatedSprite: Equatable {
    @Prop(assetKind: "spriteFrames") public var frames: AssetRef = AssetRef(path: "")
    public var animation: String = ""
    public var playing = true
    @Prop(min: 0) public var speed: Float = 1
    // runtime state (read-only in the inspector)
    @Prop(usage: .readOnly) public var frame: Int = 0
    @Prop(usage: .readOnly) public var time: Float = 0
    @Prop(usage: .readOnly) public var finished = false
    public init() {}
}

/// Timer (Godot's `Timer`): counts `waitTime` seconds and, on reaching zero, raises `timedOut` for **one** fixed step
/// (game systems read `timedOut`); `oneShot = false` restarts by itself.
@Component("timer")
public struct CountdownTimer: Equatable {
    @Prop(min: 0.001) public var waitTime: Float = 1
    public var oneShot = false
    public var autostart = true
    @Prop(usage: .readOnly) public var running = false
    @Prop(usage: .readOnly) public var timeLeft: Float = 0
    @Prop(usage: .readOnly) public var timedOut = false
    /// Internal: `autostart` already applied.
    @Prop(usage: .editorOnly) public var started = false
    public init() {}
}

/// Ray cast by physics every step (`RayCast2D`): from `transform` to `target` (local, in pixels).
@Component("rayCast")
public struct RayCast: Equatable {
    public var target: SIMD2<Float> = SIMD2(0, 50)
    public var enabled = true
    /// Layers the ray sees (bits).
    public var mask: Int = 1
    @Prop(usage: .readOnly) public var isColliding = false
    @Prop(usage: .readOnly) public var collider: Entity?
    @Prop(usage: .readOnly) public var point: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var normal: SIMD2<Float> = .zero
    public init() {}
}

/// Shape sweep (`ShapeCast2D`): moves the shape from `transform` to `target` (local, px) and reports where and what it hits first.
/// The search samples the path and refines the contact point (precision of ~1/64 of the step).
@Component("shapeCast")
public struct ShapeCast: Equatable {
    public var shape: ColliderShape = .circle
    public var size: SIMD2<Float> = SIMD2(32, 32)
    @Prop(min: 0) public var radius: Float = 8
    public var target: SIMD2<Float> = SIMD2(0, 50)
    public var enabled = true
    public var mask: Int = 1
    @Prop(usage: .readOnly) public var isColliding = false
    @Prop(usage: .readOnly) public var collider: Entity?
    /// Shape center at the moment of contact (world) and fraction of the path traveled (0…1).
    @Prop(usage: .readOnly) public var point: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var fraction: Float = 1
    public init() {}
}

/// Parallax background (`ParallaxLayer`): 1 = moves with the world, 0.5 = half the camera speed, 0 = fixed on screen.
/// Applies to the same entity's `sprite`, `tilemap` and `text`.
@Component("parallax")
public struct Parallax: Equatable {
    public var factor: SIMD2<Float> = SIMD2(0.5, 0.5)
    public init() {}
}

/// Polyline (`Line2D`): `points` as text (one `x y` per line, see `PointList`), thickness in pixels.
@Component("line")
public struct Line2D: Equatable {
    @Prop(multiline: true) public var points: String = ""
    /// Smooth curve (Catmull-Rom) through the points instead of straight segments.
    public var smooth = false
    @Prop(min: 0) public var width: Float = 2
    @Prop(animatable: true) public var color: SIMD4<Float> = .one
    public var closed = false
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Filled polygon (`Polygon2D`): triangulated by ear clipping; solid color (no texture yet).
@Component("polygon")
public struct Polygon2D: Equatable {
    @Prop(multiline: true) public var points: String = ""
    @Prop(animatable: true) public var color: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Path (`Path2D`): the polyline that `pathFollow` walks.
@Component("path")
public struct GamePath: Equatable {
    @Prop(multiline: true) public var points: String = ""
    /// Smooth curve (Catmull-Rom) through the points: `pathFollow` walks along the curve.
    public var smooth = false
    public var closed = false
    public init() {}
}

/// Follows a `path` (`PathFollow2D`): `progress` in pixels along the path; `speed` in px/s moves on its own.
@Component("pathFollow")
public struct PathFollower: Equatable {
    /// Entity with the `path` component (by file id).
    public var path: Entity?
    @Prop(min: 0, animatable: true) public var progress: Float = 0
    public var speed: Float = 0
    public var loop = true
    /// Rotates the entity toward the path direction.
    public var rotates = true
    public init() {}
}

/// Screen layer (`CanvasLayer`): the entity and its descendants are drawn **in screen pixels**, without the camera
/// (HUD, fixed backgrounds), on top of lower-numbered layers.
@Component("canvasLayer")
public struct CanvasLayer: Equatable {
    public var layer: Int = 1
    public init() {}
}

/// Reports whether an area is on screen (`VisibleOnScreenNotifier2D`): `rect` (width, height) centered on the entity.
@Component("visibilityNotifier")
public struct VisibilityNotifier: Equatable {
    /// `VisibleOnScreenEnabler2D`: if set, this entity's `canvasItem.visible` follows `onScreen` (it is hidden while off screen).
    public var enableTarget: Entity?
    @Prop(min: 0) public var rect: SIMD2<Float> = SIMD2(32, 32)
    @Prop(usage: .readOnly) public var onScreen = false
    public init() {}
}

/// Animation player (`AnimationPlayer`): plays an animation from an `animationLibrary` resource by changing fields via `FieldPath`.
@Component("animationPlayer")
public struct AnimationPlayer: Equatable {
    @Prop(assetKind: "animationLibrary") public var library: AssetRef = AssetRef(path: "")
    public var animation: String = ""
    public var playing = true
    @Prop(min: 0) public var speed: Float = 1
    @Prop(usage: .readOnly) public var time: Float = 0
    @Prop(usage: .readOnly) public var finished = false
    public init() {}
}

/// Navigation region (`NavigationRegion2D`): the target `tilemap` defines the grid (square, isometric or hexagonal); empty tiles are walkable,
/// except with `emptyBlocks`; ids in `blockedTiles` ("1,2,5") are walls.
@Component("navigationRegion")
public struct NavigationRegion: Equatable {
    /// Entity with the `tilemap` component.
    public var tilemap: Entity?
    public var blockedTiles: String = ""
    /// Only cells with a tile are walkable (floor), instead of only empty ones.
    public var emptyBlocks = false
    public var allowDiagonals = true
    public init() {}
}

/// Navigation link (`NavigationLink2D`): connects point `start` to `end` (local to the entity) in `region`; agents can cross it
/// as if the two cells were neighbors (stairs, portals, jumps).
@Component("navigationLink")
public struct NavigationLink: Equatable {
    public var region: Entity?
    public var start: SIMD2<Float> = SIMD2(-32, 0)
    public var end: SIMD2<Float> = SIMD2(32, 0)
    public var bidirectional = true
    public init() {}
}

/// Navigation obstacle (`NavigationObstacle2D`): grid cells whose center is within `radius` pixels of the entity become walls
/// in all regions.
@Component("navigationObstacle")
public struct NavigationObstacle: Equatable {
    @Prop(min: 0) public var radius: Float = 24
    public var enabled = true
    public init() {}
}

/// Navigation agent (`NavigationAgent2D`): finds the path to `target` (world) within `region` and exposes the next point
/// in `nextPosition`. With `speed > 0` it moves the entity itself.
@Component("navigationAgent")
public struct NavigationAgent: Equatable {
    /// Entity with the `navigationRegion` component.
    public var region: Entity?
    public var target: SIMD2<Float> = .zero
    @Prop(min: 0) public var speed: Float = 0
    @Prop(min: 0) public var targetDistance: Float = 4
    @Prop(usage: .readOnly) public var nextPosition: SIMD2<Float> = .zero
    @Prop(usage: .readOnly) public var finished = true
    @Prop(usage: .readOnly) public var reachable = true
    public init() {}
}

public enum LightKind: String, FieldEnum { case point, directional }

/// Approximate 2D light (`PointLight2D`; with `kind = directional`, `DirectionalLight2D`: adds `color × energy` over the whole screen): **additive** radial glow of `radius` pixels, drawn over the scene. Combine with
/// `canvasModulate` to darken the rest. With `shadows`, `lightOccluder`s block the glow. Sprites with `normalMap` are lit by up to 8 lights (per-pixel diffuse, no
/// shadows and no specular); the additive glow still adds on top.
@Component("light")
public struct Light2D: Equatable {
    public var kind: LightKind = .point
    public var color: SIMD4<Float> = SIMD4(1, 1, 1, 1)
    @Prop(min: 0) public var energy: Float = 1
    @Prop(min: 0) public var radius: Float = 128
    /// Light height above the plane, in pixels (for `normalMap`): lower = grazing light, more relief.
    @Prop(min: 1) public var height: Float = 40
    /// Specular highlight intensity on sprites with `shininess` (0 = none).
    @Prop(min: 0) public var specular: Float = 0
    public var enabled = true
    /// Casts shadows from `lightOccluder`s (`point` only): the lit area is the visibility polygon from the light.
    public var shadows = false
    public init() {}
}

/// Light occluder (`LightOccluder2D`): polygon ("x y" per line text) that blocks light from `light`s with `shadows`.
@Component("lightOccluder")
public struct LightOccluder: Equatable {
    @Prop(multiline: true) public var points: String = "-16 -16\n16 -16\n16 16\n-16 16"
    public var closed = true
    public init() {}
}

/// Ambient color (`CanvasModulate`): multiplies the whole screen (scene darkness with `Light2D`).
@Component("canvasModulate")
public struct CanvasModulate: Equatable {
    public var color: SIMD4<Float> = SIMD4(0.2, 0.2, 0.3, 1)
    public var enabled = true
    public init() {}
}

public enum BodyType: String, FieldEnum { case dynamic, kinematic, `static` }

@Component("rigidBody")
public struct RigidBody: Equatable {
    public var type: BodyType = .dynamic
    @Prop(min: 0) public var density: Float = 1
    @Prop(min: 0, max: 1, step: 0.01) public var friction: Float = 0.2
    @Prop(min: 0, max: 1, step: 0.01) public var restitution: Float = 0.2
    @Prop(min: 0) public var linearDamping: Float = 0.1
    @Prop(min: 0) public var angularDamping: Float = 0.1
    /// 0 = unaffected by gravity.
    @Prop(min: 0) public var gravityScale: Float = 1
    public var lockRotation = false
    public var continuousDetection = false
    public init() {}
}

/// Particle emitter. Same parameters as `SKEmitterNode`; ranges (`*Range`) are ± around the value.
/// Angles in radians in Forge convention (positive = clockwise, Y down); acceleration in px/s².
@Component("particleEmitter")
public struct ParticleEmitter: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    @Prop(min: 0) public var birthRate: Float = 50
    /// 0 = emits forever.
    @Prop(min: 0) public var maxParticles: Int = 0
    @Prop(min: 0) public var lifetime: Float = 1
    @Prop(min: 0) public var lifetimeRange: Float = 0
    public var speed: Float = 0
    public var speedRange: Float = 0
    @Prop(angle: true) public var angle: Float = 0
    @Prop(angle: true) public var angleRange: Float = 0
    public var acceleration: SIMD2<Float> = .zero
    public var positionRange: SIMD2<Float> = .zero
    public var startScale: Float = 1
    public var scaleRange: Float = 0
    public var scaleSpeed: Float = 0
    @Prop(angle: true) public var startRotation: Float = 0
    @Prop(angle: true) public var rotationSpeed: Float = 0
    public var startColor: SIMD4<Float> = .one
    public var alphaSpeed: Float = 0
    public var blend: BlendMode = .alpha
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

extension ComponentRegistry {
    /// Registry with the standard components. Users add their own with `register`.
    public static func standard() -> ComponentRegistry {
        var r = ComponentRegistry()
        do {
            try r.register(Transform.self)
            try r.register(Sprite.self)
            try r.register(Text.self)
            try r.register(Camera.self)
            try r.register(AudioSource.self)
            try r.register(Collider.self)
            try r.register(RigidBody.self)
            try r.register(CountdownTimer.self)
            try r.register(RayCast.self)
            try r.register(Parallax.self)
            try r.register(Line2D.self)
            try r.register(Polygon2D.self)
            try r.register(GamePath.self)
            try r.register(PathFollower.self)
            try r.register(CanvasLayer.self)
            try r.register(CollisionShape.self)
            try r.register(UIButton.self)
            try r.register(ProgressBar.self)
            try r.register(LineEdit.self)
            try r.register(ScrollContainer.self)
            try r.register(ItemList.self)
            try r.register(UITheme.self)
            try r.register(RichText.self)
            try r.register(Bone2D.self)
            try r.register(Skeleton2D.self)
            try r.register(NavigationLink.self)
            try r.register(NavigationObstacle.self)
            try r.register(ShapeCast.self)
            try r.register(RemoteTransform.self)
            try r.register(AudioListener.self)
            try r.register(PinJointComponent.self)
            try r.register(SpringJointComponent.self)
            try r.register(GrooveJointComponent.self)
            try r.register(ScrollBar.self)
            try r.register(ReferenceRect.self)
            try r.register(VirtualJoystick.self)
            try r.register(HTTPRequestNode.self)
            try r.register(VideoPlayer.self)
            try r.register(GraphEdit.self)
            try r.register(GraphNode.self)
            try r.register(FileDialog.self)
            try r.register(Mesh2D.self)
            try r.register(MultiSprite.self)
            try r.register(SubViewport.self)
            try r.register(CanvasGroup.self)
            try r.register(BackBufferCopy.self)
            try r.register(AspectContainer.self)
            try r.register(Foldable.self)
            try r.register(AnimationTree.self)
            try r.register(SplitContainer.self)
            try r.register(CanvasItem.self)
            try r.register(TabContainer.self)
            try r.register(ColorPicker.self)
            try r.register(Slider.self)
            try r.register(SpinBox.self)
            try r.register(NinePatch.self)
            try r.register(UIContainer.self)
            try r.register(NavigationRegion.self)
            try r.register(NavigationAgent.self)
            try r.register(Light2D.self)
            try r.register(LightOccluder.self)
            try r.register(CanvasModulate.self)
            try r.register(VisibilityNotifier.self)
            try r.register(AnimationPlayer.self)
            try r.register(AnimatedSprite.self)
            try r.register(CharacterController.self)
            try r.register(Tilemap.self)
            try r.register(ParticleEmitter.self)
        } catch { fatalError("duplicate standard component name: \(error)") }
        return r
    }
}
