// Copyright © 2026 Luan Aiezza.

import Foundation

/// A source that triggers an action.
public enum ActionBinding: Hashable, Sendable {
    case key(PhysicalKey)
    case gamepadButton(GamepadButton)
    /// `direction`: -1 or +1; the axis only counts when tilted in that direction.
    case gamepadAxis(GamepadAxis, direction: Int)
}

public struct ActionDefinition: Sendable {
    public var bindings: [ActionBinding]
    /// Default 0.2 (`InputMap::DEFAULT_DEADZONE`, `core/input/input_map.h:55`).
    public var deadzone: Float

    public init(_ bindings: [ActionBinding], deadzone: Float = 0.2) {
        self.bindings = bindings
        self.deadzone = deadzone
    }
}

/// At which point in the frame the game queries. Decides which stamp applies to `justPressed`/`justReleased`.
public enum QueryPhase: Sendable {
    case fixedUpdate(frame: UInt64)
    case update(frame: UInt64)
}

/// Where `flush` is called from, used to compute frame stamps (see `InputState.flush`).
public enum FlushPoint: Sendable {
    /// Start of a fixed step (`Simulation.onFixedPrepare`, **after** `physicsFrames += 1`): Godot's "agile flushing".
    case beforeFixedStep(physicsFrame: UInt64, completedProcessFrames: UInt64)
    /// Start of `update` (already with `processFrames += 1`), after all of the frame's fixed steps.
    case beforeUpdate(completedPhysicsFrames: UInt64, processFrame: UInt64)

    var stamps: (physics: UInt64, process: UInt64) {
        switch self {
        case .beforeFixedStep(let p, let completed): return (p, completed + 1)
        case .beforeUpdate(let completed, let n): return (completed + 1, n)
        }
    }
}

/// Input state queried by the game. Port of Godot's `Input` + `InputMap` model (`core/input/input.cpp`):
/// sets of physical keys, action states with separate pressed/released **frame stamps** for physics and
/// process, strength with deadzone, and release on focus loss.
///
/// "An event can only be reacted to on the **next** fixed step" (comment at `input.cpp:1114`): hence the physics
/// stamp is that of the step after the `flush`, and the process stamp is that of the next `update`.
public struct InputState: Sendable {
    private struct Action {
        var definition: ActionDefinition
        /// Raw strength per source (key = 1; axis = |value| in the right direction; analog button = value).
        var sources: [ActionBinding: Float] = [:]
        var pressed = false
        var strength: Float = 0
        var rawStrength: Float = 0
        var pressedPhysicsFrame = UInt64.max, pressedProcessFrame = UInt64.max
        var releasedPhysicsFrame = UInt64.max, releasedProcessFrame = UInt64.max
    }

    public private(set) var physicalKeysDown: Set<PhysicalKey> = []
    public private(set) var gamepadButtonsDown: [Int: Set<GamepadButton>] = [:]
    public private(set) var gamepadAxes: [Int: [GamepadAxis: Float]] = [:]
    public private(set) var connectedGamepads: [Int: String] = [:]
    public private(set) var hasFocus = true
    public private(set) var pendingText = ""
    /// Accumulated vertical scroll since the last `takeScroll()` (positive = content moves up).
    public private(set) var pendingScroll = 0.0
    public private(set) var markedText: String?
    public private(set) var mousePosition = (x: 0.0, y: 0.0)
    public private(set) var mouseButtonsDown: Set<UInt8> = []
    /// Events that asked to release everything (focus loss), and how many actions were released by it.
    public private(set) var releasedByFocusLoss = 0

    private var actions: [String: Action] = [:]

    public init() {}

    public mutating func define(_ name: String, _ definition: ActionDefinition) {
        actions[name] = Action(definition: definition)
    }

    // MARK: queries

    public func isKeyDown(_ key: PhysicalKey) -> Bool { physicalKeysDown.contains(key) }
    public func isPressed(_ action: String) -> Bool { actions[action]?.pressed ?? false }
    public func strength(_ action: String) -> Float { actions[action]?.strength ?? 0 }
    public func rawStrength(_ action: String) -> Float { actions[action]?.rawStrength ?? 0 }

    /// True on the (single) step/frame after the press. As in Godot, it does **not** require the action to still be
    /// pressed: a tap released before the step still counts (`legacy_just_pressed_behavior = false`).
    public func justPressed(_ action: String, _ phase: QueryPhase) -> Bool {
        guard let a = actions[action] else { return false }
        switch phase {
        case .fixedUpdate(let f): return a.pressedPhysicsFrame == f
        case .update(let f): return a.pressedProcessFrame == f
        }
    }

    public func justReleased(_ action: String, _ phase: QueryPhase) -> Bool {
        guard let a = actions[action] else { return false }
        switch phase {
        case .fixedUpdate(let f): return a.releasedPhysicsFrame == f
        case .update(let f): return a.releasedProcessFrame == f
        }
    }

