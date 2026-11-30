// Copyright © 2026 Luan Aiezza.

/// Fase do quadro em que um sistema roda.
public enum FramePhase: Sendable {
    /// Passo fixo (60 Hz por padrão): lógica de jogo que interage com a física.
    case fixedUpdate
    /// Uma vez por quadro de render.
    case update
}

/// Subdivisão de cada fase. `late` equivale à etapa do Godot em que rodam timers e tweens, que
/// acontece **depois** dos nós e **antes** das destruições adiadas.
public enum SystemStage: Sendable {
    case main
    case late
}

/// Como um sistema reage à pausa (equivale ao `process_mode` do Godot, no nível do sistema).
public enum ProcessMode: Sendable {
    /// Para quando o jogo está pausado.
    case pausable
    /// Roda sempre, pausado ou não.
    case always
    /// Roda só enquanto o jogo está pausado (menu de pausa).
    case whenPaused
}

/// Dados do quadro entregues a cada sistema.
public struct SystemContext: Sendable {
    /// Passo da fase, já multiplicado por `timeScale`.
    public var dt: Double
    /// Passo da fase sem `timeScale` (para timers com `ignore_time_scale`).
    public var unscaledDt: Double
    public let phase: FramePhase
    public let stage: SystemStage
    public let isPaused: Bool
    /// Número do passo fixo (em `fixedUpdate`) ou do quadro (em `update`), começando em 1.
    public let frame: UInt64
    /// Mudanças estruturais adiadas. São aplicadas nos pontos de flush da fase, nunca durante
    /// uma consulta (ver `Docs/ECS.md`).
    public var commands = Commands()

    public init(
        dt: Double, unscaledDt: Double, phase: FramePhase, stage: SystemStage = .main,
        isPaused: Bool = false, frame: UInt64 = 0
    ) {
        self.dt = dt
        self.unscaledDt = unscaledDt
        self.phase = phase
        self.stage = stage
        self.isPaused = isPaused
        self.frame = frame
    }
}

/// Lógica que roda a cada quadro (ou passo fixo) sobre o `World`.
public protocol System {
    mutating func update(_ world: inout World, _ context: inout SystemContext)
}

/// Lista ordenada de sistemas. A ordem de execução é **(prioridade, ordem de inserção)**, como o
/// Godot ordena nós por (prioridade, ordem da árvore). Prioridades menores rodam antes.
public struct Schedule {
    private struct Entry {
        var system: any System
        var stage: SystemStage
        var mode: ProcessMode
        var priority: Int
        var order: Int
    }

    private var entries: [Entry] = []
    private var nextOrder = 0

    public init() {}

    public var count: Int { entries.count }

    public mutating func add(
        _ system: some System, stage: SystemStage = .main, mode: ProcessMode = .pausable, priority: Int = 0
    ) {
        let entry = Entry(system: system, stage: stage, mode: mode, priority: priority, order: nextOrder)
        nextOrder += 1
        // Inserção estável: depois de todos com prioridade menor ou igual.
        let index = entries.firstIndex { $0.priority > priority } ?? entries.endIndex
        entries.insert(entry, at: index)
    }

    /// Roda os sistemas de um estágio que a pausa permite.
    public mutating func run(stage: SystemStage, _ world: inout World, _ context: inout SystemContext) {
        for i in entries.indices where entries[i].stage == stage {
            switch entries[i].mode {
            case .pausable: if context.isPaused { continue }
            case .whenPaused: if !context.isPaused { continue }
            case .always: break
            }
            entries[i].system.update(&world, &context)
        }
    }
}
