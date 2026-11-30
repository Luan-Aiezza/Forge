// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeCore

/// Reproducible pseudo-random sequence (SplitMix64).
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct FixedStepClockTests {
    private func run(_ clock: inout FixedStepClock, deltas: [Double]) -> [FrameTime] {
        deltas.map { clock.advance(realDelta: $0) }
    }

    @Test func sixtyHertzDisplayGivesOneStepPerFrame() {
        var clock = FixedStepClock()
        let frames = run(&clock, deltas: Array(repeating: 1.0 / 60, count: 600))
        #expect(frames.allSatisfy { $0.physicsSteps == 1 })
        #expect(frames.allSatisfy { $0.discardedSteps == 0 })
    }

    @Test func fastDisplayDoesNotAlternateMoreThanOneStep() {
        // 144 Hz display with 60 Hz physics: the regularizer keeps 0 or 1 step per frame.
        var clock = FixedStepClock()
        let frames = run(&clock, deltas: Array(repeating: 1.0 / 144, count: 1440))
        #expect(frames.allSatisfy { $0.physicsSteps <= 1 })
        let total = frames.reduce(0) { $0 + $1.physicsSteps }
        #expect(abs(total - 600) <= 1)
    }

    @Test func slowDisplayRunsAStableNumberOfSteps() {
        // 30 Hz display: 2 steps per frame, without oscillating between 1 and 3.
        var clock = FixedStepClock()
        let frames = run(&clock, deltas: Array(repeating: 1.0 / 30, count: 300))
        #expect(frames.dropFirst(12).allSatisfy { $0.physicsSteps == 2 })
    }

    @Test func jitterRarelyChangesStepCountAndNeverDriftsFarFromRealTime() {
        // 60 Hz with +/-15% uncorrelated variation per frame: accumulated time behaves like a
        // random walk. The regularizer keeps 1 step on the vast majority of frames and only
        // corrects (0 or 2 steps) when the deviation exceeds half a step (`jitterFix`).
        var rng = SplitMix64(seed: 42)
        var clock = FixedStepClock()
        var real = 0.0
        var steps = 0
        var offFrames = 0
        var worstDrift = 0.0
        for frame in 0..<2000 {
            let d = (1.0 / 60) * Double.random(in: 0.85...1.15, using: &rng)
            real += d
            let f = clock.advance(realDelta: d)
            steps += f.physicsSteps
            if frame >= 12, f.physicsSteps != 1 { offFrames += 1 }
            #expect(f.physicsSteps <= 2)
            worstDrift = max(worstDrift, abs(real - Double(steps) / 60) * 60)
        }
        #expect(offFrames < 60)       // < 3% of frames
        #expect(worstDrift < 1.5)     // simulated time never strays more than 1.5 steps from real time
    }

    @Test func fractionStaysInRangeAndStepsAreConserved() {
        var rng = SplitMix64(seed: 7)
        var clock = FixedStepClock()
        var real = 0.0
        var steps = 0
        for _ in 0..<5000 {
            let d = Double.random(in: 0.004...0.03, using: &rng)
            real += d
            let f = clock.advance(realDelta: d)
            steps += f.physicsSteps
            #expect(f.interpolationFraction >= 0 && f.interpolationFraction < 1 + 1e-9)
            #expect(f.processStep > 0)
        }
        // Simulated time tracks real time to within a step (no discards in this regime).
        #expect(abs(Double(steps) / 60 - real) < 1.0 / 60 * 2)
    }

    @Test func longHitchIsDiscardedAboveTheLimit() {
        var clock = FixedStepClock()
        _ = run(&clock, deltas: Array(repeating: 1.0 / 60, count: 30))
        let hitch = clock.advance(realDelta: 1.0)
        #expect(hitch.physicsSteps == 8)
        #expect(hitch.discardedSteps > 0)
        #expect(hitch.processStep < hitch.rawProcessStep)
        // The next frame goes back to normal: no catch-up spiral.
        let next = clock.advance(realDelta: 1.0 / 60)
        #expect(next.physicsSteps <= 2)
        #expect(next.discardedSteps == 0)
    }

    @Test func fixedFramesPerSecondIgnoresRealTimeAndNeverDiscards() {
        var clock = FixedStepClock(fixedFramesPerSecond: 60)
        let frames = run(&clock, deltas: [0.001, 5.0, 0.2, 0])
        #expect(frames.allSatisfy { $0.physicsSteps == 1 && $0.discardedSteps == 0 })
    }

    @Test func invalidDeltasAreSanitized() {
        var clock = FixedStepClock()
        let a = clock.advance(realDelta: .nan)
        let b = clock.advance(realDelta: -3)
        let c = clock.advance(realDelta: .infinity)
        #expect(a.physicsSteps >= 0 && b.physicsSteps >= 0)
        #expect(c.physicsSteps <= clock.maxPhysicsStepsPerFrame)
    }

    @Test func customTickRateChangesTheStep() {
        var clock = FixedStepClock(physicsTicksPerSecond: 30)
        #expect(clock.physicsStep == 1.0 / 30)
        let frames = run(&clock, deltas: Array(repeating: 1.0 / 30, count: 60))
        #expect(frames.allSatisfy { $0.physicsSteps == 1 })
    }
}
