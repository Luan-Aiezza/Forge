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

/// Evento de entrada já traduzido para o vocabulário do Forge, independente da plataforma. É um valor simples,
/// `Sendable`: nasce em qualquer thread (main do AppKit, fila do GameController) e é entregue ao jogo pela
/// `InputBuffer`, que o drena num ponto fixo do quadro (ADR 0015).
public enum InputEvent: Equatable, Sendable {
    /// `echo`: repetição automática do teclado; não altera o estado (como no Godot).
    case key(physical: PhysicalKey, pressed: Bool, echo: Bool, modifiers: KeyModifiers)
    /// Texto confirmado (digitação ou IME). Separado de `key`: o jogo usa `key` para ação e `text` para campo de texto.
    case text(String)
    /// Composição de IME em andamento (`nil` = terminou).
    case marked(String?)
    case mouseButton(button: UInt8, pressed: Bool, x: Double, y: Double)
    case mouseMotion(x: Double, y: Double, dx: Double, dy: Double)
    case scroll(dx: Double, dy: Double, precise: Bool)
    case gamepadButton(device: Int, button: GamepadButton, pressed: Bool, value: Float)
    case gamepadAxis(device: Int, axis: GamepadAxis, value: Float)
    case gamepadConnection(device: Int, name: String, connected: Bool)
    /// Foco da janela/app: ao perder, o estado de teclas e botões é solto.
    case focus(Bool)
}

/// Fila de eventos segura entre threads: qualquer thread faz `push`; o dono do jogo faz `drain` num ponto
/// fixo do quadro. Equivale ao `buffered_events` + `flush_buffered_events` do Godot (`core/input/input.cpp`).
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