    /// Scroll accumulated since the last call.
    public mutating func takeScroll() -> Double {
        defer { pendingScroll = 0 }
        return pendingScroll
    }

    /// Text typed since the last call.
    public mutating func takeText() -> String {
        defer { pendingText = "" }
        return pendingText
    }

    // MARK: delivery

    /// Applies the events drained from `InputBuffer`. Call at fixed points in the frame.
    public mutating func flush(_ events: [InputEvent], at point: FlushPoint) {
        let stamps = point.stamps
        for event in events { apply(event, stamps) }
    }

    private mutating func apply(_ event: InputEvent, _ stamps: (physics: UInt64, process: UInt64)) {
        switch event {
        case .key(let key, let pressed, let echo, _):
            guard !echo else { return }
            if pressed { physicalKeysDown.insert(key) } else { physicalKeysDown.remove(key) }
            setSource(.key(key), pressed ? 1 : 0, stamps)
        case .text(let s): pendingText += s
        case .marked(let s): markedText = s
        case .mouseButton(let button, let pressed, let x, let y):
            if pressed { mouseButtonsDown.insert(button) } else { mouseButtonsDown.remove(button) }
            mousePosition = (x, y)
        case .mouseMotion(let x, let y, _, _): mousePosition = (x, y)
        case .scroll(_, let dy, _): pendingScroll += dy
        case .gamepadButton(let device, let button, let pressed, let value):
            if pressed { gamepadButtonsDown[device, default: []].insert(button) } else { gamepadButtonsDown[device]?.remove(button) }
            setSource(.gamepadButton(button), pressed ? max(value, 0) : 0, stamps)
        case .gamepadAxis(let device, let axis, let value):
            gamepadAxes[device, default: [:]][axis] = value
            for direction in [-1, 1] {
                let sameDirection = (value < 0) == (direction < 0) || value == 0
                setSource(.gamepadAxis(axis, direction: direction), sameDirection ? abs(value) : 0, stamps)
            }
        case .gamepadConnection(let device, let name, let connected):
            if connected { connectedGamepads[device] = name } else {
                connectedGamepads[device] = nil
                gamepadButtonsDown[device] = nil
                gamepadAxes[device] = nil
                releaseSources { binding in
                    if case .gamepadButton = binding { return true }
                    if case .gamepadAxis = binding { return true }
                    return false
                }
                refreshAll(stamps)
            }
        case .focus(let focused):
            hasFocus = focused
            if !focused { releaseAll(stamps) }
        }
    }

    /// Updates a source's strength in every action that uses it and recomputes `pressed`/`strength`.
    private mutating func setSource(_ binding: ActionBinding, _ raw: Float, _ stamps: (physics: UInt64, process: UInt64)) {
        for name in actions.keys where actions[name]!.definition.bindings.contains(binding) {
            actions[name]!.sources[binding] = raw
            refresh(name, stamps)
        }
    }

    private mutating func refresh(_ name: String, _ stamps: (physics: UInt64, process: UInt64)) {
        guard var a = actions[name] else { return }
        var pressed = false
        var strength: Float = 0
        var raw: Float = 0
        for binding in a.definition.bindings {
            let value = a.sources[binding] ?? 0
            raw = max(raw, value)
            let isAxis: Bool = { if case .gamepadAxis = binding { return true } else { return false } }()
            let dz = isAxis ? a.definition.deadzone : 0     // keys and buttons have no deadzone
            guard value > 0, value >= dz else { continue }
            pressed = true
            let s: Float = dz >= 1 ? 1 : min(max((value - dz) / (1 - dz), 0), 1)
            strength = max(strength, s)
        }
        let was = a.pressed
        a.pressed = pressed
        a.strength = pressed ? strength : 0
        a.rawStrength = raw
        if pressed && !was { a.pressedPhysicsFrame = stamps.physics; a.pressedProcessFrame = stamps.process }
        if !pressed && was { a.releasedPhysicsFrame = stamps.physics; a.releasedProcessFrame = stamps.process }
        actions[name] = a
    }

    private mutating func releaseSources(where matches: (ActionBinding) -> Bool) {
        for name in actions.keys {
            for binding in actions[name]!.sources.keys where matches(binding) { actions[name]!.sources[binding] = 0 }
        }
    }

    private mutating func refreshAll(_ stamps: (physics: UInt64, process: UInt64)) {
        for name in actions.keys { refresh(name, stamps) }
    }

    /// Focus loss: releases keys, buttons, axes and actions (`Input::release_pressed_events`, `input.cpp:1705`).
    private mutating func releaseAll(_ stamps: (physics: UInt64, process: UInt64)) {
        physicalKeysDown.removeAll()
        mouseButtonsDown.removeAll()
        gamepadButtonsDown.removeAll()
        gamepadAxes.removeAll()
        markedText = nil
        let before = actions.values.filter(\.pressed).count
        releaseSources { _ in true }
        refreshAll(stamps)
        releasedByFocusLoss += before
    }
}
