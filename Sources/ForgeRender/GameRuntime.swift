// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeInput
import ForgePhysics
import ForgeScene
import Metal

/// The running game: `Simulation` (fixed step, systems, pause) + `SceneManager` + `SceneRenderer`.
/// Works without a window: `step(frames:)` is deterministic and `encode` draws into any encoder (offscreen
/// in tests, `CAMetalLayer` in `ForgeView`).
public final class GameRuntime {
    public var simulation: Simulation
    public var scenes: SceneManager
    public let renderer: SceneRenderer
    /// Events from any thread land here (`ForgeView`, keyboard, gamepad); the loop drains them at frame points.
    public let inputBuffer = InputBuffer()
    public private(set) var input = InputState()
    /// Code-driven `Tween`: `runtime.tweens.start(entity, path: "transform.position", to: .vec2(...), duration: 0.5)`.
    public let tweens = TweenSystem()
    /// Performs `httpRequest` components.
    public let http = HTTPRequestSystem()
    /// Pixels per window point (updated by `ForgeView`): the pointer arrives in points, the screen is in pixels.
    public var pointScale: Float = 1
    private var wasBackspace = false, wasEnter = false, wasMouseDown = false, wasTab = false, wasActivate = false
    private var lastArrows = SIMD2<Int>.zero
    private var wasCopy = false, wasCut = false, wasPaste = false
    private var lastClick: (time: Double, position: SIMD2<Float>) = (-10, .zero)
    private var wasLeft = false, wasRight = false, wasHome = false, wasEnd = false, wasDelete = false, wasSelectAll = false
    /// Game time in seconds (sum of the unpaused fixed steps); this is the shaders' `time`.
    public private(set) var elapsed: Double = 0
    /// 2D physics (port of GodotPhysics2D): the world's `Collider` and `RigidBody` are simulated every fixed step.
    public let physics = PhysicsWorld()
    /// `AnimatedSprite` animations: advance every render frame.
    public let animations = AnimationSystem()
    /// `animationPlayer`: tracks that change fields through `FieldPath`.
    public let animationPlayers = AnimationPlayerSystem()
    /// Cross-thread event queue: `ForgeView` and SwiftUI only enqueue; the loop is what touches the `World`.
    private let inbox = Inbox()

