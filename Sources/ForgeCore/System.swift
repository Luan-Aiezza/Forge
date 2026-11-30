// Copyright © 2026 Luan Aiezza.

/// Frame phase in which a system runs.
public enum FramePhase: Sendable {
    /// Fixed step (60 Hz by default): game logic that interacts with physics.
    case fixedUpdate
    /// Once per render frame.
    case update
}

/// Subdivision of each phase. `late` corresponds to the Godot step where timers and tweens run,
/// which happens **after** nodes and **before** deferred destroys.
public enum SystemStage: Sendable {
    case main
    case late
}

/// How a system reacts to pause (like Godot's `process_mode`, at system level).
public enum ProcessMode: Sendable {
    /// Stops while the game is paused.
    case pausable
    /// Always runs, paused or not.
    case always
    /// Runs only while the game is paused (pause menu).
    case whenPaused
}

/// Per-frame data handed to each system.
public struct SystemContext: Sendable {
    /// Phase step, already multiplied by `timeScale`.
    public var dt: Double
    /// Phase step without `timeScale` (for timers with `ignore_time_scale`).
    public var unscaledDt: Double
    public let phase: FramePhase
    public let stage: SystemStage
    public let isPaused: Bool
    /// Number of the fixed step (in `fixedUpdate`) or frame (in `update`), starting at 1.
    public let frame: UInt64
    /// Deferred structural changes. Applied at the phase's flush points, never during a query.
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

/// Logic that runs every frame (or fixed step) over the `World`.
public protocol System {
    mutating func update(_ world: inout World, _ context: inout SystemContext)
}

/// Ordered list of systems. Execution order is **(priority, insertion order)**, like Godot orders
/// nodes by (priority, tree order). Lower priorities run first.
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
        // Stable insertion: after everything with lower or equal priority.
        let index = entries.firstIndex { $0.priority > priority } ?? entries.endIndex
        entries.insert(entry, at: index)
    }

    /// Runs the systems of a stage that pause allows.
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
