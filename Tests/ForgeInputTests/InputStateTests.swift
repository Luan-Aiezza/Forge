// Copyright © 2026 Luan Aiezza.

import ForgeCore
import Testing
@testable import ForgeInput

private func key(_ k: PhysicalKey, _ pressed: Bool, echo: Bool = false) -> InputEvent {
    .key(physical: k, pressed: pressed, echo: echo, modifiers: [])
}

@Suite struct InputStateTests {
    private func state() -> InputState {
        var s = InputState()
        s.define("jump", ActionDefinition([.key(.space), .gamepadButton(.a)]))
        s.define("right", ActionDefinition([.key(.d), .gamepadAxis(.leftX, direction: 1)], deadzone: 0.2))
        s.define("left", ActionDefinition([.key(.a), .gamepadAxis(.leftX, direction: -1)], deadzone: 0.2))
        return s
    }

    @Test func pressAndReleaseTrackKeysAndActions() {
        var s = state()
        s.flush([key(.space, true)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        #expect(s.isKeyDown(.space) && s.isPressed("jump") && s.strength("jump") == 1)
        s.flush([key(.space, false)], at: .beforeUpdate(completedPhysicsFrames: 1, processFrame: 2))
        #expect(!s.isKeyDown(.space) && !s.isPressed("jump") && s.strength("jump") == 0)
    }

    @Test func echoDoesNotChangeStateNorRestampThePress() {
        var s = state()
        s.flush([key(.space, true)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        s.flush([key(.space, true, echo: true), key(.space, true, echo: true)], at: .beforeUpdate(completedPhysicsFrames: 1, processFrame: 2))
        #expect(s.justPressed("jump", .update(frame: 1)) && !s.justPressed("jump", .update(frame: 2)))
        s.flush([key(.space, false, echo: true)], at: .beforeUpdate(completedPhysicsFrames: 2, processFrame: 3))
        #expect(s.isPressed("jump"))
    }

    @Test func justPressedStampsUpdateOfTheFlushAndTheNextFixedStep() {
        var s = state()
        // Frame 5 finished 4 fixed steps (physicsFrames = 4); flush at the start of update 5.
        s.flush([key(.space, true)], at: .beforeUpdate(completedPhysicsFrames: 4, processFrame: 5))
        #expect(s.justPressed("jump", .update(frame: 5)))
        #expect(!s.justPressed("jump", .update(frame: 6)) && !s.justPressed("jump", .update(frame: 4)))
        #expect(s.justPressed("jump", .fixedUpdate(frame: 5)))          // first step of frame 6
        #expect(!s.justPressed("jump", .fixedUpdate(frame: 4)) && !s.justPressed("jump", .fixedUpdate(frame: 6)))
    }

    @Test func agileFlushBeforeAFixedStepReactsInThatVeryStep() {
        var s = state()
        // Fixed step 7 just started (physicsFrames already = 7); 6 process frames complete.
        s.flush([key(.space, true)], at: .beforeFixedStep(physicsFrame: 7, completedProcessFrames: 6))
        #expect(s.justPressed("jump", .fixedUpdate(frame: 7)) && s.justPressed("jump", .update(frame: 7)))
    }

    @Test func aTapPressedAndReleasedInTheSameBatchStillCountsAsJustPressed() {
        var s = state()
        s.flush([key(.space, true), key(.space, false)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        #expect(!s.isPressed("jump"))
        #expect(s.justPressed("jump", .update(frame: 1)) && s.justReleased("jump", .update(frame: 1)))
        #expect(s.justPressed("jump", .fixedUpdate(frame: 1)) && s.justReleased("jump", .fixedUpdate(frame: 1)))
    }

    @Test func twoBindingsKeepTheActionPressedUntilBothAreReleased() {
        var s = state()
        let at = FlushPoint.beforeUpdate(completedPhysicsFrames: 0, processFrame: 1)
        s.flush([key(.space, true), .gamepadButton(device: 0, button: .a, pressed: true, value: 1)], at: at)
        s.flush([key(.space, false)], at: .beforeUpdate(completedPhysicsFrames: 1, processFrame: 2))
        #expect(s.isPressed("jump") && !s.justReleased("jump", .update(frame: 2)))
        s.flush([.gamepadButton(device: 0, button: .a, pressed: false, value: 0)], at: .beforeUpdate(completedPhysicsFrames: 2, processFrame: 3))
        #expect(!s.isPressed("jump") && s.justReleased("jump", .update(frame: 3)))
    }

    @Test func axisDeadzoneAndStrengthRemapLikeGodot() {
        var s = state()
        let at = FlushPoint.beforeUpdate(completedPhysicsFrames: 0, processFrame: 1)
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: 0.15)], at: at)
        #expect(!s.isPressed("right") && s.strength("right") == 0 && abs(s.rawStrength("right") - 0.15) < 1e-6)
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: 0.2)], at: at)
        #expect(s.isPressed("right") && s.strength("right") == 0)             // exactly at the limit: pressed, strength 0
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: 0.6)], at: at)
        #expect(abs(s.strength("right") - 0.5) < 1e-6)                        // (0.6 - 0.2) / 0.8
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: 1)], at: at)
        #expect(s.strength("right") == 1)
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: -0.6)], at: at)
        #expect(!s.isPressed("right") && s.isPressed("left") && abs(s.strength("left") - 0.5) < 1e-6)
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: 0)], at: at)
        #expect(!s.isPressed("left") && !s.isPressed("right"))
    }

    @Test func focusLossReleasesEverythingAndStampsTheRelease() {
        var s = state()
        s.flush([key(.d, true), key(.space, true), .gamepadAxis(device: 0, axis: .leftX, value: 1),
                 .mouseButton(button: 0, pressed: true, x: 1, y: 2)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        s.flush([.focus(false)], at: .beforeUpdate(completedPhysicsFrames: 3, processFrame: 4))
        #expect(!s.hasFocus && s.physicalKeysDown.isEmpty && s.mouseButtonsDown.isEmpty && s.gamepadAxes.isEmpty)
        #expect(!s.isPressed("right") && !s.isPressed("jump") && s.releasedByFocusLoss == 2)
        #expect(s.justReleased("jump", .update(frame: 4)) && s.justReleased("jump", .fixedUpdate(frame: 4)))
        // Regaining focus resurrects nothing: a key that is still held only counts on the next keyDown.
        s.flush([.focus(true)], at: .beforeUpdate(completedPhysicsFrames: 3, processFrame: 5))
        #expect(s.hasFocus && !s.isPressed("jump"))
    }

    @Test func disconnectingAGamepadReleasesItsActions() {
        var s = state()
        s.flush([.gamepadConnection(device: 1, name: "Pad", connected: true), .gamepadButton(device: 1, button: .a, pressed: true, value: 1)],
                at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        #expect(s.connectedGamepads[1] == "Pad" && s.isPressed("jump"))
        s.flush([.gamepadConnection(device: 1, name: "Pad", connected: false)], at: .beforeUpdate(completedPhysicsFrames: 1, processFrame: 2))
        #expect(s.connectedGamepads.isEmpty && !s.isPressed("jump") && s.justReleased("jump", .update(frame: 2)))
    }

    @Test func textAndMarkedTextAreSeparateFromKeys() {
        var s = state()
        s.flush([.marked("に"), .text("日本"), .text("語")], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        #expect(s.markedText == "に" && s.takeText() == "日本語" && s.takeText() == "")
        s.flush([.marked(nil)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 2))
        #expect(s.markedText == nil && s.physicalKeysDown.isEmpty)
    }

    @Test func bufferIsThreadSafeAndKeepsPerThreadOrder() async {
        let buffer = InputBuffer()
        await withTaskGroup(of: Void.self) { group in
            for t in 0..<8 {
                group.addTask {
                    for i in 0..<500 { buffer.push(.gamepadAxis(device: t, axis: .leftX, value: Float(i))) }
                }
            }
        }
        let events = buffer.drain()
        #expect(events.count == 4000 && buffer.count == 0)
        var last = [Int: Float]()
        for case .gamepadAxis(let device, _, let value) in events {
            #expect(value > last[device, default: -1])
            last[device] = value
        }
    }
}

/// The stamp contract against the real `Simulation` (ForgeCore) and the real fixed-step clock.
@Suite struct InputWithSimulationTests {
    private final class Probe: @unchecked Sendable {
        var input = InputState()
        let buffer = InputBuffer()
        var agile = false
        var lastPhysicsFrame: UInt64 = 0
        var lastProcessFrame: UInt64 = 0
        var fixedJustPressed: [UInt64] = []
        var updateJustPressed: [UInt64] = []
        var fixedJustReleased: [UInt64] = []
        var updateJustReleased: [UInt64] = []
        var fixedFrames: [UInt64] = []
    }

    /// Fixed step: optionally flushes input (agile), then reads.
    private struct FixedSystem: System {
        let probe: Probe
        mutating func update(_ world: inout World, _ context: inout SystemContext) {
            probe.lastPhysicsFrame = context.frame
            probe.fixedFrames.append(context.frame)
            if probe.agile {
                probe.input.flush(probe.buffer.drain(),
                                  at: .beforeFixedStep(physicsFrame: context.frame, completedProcessFrames: probe.lastProcessFrame))
            }
            if probe.input.justPressed("jump", .fixedUpdate(frame: context.frame)) { probe.fixedJustPressed.append(context.frame) }
            if probe.input.justReleased("jump", .fixedUpdate(frame: context.frame)) { probe.fixedJustReleased.append(context.frame) }
        }
    }

    /// Update: flushes input first (lower priority), then reads.
    private struct UpdateFlush: System {
        let probe: Probe
        mutating func update(_ world: inout World, _ context: inout SystemContext) {
            probe.lastProcessFrame = context.frame
            probe.input.flush(probe.buffer.drain(),
                              at: .beforeUpdate(completedPhysicsFrames: probe.lastPhysicsFrame, processFrame: context.frame))
        }
    }

    private struct UpdateRead: System {
        let probe: Probe
        mutating func update(_ world: inout World, _ context: inout SystemContext) {
            if probe.input.justPressed("jump", .update(frame: context.frame)) { probe.updateJustPressed.append(context.frame) }
            if probe.input.justReleased("jump", .update(frame: context.frame)) { probe.updateJustReleased.append(context.frame) }
        }
    }

    private func make(agile: Bool) -> (Simulation, Probe) {
        let probe = Probe()
        probe.agile = agile
        probe.input.define("jump", ActionDefinition([.key(.space)]))
        var sim = Simulation()
        sim.fixedSchedule.add(FixedSystem(probe: probe))
        sim.updateSchedule.add(UpdateFlush(probe: probe), priority: -100)
        sim.updateSchedule.add(UpdateRead(probe: probe), priority: 0)
        return (sim, probe)
    }

    @Test func nonAgileFlushSeesThePressInTheUpdateOfThatFrameAndTheNextFixedStep() {
        var (sim, probe) = make(agile: false)
        sim.step(frames: 2)
        probe.buffer.push(key(.space, true))           // arrived between frames 2 and 3
        sim.step(frames: 3)
        // Frame 3: the fixed step runs BEFORE the flush (does not see it); update does. Fixed step 4 is the first that sees it.
        #expect(probe.updateJustPressed == [3])
        #expect(probe.fixedJustPressed == [4])
    }

    @Test func agileFlushSeesThePressInTheVeryNextFixedStep() {
        var (sim, probe) = make(agile: true)
        sim.step(frames: 2)
        probe.buffer.push(key(.space, true))
        sim.step(frames: 3)
        #expect(probe.fixedJustPressed == [3] && probe.updateJustPressed == [3])
    }

    @Test func aTapInsideOneBatchStillTriggersJustPressedAndJustReleased() {
        var (sim, probe) = make(agile: false)
        sim.step(frames: 1)
        probe.buffer.push(key(.space, true)); probe.buffer.push(key(.space, false))
        sim.step(frames: 3)
        #expect(!probe.input.isPressed("jump"))
        #expect(probe.updateJustPressed == [2] && probe.updateJustReleased == [2])
        #expect(probe.fixedJustPressed == [3] && probe.fixedJustReleased == [3])
    }

    @Test func aFrameWithSeveralFixedStepsReportsJustPressedOnlyInTheFirstAfterTheFlush() {
        var (sim, probe) = make(agile: false)
        sim.step(frames: 1)
        let t = sim.clock.physicsStep
        _ = sim.advance(realDelta: t)
        probe.buffer.push(key(.space, true))
        _ = sim.advance(realDelta: t)                   // normal frame: the flush happens here, in update
        // Now slow frames until one has 2 or more steps (the clock regularizes, so it grows gradually).
        var multi: [UInt64] = []
        var multiplier = 1.5
        while multi.count < 2, multiplier < 12 {
            let before = probe.fixedFrames.count
            _ = sim.advance(realDelta: t * multiplier)
            multi = Array(probe.fixedFrames[before...])
            multiplier += 0.5
        }
        #expect(multi.count >= 2, "no frame with 2 steps: \(probe.fixedFrames)")
        // Physics `justPressed` happened exactly once, on the first step after the flush.
        #expect(probe.fixedJustPressed.count == 1)
        #expect(probe.fixedJustPressed.first.map { probe.fixedFrames.contains($0) } == true)
    }

    @Test func randomFramePacingKeepsEveryTapExactlyOncePerPhase() {
        var rng = SystemRandomNumberGenerator()
        for trial in 0..<30 {
            var (sim, probe) = make(agile: trial % 2 == 0)
            var presses = 0
            var down = false
            for frame in 0..<200 {
                // At most one event per frame, so each stamp is unambiguous.
                if frame % 3 == 0 {
                    probe.buffer.push(key(.space, !down))
                    if !down { presses += 1 }
                    down.toggle()
                }
                let t = sim.clock.physicsStep
                _ = sim.advance(realDelta: t * Double.random(in: 0.05...2.6, using: &rng))
            }
            #expect(probe.updateJustPressed.count == presses, "trial \(trial)")
            #expect(Set(probe.updateJustPressed).count == probe.updateJustPressed.count)
            #expect(probe.fixedJustPressed.count <= presses)
            #expect(Set(probe.fixedJustPressed).count == probe.fixedJustPressed.count)
            #expect(probe.fixedJustPressed.allSatisfy { probe.fixedFrames.contains($0) })
            // Each press that had a fixed step after it produced exactly one physics `justPressed`.
            #expect(probe.fixedJustPressed.count >= presses - 2)
        }
    }
}