    public init(device: MTLDevice, registry: ComponentRegistry = .standard(), assetsRoot: URL? = nil) throws {
        simulation = Simulation()
        scenes = SceneManager(registry: registry)
        renderer = try SceneRenderer(device: device)
        // input timing contract: drain before every fixed step and before `update`
        simulation.updateSchedule.add(ClosureSystem { [unowned self] world, dt in animations.update(&world, dt: dt) }, priority: -100)
        simulation.updateSchedule.add(ClosureSystem { world, _ in AnimationTreeSystem.update(&world) }, priority: -92)
        simulation.updateSchedule.add(ClosureSystem { [unowned self] world, dt in
            animationPlayers.update(&world, dt: dt, registry: scenes.registry, entityByID: scenes.loaded.entityByID)
        }, priority: -90)
        simulation.updateSchedule.add(ClosureSystem { [unowned self] world, _ in http.update(&world) }, priority: -96)
        simulation.updateSchedule.add(ClosureSystem { [unowned self] world, dt in tweens.update(&world, dt: dt, registry: scenes.registry) }, priority: -95)
        simulation.physicsStep = { [unowned self, unowned renderer] world, dt in
            elapsed += dt
            TimerSystem.update(&world, dt: dt)
            TransformSystem.propagate(&world)
            PathSystem.update(&world, dt: dt)
            RemoteTransformSystem.update(&world)
            CameraSystem.update(&world, dt: dt)
            NavigationSystem.update(&world, dt: dt)
            UISystem.layout(&world)
            TransformSystem.propagate(&world)
            let pointer = uiPointer()
            let wheel = Float(-input.takeScroll())
            UISystem.updateScroll(&world, pointer: pointer, wheel: wheel)
            UISystem.updateLists(&world, pointer: pointer, wheel: wheel)
            FileDialogSystem.update(&world)
            UISystem.updateRanges(&world, pointer: pointer)
            UISystem.updateSplits(&world, pointer: pointer)
            UISystem.updateAspectAndFoldables(&world, pointer: pointer)
            UISystem.updateExtras(&world, pointer: pointer)
            GraphSystem.update(&world, pointer: pointer)
            UISystem.updateTabsAndColors(&world, pointer: pointer)
            UISystem.layout(&world)
            TransformSystem.propagate(&world)
            UISystem.applyThemes(&world)
            UISystem.updateButtons(&world, pointer: pointer)
            let tab = input.isKeyDown(.tab), activate = input.isKeyDown(.returnKey) || input.isKeyDown(.space)
            let typing = UISystem.hasFocusedField(world)
            let shift = input.isKeyDown(.leftShift) || input.isKeyDown(.rightShift)
            let arrows = SIMD2<Int>((input.isKeyDown(.right) ? 1 : 0) - (input.isKeyDown(.left) ? 1 : 0), (input.isKeyDown(.down) ? 1 : 0) - (input.isKeyDown(.up) ? 1 : 0))
            UISystem.updateFocus(&world, step: tab && !wasTab && !typing ? (shift ? -1 : 1) : 0, activate: activate && !wasActivate && !typing,
                                 direction: arrows != lastArrows && !typing ? arrows : .zero)
            lastArrows = arrows
            wasTab = tab; wasActivate = activate
            let typed = UISystem.hasFocusedField(world) ? input.takeText() : ""
            let back = input.isKeyDown(.backspace), enter = input.isKeyDown(.returnKey)
            let left = input.isKeyDown(.left), right = input.isKeyDown(.right), home = input.isKeyDown(.home), endKey = input.isKeyDown(.end)
            let del = input.isKeyDown(.deleteForward)
            let command = input.isKeyDown(.leftCommand) || input.isKeyDown(.rightCommand) || input.isKeyDown(.leftControl) || input.isKeyDown(.rightControl)
            let all = input.isKeyDown(.a) && command
            let copyKey = input.isKeyDown(.c) && command, cutKey = input.isKeyDown(.x) && command, pasteKey = input.isKeyDown(.v) && command
            let pasted = pasteKey && !wasPaste && UISystem.hasFocusedField(world) ? Clipboard.get() : ""
            let copied = UISystem.updateLineEdits(
                &world, pointer: pointer, typed: typed + pasted, backspaces: back && !wasBackspace ? 1 : 0, enters: enter && !wasEnter ? 1 : 0,
                moves: (right && !wasRight ? 1 : 0) - (left && !wasLeft ? 1 : 0), extend: shift, home: home && !wasHome, end: endKey && !wasEnd,
                selectAll: all && !wasSelectAll, deletes: del && !wasDelete ? 1 : 0,
                copy: copyKey && !wasCopy, cut: cutKey && !wasCut, caretAt: { [renderer] field, x in renderer.caretIndex(for: field, x: x) })
            if let copied { Clipboard.set(copied) }
            wasBackspace = back; wasEnter = enter; wasLeft = left; wasRight = right; wasHome = home; wasEnd = endKey; wasDelete = del; wasSelectAll = all
            wasCopy = copyKey; wasCut = cutKey; wasPaste = pasteKey
            physics.step(&world, dt: dt)
            TransformSystem.propagate(&world)
            renderer.particles.update(&world, dt: dt)
        }
        simulation.onFramePoint = { [unowned self] point in
            let flush: FlushPoint
            switch point {
            case .beforeFixedStep(let p, let c): flush = .beforeFixedStep(physicsFrame: p, completedProcessFrames: c)
            case .beforeUpdate(let p, let n): flush = .beforeUpdate(completedPhysicsFrames: p, processFrame: n)
            }
            input.flush(inputBuffer.drain(), at: flush)
        }
        assetsRootURL = assetsRoot
        if let root = assetsRoot {
            let loader = FileTextureLoader(root: root)
            renderer.loader = { loader.load($0) }
            animations.loader = { ref in AssetRef.isValidPath(ref.path) ? (try? Data(contentsOf: root.appendingPathComponent(ref.path))).flatMap { try? SpriteFrames.read(Array($0)) } : nil }
            animationPlayers.loader = { ref in AssetRef.isValidPath(ref.path) ? (try? Data(contentsOf: root.appendingPathComponent(ref.path))).flatMap { try? AnimationLibrary.read(Array($0)) } : nil }
            renderer.video.resolver = { ref in AssetRef.isValidPath(ref.path) ? root.appendingPathComponent(ref.path) : nil }
            renderer.shaderLoader = { ref in AssetRef.isValidPath(ref.path) ? try? String(contentsOf: root.appendingPathComponent(ref.path), encoding: .utf8) : nil }
        }
    }

    public private(set) var project = ProjectSettings()
    private var assetsRootURL: URL?

