// Copyright © 2026 Luan Aiezza.

import Foundation

/// Uma fonte que aciona uma ação.
public enum ActionBinding: Hashable, Sendable {
    case key(PhysicalKey)
    case gamepadButton(GamepadButton)
    /// `direction`: -1 ou +1; o eixo só conta quando inclinado nesse sentido.
    case gamepadAxis(GamepadAxis, direction: Int)
}

public struct ActionDefinition: Sendable {
    public var bindings: [ActionBinding]
    /// Padrão 0,2 (`InputMap::DEFAULT_DEADZONE`, `core/input/input_map.h:55`).
    public var deadzone: Float

    public init(_ bindings: [ActionBinding], deadzone: Float = 0.2) {
        self.bindings = bindings
        self.deadzone = deadzone
    }
}

/// Em que ponto do quadro o jogo consulta. Decide qual carimbo vale para `justPressed`/`justReleased`.
public enum QueryPhase: Sendable {
    case fixedUpdate(frame: UInt64)
    case update(frame: UInt64)
}

/// De onde o `flush` é chamado, para calcular os carimbos de quadro (ver `InputState.flush`).
public enum FlushPoint: Sendable {
    /// Início de um passo fixo (`Simulation.onFixedPrepare`, **depois** de `physicsFrames += 1`): "agile flushing" do Godot.
    case beforeFixedStep(physicsFrame: UInt64, completedProcessFrames: UInt64)
    /// Início do `update` (já com `processFrames += 1`), depois de todos os passos fixos do quadro.
    case beforeUpdate(completedPhysicsFrames: UInt64, processFrame: UInt64)

    var stamps: (physics: UInt64, process: UInt64) {
        switch self {
        case .beforeFixedStep(let p, let completed): return (p, completed + 1)
        case .beforeUpdate(let completed, let n): return (completed + 1, n)
        }
    }
}

/// Estado de entrada consultado pelo jogo. Port do modelo de `Input` + `InputMap` do Godot
/// (`core/input/input.cpp`): conjuntos de teclas físicas, estados de ação com **carimbo de quadro** de
/// pressionada/solta separados para física e processo, força com zona morta e liberação ao perder o foco.
///
/// "Só dá para reagir ao evento no **próximo** passo fixo" (comentário de `input.cpp:1114`): por isso o carimbo de
/// física é o do passo seguinte ao momento do `flush`, e o de processo é o do `update` seguinte.
public struct InputState: Sendable {
    private struct Action {
        var definition: ActionDefinition
        /// Força bruta por fonte (tecla = 1; eixo = |valor| no sentido certo; botão analógico = valor).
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
    /// Rolagem vertical acumulada desde a última `takeScroll()` (positivo = conteúdo sobe).
    public private(set) var pendingScroll = 0.0
    public private(set) var markedText: String?
    public private(set) var mousePosition = (x: 0.0, y: 0.0)
    public private(set) var mouseButtonsDown: Set<UInt8> = []
    /// Eventos que pediram para soltar tudo (perda de foco) e quantas ações foram soltas por isso.
    public private(set) var releasedByFocusLoss = 0

    private var actions: [String: Action] = [:]

    public init() {}

    public mutating func define(_ name: String, _ definition: ActionDefinition) {
        actions[name] = Action(definition: definition)
    }

    // MARK: consultas

    public func isKeyDown(_ key: PhysicalKey) -> Bool { physicalKeysDown.contains(key) }
    public func isPressed(_ action: String) -> Bool { actions[action]?.pressed ?? false }
    public func strength(_ action: String) -> Float { actions[action]?.strength ?? 0 }
    public func rawStrength(_ action: String) -> Float { actions[action]?.rawStrength ?? 0 }

    /// Verdadeiro no (único) passo/quadro seguinte à pressão. Como no Godot, **não** exige que a ação ainda esteja
    /// pressionada: um toque que subiu antes do passo continua contando (`legacy_just_pressed_behavior = false`).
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

    /// Rolagem acumulada desde a última chamada.
    public mutating func takeScroll() -> Double {
        defer { pendingScroll = 0 }
        return pendingScroll
    }

    /// Texto digitado desde a última chamada.
    public mutating func takeText() -> String {
        defer { pendingText = "" }
        return pendingText
    }

    // MARK: entrega

    /// Aplica os eventos drenados da `InputBuffer`. Chamar em pontos fixos do quadro (ADR 0015).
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

    /// Atualiza a força de uma fonte em todas as ações que a usam e recalcula `pressed`/`strength`.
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
            let dz = isAxis ? a.definition.deadzone : 0     // teclas e botões não têm zona morta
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

    /// Perda de foco: solta teclas, botões, eixos e ações (`Input::release_pressed_events`, `input.cpp:1705`).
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
