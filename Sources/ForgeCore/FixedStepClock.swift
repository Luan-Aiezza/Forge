// Copyright © 2026 Luan Aiezza.

/// Result of advancing the clock by one render frame.
public struct FrameTime: Sendable, Equatable {
    /// Delta for `update` systems: the frame time minus whatever was discarded.
    public var processStep: Double
    /// Delta without the discard adjustment; this is what rendering receives (as in `Main::iteration`).
    public var rawProcessStep: Double
    /// Number of fixed steps to run this frame.
    public var physicsSteps: Int
    /// Fraction of the next fixed step already elapsed, in `[0, 1)`; used to interpolate rendering.
    public var interpolationFraction: Double
    /// Steps discarded for exceeding `maxPhysicsStepsPerFrame`. The corresponding time is lost on
    /// purpose so a long hitch does not cause a catch-up spiral.
    public var discardedSteps: Int
}

/// Converts each frame's real time into fixed simulation steps.
///
/// Port of Godot's `MainTimerSync::advance_core` and `advance_checked` (`main/main_timer_sync.cpp`):
/// a history of the last 12 frames keeps the number of steps per frame **constant** when timing
/// jitters (a 144 Hz display with 60 Hz physics does not alternate 1, 2, 1, 2 steps).
///
/// Difference from Godot: `DeltaSmoother` (which estimates the display refresh rate from clock
/// intervals) is not ported; on Apple platforms `CADisplayLink` already delivers vsync timestamps.
public struct FixedStepClock: Sendable {
    /// Frames of history used by the regularizer. 12 is what makes a 144 Hz monitor behave well
    /// with 60 Hz physics (see `main_timer_sync.h`).
    private static let controlSteps = 12

    public var physicsTicksPerSecond: Int
    /// Maximum steps per frame; the excess is discarded. Godot default: 8.
    public var maxPhysicsStepsPerFrame: Int
    /// Fraction of a step the clock may overshoot before the step count changes relative to the
    /// recent pattern. Godot default: 0.5.
    public var jitterFix: Double
    /// Deterministic mode (like Godot's `--fixed-fps`): ignores real time, every frame lasts
    /// `1 / fixedFramesPerSecond` and nothing is discarded. `nil` uses real time.
    public var fixedFramesPerSecond: Int?

    private var timeAccum = 0.0
    private var timeDeficit = 0.0
    private var accumulatedPhysicsSteps: [Int]
    private var typicalPhysicsSteps: [Int]

    public init(
        physicsTicksPerSecond: Int = 60,
        maxPhysicsStepsPerFrame: Int = 8,
        jitterFix: Double = 0.5,
        fixedFramesPerSecond: Int? = nil
    ) {
        precondition(physicsTicksPerSecond > 0, "physicsTicksPerSecond must be positive")
        precondition(maxPhysicsStepsPerFrame > 0, "maxPhysicsStepsPerFrame must be positive")
        precondition(fixedFramesPerSecond.map { $0 > 0 } ?? true, "fixedFramesPerSecond must be positive")
        self.physicsTicksPerSecond = physicsTicksPerSecond
        self.maxPhysicsStepsPerFrame = maxPhysicsStepsPerFrame
        self.jitterFix = jitterFix
        self.fixedFramesPerSecond = fixedFramesPerSecond
        accumulatedPhysicsSteps = Array(0..<Self.controlSteps)
        typicalPhysicsSteps = Array(0..<Self.controlSteps)
    }

    /// Duration of one fixed step, in seconds.
    public var physicsStep: Double { 1.0 / Double(physicsTicksPerSecond) }

    /// Advances the clock by the real time elapsed since the previous frame.
    ///
    /// Non-finite or negative values become 0; delays above 1 hour are clamped to 1 hour
    /// (the step count `Int` must not overflow).
    public mutating func advance(realDelta: Double) -> FrameTime {
        var processStep = realDelta.isFinite ? min(max(realDelta, 0), 3600) : 0
        if let fps = fixedFramesPerSecond { processStep = 1.0 / Double(fps) }

        let step = physicsStep
        var result = advanceChecked(physicsStep: step, processStep: processStep)
        let raw = result.processStep

        var discarded = 0
        if fixedFramesPerSecond == nil, result.physicsSteps > maxPhysicsStepsPerFrame {
            discarded = result.physicsSteps - maxPhysicsStepsPerFrame
            result.processStep -= Double(discarded) * step
            result.physicsSteps = maxPhysicsStepsPerFrame
        }
        return FrameTime(
            processStep: result.processStep,
            rawProcessStep: raw,
            physicsSteps: result.physicsSteps,
            interpolationFraction: result.interpolationFraction,
            discardedSteps: discarded
        )
    }

    // MARK: - MainTimerSync port

    private struct Raw {
        var processStep: Double
        var physicsSteps: Int
        var interpolationFraction: Double
    }

    private static func clamp(_ value: inout Double, _ lower: Double, _ upper: Double) {
        if value < lower {
            value = lower
        } else if value > upper {
            value = upper
        }
    }

    private struct AverageSteps {
        var min: Double
        var max: Double
        var consistentFrames: Int
    }

