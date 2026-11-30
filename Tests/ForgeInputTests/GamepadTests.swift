// Copyright © 2026 Luan Aiezza.

import Foundation
import GameController
import Testing
@testable import ForgeInput

/// Uses **software** controllers (`GCController.withExtendedGamepad()`), which accept writes to their elements: the
/// only way to exercise the GameController path without hardware on this machine.
@Suite(.serialized) struct GamepadTests {
    private func wait(_ buffer: InputBuffer, count: Int, timeout: TimeInterval = 2) -> [InputEvent] {
        var out: [InputEvent] = []
        let end = Date().addingTimeInterval(timeout)
        while out.count < count, Date() < end {
            out += buffer.drain()
            if out.count < count { Thread.sleep(forTimeInterval: 0.002) }
        }
        return out
    }

    @Test func softwareControllerHasAnExtendedGamepadAndDefaultsToTheMainQueue() throws {
        let controller = GCController.withExtendedGamepad()
        #expect(controller.extendedGamepad != nil)
        #expect(controller.handlerQueue == DispatchQueue.main)         // framework default: handlers on main
        #expect(!controller.isAttachedToDevice)
    }

    @Test func buttonAndStickEventsArriveOffTheMainThreadAndInOrder() throws {
        let buffer = InputBuffer()
        let monitor = GamepadMonitor(buffer: buffer)
        let threads = ThreadLog()
        monitor.onDelivery = { threads.record($0) }
        let controller = GCController.withExtendedGamepad()
        let device = monitor.attach(controller)
        let pad = try #require(controller.extendedGamepad)

        // the framework coalesces very close changes (A down followed by A up becomes nothing): leave time between them
        pad.buttonA.setValue(1); Thread.sleep(forTimeInterval: 0.03)
        pad.leftThumbstick.setValueForXAxis(0.5, yAxis: 0.25); Thread.sleep(forTimeInterval: 0.03)
        pad.rightTrigger.setValue(0.75); Thread.sleep(forTimeInterval: 0.03)
        pad.buttonA.setValue(0)
        // wait for the last expected event (A up), not for a count: the framework may emit extra events
        var events: [InputEvent] = []
        let end = Date().addingTimeInterval(2)
        let released = InputEvent.gamepadButton(device: device, button: .a, pressed: false, value: 0)
        while !events.contains(released), Date() < end { events += buffer.drain(); Thread.sleep(forTimeInterval: 0.002) }

        #expect(events.first == .gamepadConnection(device: device, name: "ExtendedGamepad", connected: true))
        #expect(events.contains(.gamepadButton(device: device, button: .a, pressed: true, value: 1)))
        #expect(events.contains(.gamepadAxis(device: device, axis: .leftX, value: 0.5)))
        #expect(events.contains(.gamepadAxis(device: device, axis: .leftY, value: -0.25)))      // Y inverted
        #expect(events.contains(.gamepadAxis(device: device, axis: .rightTrigger, value: 0.75)))
        let pressIndex = events.firstIndex(of: .gamepadButton(device: device, button: .a, pressed: true, value: 1))
        let releaseIndex = events.firstIndex(of: .gamepadButton(device: device, button: .a, pressed: false, value: 0))
        #expect(pressIndex != nil && releaseIndex != nil && pressIndex! < releaseIndex!)
        #expect(threads.count >= 4 && threads.mainCount == 0, "handlers should run off the main thread: \(threads.count) calls, \(threads.mainCount) on main")
    }

    @Test func dpadEmitsOnlyTheDirectionsThatChanged() throws {
        let buffer = InputBuffer()
        let monitor = GamepadMonitor(buffer: buffer)
        let controller = GCController.withExtendedGamepad()
        let device = monitor.attach(controller)
        let pad = try #require(controller.extendedGamepad)
        _ = wait(buffer, count: 1)
        pad.dpad.setValueForXAxis(1, yAxis: 0)
        #expect(wait(buffer, count: 1) == [.gamepadButton(device: device, button: .dpadRight, pressed: true, value: 1)])
        pad.dpad.setValueForXAxis(-1, yAxis: 0)             // right released and left pressed
        let events = wait(buffer, count: 2)
        #expect(events.contains(.gamepadButton(device: device, button: .dpadRight, pressed: false, value: 0)))
        #expect(events.contains(.gamepadButton(device: device, button: .dpadLeft, pressed: true, value: 1)))
    }

    @Test func eventsFlowIntoInputStateAndTriggerActions() throws {
        let buffer = InputBuffer()
        let monitor = GamepadMonitor(buffer: buffer)
        let controller = GCController.withExtendedGamepad()
        _ = monitor.attach(controller)
        let pad = try #require(controller.extendedGamepad)
        var state = InputState()
        state.define("jump", ActionDefinition([.gamepadButton(.a)]))
        state.define("right", ActionDefinition([.gamepadAxis(.leftX, direction: 1)], deadzone: 0.2))
        pad.buttonA.setValue(1)
        pad.leftThumbstick.setValueForXAxis(0.6, yAxis: 0)
        let events = wait(buffer, count: 1 + 1 + 2)
        state.flush(events, at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
        #expect(state.isPressed("jump") && state.isPressed("right") && abs(state.strength("right") - 0.5) < 1e-5)
        #expect(state.connectedGamepads.count == 1)
    }

    @Test func detachProducesADisconnectAndStopsEvents() throws {
        let buffer = InputBuffer()
        let monitor = GamepadMonitor(buffer: buffer)
        let controller = GCController.withExtendedGamepad()
        let device = monitor.attach(controller)
        let pad = try #require(controller.extendedGamepad)
        _ = wait(buffer, count: 1)
        monitor.detach(controller)
        pad.buttonA.setValue(1)
        Thread.sleep(forTimeInterval: 0.1)
        let events = buffer.drain()
        #expect(events == [.gamepadConnection(device: device, name: "ExtendedGamepad", connected: false)])
    }

    @Test func realControllersAndBackgroundPolicy() {
        // Informational: no hardware here. Records the background-events policy.
        print("real controllers: \(GCController.controllers().count); monitor in background: \(GCController.shouldMonitorBackgroundEvents)")
        #expect(GCController.controllers().allSatisfy { $0.extendedGamepad != nil || $0.microGamepad != nil })
    }
}

private final class ThreadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var threads: [Bool] = []
    func record(_ t: Thread) { lock.lock(); threads.append(t.isMainThread); lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return threads.count }
    var mainCount: Int { lock.lock(); defer { lock.unlock() }; return threads.filter { $0 }.count }
}
