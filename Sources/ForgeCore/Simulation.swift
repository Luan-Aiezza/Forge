// Copyright © 2026 Luan Aiezza.

/// Runs the frame contract: fixed-step clock, phases, stages, pause, flush points and the
/// physics server step.
///
/// Tests use `step(frames:)`, which does not depend on real time or a display link.
/// Where we are in the frame (used to stamp input events).
public enum FramePoint: Sendable, Equatable {
    /// Start of a fixed step, after `physicsFrames += 1`.
    case beforeFixedStep(physicsFrame: UInt64, completedProcessFrames: UInt64)
    /// Start of `update`, after `processFrames += 1` and all of the frame's fixed steps.
    case beforeUpdate(completedPhysicsFrames: UInt64, processFrame: UInt64)
}

public struct Simulation {
    public var world = World()
    public var fixedSchedule = Schedule()
    public var updateSchedule = Schedule()
    public var clock: FixedStepClock

    /// Multiplies the `dt` given to systems. Does **not** change the fixed step rate (as in Godot).
    public var timeScale: Double = 1
    /// Pause: `pausable` systems stop and the physics server is inactive for everyone.
    public var isPaused = false

    /// Start of each fixed step, before systems: flush input, `prev := curr` for moved
    /// transforms, deliver the previous step's contacts.
    public var onFixedPrepare: ((inout World) -> Void)?
    /// Frame points with counters **already updated** (the hook does not read the `Simulation`,
    /// which is under exclusive access): this is where input is flushed.
    public var onFramePoint: ((FramePoint) -> Void)?
    /// The physics server step. Runs **after** game code and only when not paused.
    public var physicsStep: ((inout World, Double) -> Void)?
    /// Pending scene change: runs between the `main` and `late` systems of the `update` phase.
    public var onSceneChange: ((inout World) -> Void)?

    public private(set) var physicsFrames: UInt64 = 0
    public private(set) var processFrames: UInt64 = 0
    /// Fraction of the next fixed step already elapsed, for render interpolation.
    public private(set) var interpolationFraction = 0.0
    /// Delta without the discard adjustment, which is what rendering receives.
    public private(set) var renderStep = 0.0

    public init(clock: FixedStepClock = FixedStepClock()) {
        self.clock = clock
    }

    /// Advances one render frame with the real elapsed time (display link). Returns what the
    /// clock decided.
    @discardableResult
    public mutating func advance(realDelta: Double) -> FrameTime {
        let frame = clock.advance(realDelta: realDelta)
        run(physicsSteps: frame.physicsSteps, processStep: frame.processStep)
        interpolationFraction = frame.interpolationFraction
        renderStep = frame.rawProcessStep
        return frame
    }

    /// Advances exactly `frames` frames, each with 1 fixed step and 1 `update` lasting
    /// `1 / physicsTicksPerSecond`. Deterministic: this is what tests use.
    public mutating func step(frames: Int) {
        precondition(frames >= 0, "frames must not be negative")
        let dt = clock.physicsStep
        for _ in 0..<frames {
            run(physicsSteps: 1, processStep: dt)
            interpolationFraction = 0
            renderStep = dt
        }
    }

    // MARK: - Frame

    private mutating func run(physicsSteps: Int, processStep: Double) {
        let fixedDt = clock.physicsStep
        for _ in 0..<physicsSteps { runFixedStep(dt: fixedDt) }
        runUpdate(dt: processStep)
    }

    private mutating func runFixedStep(dt: Double) {
        physicsFrames += 1
        onFramePoint?(.beforeFixedStep(physicsFrame: physicsFrames, completedProcessFrames: processFrames))
        onFixedPrepare?(&world)

        var context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .fixedUpdate, stage: .main,
            isPaused: isPaused, frame: physicsFrames)
        fixedSchedule.run(stage: .main, &world, &context)
        context.commands.applyOperations(to: &world)

        context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .fixedUpdate, stage: .late,
            isPaused: isPaused, frame: physicsFrames, commands: context.commands)
        fixedSchedule.run(stage: .late, &world, &context)
        context.commands.applyOperations(to: &world)
        context.commands.applyDestroys(to: &world)

        // Physics simulates after game code; pausing turns it off for everyone.
        if !isPaused { physicsStep?(&world, dt * timeScale) }
    }

    private mutating func runUpdate(dt: Double) {
        processFrames += 1
        onFramePoint?(.beforeUpdate(completedPhysicsFrames: physicsFrames, processFrame: processFrames))
        var context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .update, stage: .main,
            isPaused: isPaused, frame: processFrames)
        updateSchedule.run(stage: .main, &world, &context)
        context.commands.applyOperations(to: &world)

        onSceneChange?(&world)

        context = SystemContext(
            dt: dt * timeScale, unscaledDt: dt, phase: .update, stage: .late,
            isPaused: isPaused, frame: processFrames, commands: context.commands)
        updateSchedule.run(stage: .late, &world, &context)
        context.commands.applyOperations(to: &world)
        context.commands.applyDestroys(to: &world)
    }
}

private extension SystemContext {
    init(
        dt: Double, unscaledDt: Double, phase: FramePhase, stage: SystemStage,
        isPaused: Bool, frame: UInt64, commands: Commands
    ) {
        self.init(dt: dt, unscaledDt: unscaledDt, phase: phase, stage: stage, isPaused: isPaused, frame: frame)
        self.commands = commands
    }
}
