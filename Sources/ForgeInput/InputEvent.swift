// Copyright © 2026 Luan Aiezza.

import Foundation
import os

public enum GamepadButton: UInt8, Sendable, CaseIterable {
    case a, b, x, y, leftShoulder, rightShoulder, leftThumbstick, rightThumbstick
    case dpadUp, dpadDown, dpadLeft, dpadRight, menu, options, home
}

public enum GamepadAxis: UInt8, Sendable, CaseIterable {
    case leftX, leftY, rightX, rightY, leftTrigger, rightTrigger
}

public struct KeyModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let shift = KeyModifiers(rawValue: 1), control = KeyModifiers(rawValue: 2)
    public static let option = KeyModifiers(rawValue: 4), command = KeyModifiers(rawValue: 8)
    public static let capsLock = KeyModifiers(rawValue: 16)
}

/// Input event already translated into Forge's platform-independent vocabulary. A plain `Sendable` value:
/// it originates on any thread (AppKit main, GameController queue) and is delivered to the game through
/// `InputBuffer`, which drains it at a fixed point in the frame.
public enum InputEvent: Equatable, Sendable {
    /// `echo`: keyboard auto-repeat; does not change state (like Godot).
    case key(physical: PhysicalKey, pressed: Bool, echo: Bool, modifiers: KeyModifiers)
    /// Committed text (typing or IME). Separate from `key`: the game uses `key` for actions and `text` for text fields.
    case text(String)
    /// IME composition in progress (`nil` = finished).
    case marked(String?)
    case mouseButton(button: UInt8, pressed: Bool, x: Double, y: Double)
    case mouseMotion(x: Double, y: Double, dx: Double, dy: Double)
    case scroll(dx: Double, dy: Double, precise: Bool)
    case gamepadButton(device: Int, button: GamepadButton, pressed: Bool, value: Float)
    case gamepadAxis(device: Int, axis: GamepadAxis, value: Float)
    case gamepadConnection(device: Int, name: String, connected: Bool)
    /// Window/app focus: on loss, key and button state is released.
    case focus(Bool)
}

/// Thread-safe event queue: any thread can `push`; the game owner `drain`s at a fixed point in the frame.
/// Equivalent to Godot's `buffered_events` + `flush_buffered_events` (`core/input/input.cpp`).
public final class InputBuffer: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: [InputEvent]())
    public init() {}

    public func push(_ event: InputEvent) { lock.withLock { $0.append(event) } }

    public func drain() -> [InputEvent] {
        lock.withLock { events in
            defer { events.removeAll(keepingCapacity: true) }
            return events
        }
    }

    public var count: Int { lock.withLock { $0.count } }
}