    /// Applies `forge.project.json`: clock, time scale, background color and the main scene (if present and readable).
    /// Returns the diagnostics from loading the main scene.
    @discardableResult
    public func apply(_ settings: ProjectSettings) -> [Diagnostic] {
        project = settings
        simulation.clock.physicsTicksPerSecond = settings.physicsTicksPerSecond
        simulation.clock.maxPhysicsStepsPerFrame = settings.maxPhysicsStepsPerFrame
        simulation.timeScale = settings.timeScale
        physics.gravity = settings.gravity
        guard let main = settings.mainScene else { return [] }
        guard let root = assetsRootURL, AssetRef.isValidPath(main.path) else {
            return [Diagnostic(.error, "mainScene", "no assets root or the path is invalid: \(main.path)")]
        }
        do { return load(try SceneFile.read(contentsOf: root.appendingPathComponent(main.path))) } catch {
            return [Diagnostic(.error, "mainScene", "\(main.path): \(error)")]
        }
    }

    /// Reads `forge.project.json` from `url` and applies it; the assets root is the file's folder.
    @discardableResult
    public func loadProject(at url: URL) throws -> [Diagnostic] {
        assetsRootURL = url.deletingLastPathComponent()
        let loader = FileTextureLoader(root: url.deletingLastPathComponent())
        renderer.loader = { loader.load($0) }
        let root = url.deletingLastPathComponent()
        animationPlayers.loader = { ref in AssetRef.isValidPath(ref.path) ? (try? Data(contentsOf: root.appendingPathComponent(ref.path))).flatMap { try? AnimationLibrary.read(Array($0)) } : nil }
        animations.loader = { ref in AssetRef.isValidPath(ref.path) ? (try? Data(contentsOf: root.appendingPathComponent(ref.path))).flatMap { try? SpriteFrames.read(Array($0)) } : nil }
        return apply(try ProjectSettings.read(contentsOf: url))
    }

    /// Input query from the game: `runtime.input.justPressed("jump", .update(frame:))`.
    public func defineAction(_ name: String, _ definition: ActionDefinition) { input.define(name, definition) }

    @discardableResult
    public func load(_ scene: SceneFile) -> [Diagnostic] { scenes.change(to: scene, in: &simulation.world) }

    /// Runs `work` on the loop thread before the next frame (the only safe way to touch the `World` from outside).
    public func enqueue(_ work: @escaping @Sendable (GameRuntime) -> Void) { inbox.push(work) }

    /// One frame with the real elapsed time (display link). Returns what the clock decided.
    @discardableResult
    public func tick(realDelta: Double) -> FrameTime {
        inbox.drain().forEach { $0(self) }
        return simulation.advance(realDelta: realDelta)
    }

    /// Advances exactly `frames` fixed steps (tests, replays).
    public func step(frames: Int) {
        inbox.drain().forEach { $0(self) }
        simulation.step(frames: frames)
    }

    /// Current pointer for the UI, or `nil` if the mouse never moved.
    private func uiPointer() -> UIPointer? {
        let m = input.mousePosition
        guard m.x.isFinite, m.y.isFinite else { return nil }
        let window = SIMD2(Float(m.x), Float(m.y)) * pointScale
        let map = renderer.pointerMapping
        let canvas = map.windowToCanvas.xform(window)
        let down = input.mouseButtonsDown.contains(0)
        defer { wasMouseDown = down }
        let pressed = down && !wasMouseDown
        var double = false
        if pressed {
            double = elapsed - lastClick.time < 0.35 && (window - lastClick.position).length < 6 * max(pointScale, 1)
            lastClick = double ? (-10, window) : (elapsed, window)   // a third click restarts the count
        }
        return UIPointer(canvas: canvas, world: map.canvasToWorld.xform(canvas), down: down, justPressed: pressed, doubleClick: double)
    }

    @discardableResult
    public func encode(viewport: (width: Int, height: Int), into encoder: MTLRenderCommandEncoder) -> SceneRenderer.Stats {
        renderer.sprites.time = Float(elapsed)
        return renderer.encode(world: &simulation.world, viewport: viewport, stretch: project.stretch.mode == .disabled ? nil : project.stretch, into: encoder)
    }
}

private final class Inbox: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [@Sendable (GameRuntime) -> Void] = []
    func push(_ w: @escaping @Sendable (GameRuntime) -> Void) { lock.lock(); items.append(w); lock.unlock() }
    func drain() -> [@Sendable (GameRuntime) -> Void] { lock.lock(); defer { lock.unlock() }; let r = items; items = []; return r }
}