    /// Best estimate of the average steps per frame and for how many frames it stays consistent.
    private func averagePhysicsSteps() -> AverageSteps {
        var lower = Double(typicalPhysicsSteps[0])
        var upper = lower + 1
        for i in 1..<Self.controlSteps {
            let typicalLower = Double(typicalPhysicsSteps[i])
            let currentMin = typicalLower / Double(i + 1)
            if currentMin > upper { return AverageSteps(min: lower, max: upper, consistentFrames: i) }
            if currentMin > lower { lower = currentMin }
            let currentMax = (typicalLower + 1) / Double(i + 1)
            if currentMax < lower { return AverageSteps(min: lower, max: upper, consistentFrames: i) }
            if currentMax < upper { upper = currentMax }
        }
        return AverageSteps(min: lower, max: upper, consistentFrames: Self.controlSteps)
    }

    private struct TypicalBounds {
        var min: Int
        var max: Int
        /// The history is inconsistent and the typical values must be rebuilt.
        var needsUpdate: Bool
    }

    /// "Typical" step bounds for this frame, given the history.
    private func typicalBounds() -> TypicalBounds {
        var minTypical = typicalPhysicsSteps[0]
        var maxTypical = minTypical + 1
        for i in 0..<(Self.controlSteps - 1) {
            let stepsLeftToMatchTypical = typicalPhysicsSteps[i + 1] - accumulatedPhysicsSteps[i]
            if stepsLeftToMatchTypical > maxTypical || stepsLeftToMatchTypical + 1 < minTypical {
                return TypicalBounds(min: minTypical, max: maxTypical, needsUpdate: true)
            }
            if stepsLeftToMatchTypical > minTypical { minTypical = stepsLeftToMatchTypical }
            if stepsLeftToMatchTypical + 1 < maxTypical { maxTypical = stepsLeftToMatchTypical + 1 }
        }
        return TypicalBounds(min: minTypical, max: maxTypical, needsUpdate: false)
    }

    private mutating func advanceCore(physicsStep: Double, processStep: Double) -> (processStep: Double, steps: Int) {
        let ticks = Double(physicsTicksPerSecond)
        timeAccum += processStep
        var steps = Int((timeAccum * ticks).rounded(.down))

        let bounds = typicalBounds()
        var updateTypical = bounds.needsUpdate

        // Keep the step count consistent with previous frames.
        if steps < bounds.min {
            let maxPossible = Int((timeAccum * ticks + jitterFix).rounded(.down))
            if maxPossible < bounds.min {
                steps = maxPossible
                updateTypical = true
            } else {
                steps = bounds.min
            }
        } else if steps > bounds.max {
            let minPossible = Int((timeAccum * ticks - jitterFix).rounded(.down))
            if minPossible > bounds.max {
                steps = minPossible
                updateTypical = true
            } else {
                steps = bounds.max
            }
        }
        steps = max(steps, 0)

        timeAccum -= Double(steps) * physicsStep
        recordSteps(steps, updateTypical: updateTypical)
        return (processStep, steps)
    }

    private mutating func recordSteps(_ steps: Int, updateTypical: Bool) {
        for i in stride(from: Self.controlSteps - 2, through: 0, by: -1) {
            accumulatedPhysicsSteps[i + 1] = accumulatedPhysicsSteps[i] + steps
        }
        accumulatedPhysicsSteps[0] = steps

        guard updateTypical else { return }
        for i in stride(from: Self.controlSteps - 1, through: 0, by: -1) {
            if typicalPhysicsSteps[i] > accumulatedPhysicsSteps[i] {
                typicalPhysicsSteps[i] = accumulatedPhysicsSteps[i]
            } else if typicalPhysicsSteps[i] < accumulatedPhysicsSteps[i] - 1 {
                typicalPhysicsSteps[i] = accumulatedPhysicsSteps[i] - 1
            }
        }
    }

    private mutating func advanceChecked(physicsStep: Double, processStep input: Double) -> Raw {
        var processStep = input
        // Godot computes this minimum in `float`; replicated to get the same result.
        var minOutputStep = Float(processStep / 8)
        minOutputStep = max(minOutputStep, 1e-6)

        // Compensate for the previous frame's deficit.
        processStep += timeDeficit

        let core = advanceCore(physicsStep: physicsStep, processStep: processStep)
        var outStep = core.processStep
        var outSteps = core.steps

        // The corrections below change `outStep`; keep the fixed difference to resync `timeAccum`.
        let processMinusAccum = outStep - timeAccum

        // 1st (least important): keep the step consistent with the recent average step count.
        let average = averagePhysicsSteps()
        if average.consistentFrames > 3 {
            Self.clamp(&outStep, average.min * physicsStep, average.max * physicsStep)
        }
        // 2nd: |deficit| < jitterFix * step.
        let maxClockDeviation = jitterFix * physicsStep
        Self.clamp(&outStep, processStep - maxClockDeviation, processStep + maxClockDeviation)
        // 3rd: `timeAccum` between 0 and one step.
        Self.clamp(&outStep, processMinusAccum, processMinusAccum + physicsStep)

        if outStep < Double(minOutputStep) { outStep = Double(minOutputStep) }

        timeAccum = outStep - processMinusAccum
        if timeAccum > physicsStep {
            let extra = Int((timeAccum * Double(physicsTicksPerSecond)).rounded(.down))
            timeAccum -= Double(extra) * physicsStep
            outSteps += extra
        }

        timeDeficit = processStep - outStep
        return Raw(processStep: outStep, physicsSteps: outSteps, interpolationFraction: timeAccum / physicsStep)
    }
}
