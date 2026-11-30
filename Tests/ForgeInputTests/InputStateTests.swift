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
        // Quadro 5 terminou 4 passos fixos (physicsFrames = 4); flush no início do update 5.
        s.flush([key(.space, true)], at: .beforeUpdate(completedPhysicsFrames: 4, processFrame: 5))
        #expect(s.justPressed("jump", .update(frame: 5)))
        #expect(!s.justPressed("jump", .update(frame: 6)) && !s.justPressed("jump", .update(frame: 4)))
        #expect(s.justPressed("jump", .fixedUpdate(frame: 5)))          // primeiro passo do quadro 6
        #expect(!s.justPressed("jump", .fixedUpdate(frame: 4)) && !s.justPressed("jump", .fixedUpdate(frame: 6)))
    }

    @Test func agileFlushBeforeAFixedStepReactsInThatVeryStep() {
        var s = state()
        // Passo fixo 7 acabou de começar (physicsFrames já = 7); 6 quadros de processo completos.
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
        #expect(s.isPressed("right") && s.strength("right") == 0)             // exatamente no limite: pressionada, força 0
        s.flush([.gamepadAxis(device: 0, axis: .leftX, value: 0.6)], at: at)
        #expect(abs(s.strength("right") - 0.5) < 1e-6)                        // (0,6 − 0,2) / 0,8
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
        // Voltar ao foco não ressuscita nada: a tecla que continua apertada só conta no próximo keyDown.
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

/// O contrato de carimbos com a `Simulation` real (ForgeCore) e o relógio de passo fixo de verdade.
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

    /// Passo fixo: opcionalmente descarrega o input (agile), depois lê.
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

    /// Update: descarrega o input primeiro (prioridade menor), depois lê.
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
        probe.buffer.push(key(.space, true))           // chegou entre os quadros 2 e 3
        sim.step(frames: 3)
        // Quadro 3: o passo fixo roda ANTES do flush (não vê); o update vê. O passo fixo 4 é o primeiro que vê.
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
        _ = sim.advance(realDelta: t)                   // quadro normal: o flush acontece aqui, no update
        // Agora quadros lentos até aparecer um com 2 ou mais passos (o relógio regulariza, então cresce aos poucos).
        var multi: [UInt64] = []
        var multiplier = 1.5
        while multi.count < 2, multiplier < 12 {
            let before = probe.fixedFrames.count
            _ = sim.advance(realDelta: t * multiplier)
            multi = Array(probe.fixedFrames[before...])
            multiplier += 0.5
        }
        #expect(multi.count >= 2, "nenhum quadro com 2 passos: \(probe.fixedFrames)")
        // `justPressed` de física aconteceu exatamente uma vez, no primeiro passo depois do flush.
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
                // No máximo um evento por quadro, para que cada carimbo seja inequívoco.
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
            // Cada pressão que teve um passo fixo depois dela produziu um só `justPressed` de física.
            #expect(probe.fixedJustPressed.count >= presses - 2)
        }
    }
}
