// Copyright © 2026 Luan Aiezza.

import Foundation
import GameController

/// GameController -> `InputEvent` bridge. GameController handlers run on the controller's `handlerQueue`
/// (the **main** queue by default); here it is a dedicated queue, so events originate **off the main thread**
/// and only go through `InputBuffer`, never touching the `World`.
public final class GamepadMonitor: @unchecked Sendable {
    public let buffer: InputBuffer
    public let queue = DispatchQueue(label: "forge.input.gamepad", qos: .userInteractive)
    private var observers: [NSObjectProtocol] = []
    private var devices: [ObjectIdentifier: Int] = [:]
    private var nextDevice = 0
    private let lock = NSLock()
    /// When each event arrived (to measure handler delivery latency in tests).
    public var onDelivery: (@Sendable (Thread) -> Void)?

    public init(buffer: InputBuffer) { self.buffer = buffer }

    deinit { stop() }

    /// Starts listening for connections and attaches controllers already present. `NotificationCenter` delivers on main
    /// by default; `handlerQueue` must be configured right at connection time.
    public func start() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: nil) { [weak self] note in
            if let c = note.object as? GCController { self?.attach(c) }
        })
        observers.append(center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: nil) { [weak self] note in
            if let c = note.object as? GCController { self?.detach(c) }
        })
        for controller in GCController.controllers() { attach(controller) }
    }

    public func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    /// Attaches a controller (also used in tests with software controllers, which do not appear in `controllers()`).
    @discardableResult
    public func attach(_ controller: GCController) -> Int {
        lock.lock()
        let key = ObjectIdentifier(controller)
        let device = devices[key] ?? nextDevice
        if devices[key] == nil { devices[key] = device; nextDevice += 1 }
        lock.unlock()

        controller.handlerQueue = queue
        let name = controller.vendorName ?? "Controller \(device)"
        buffer.push(.gamepadConnection(device: device, name: name, connected: true))
        if let pad = controller.extendedGamepad { bind(pad, device: device) }
        return device
    }

    public func detach(_ controller: GCController) {
        lock.lock()
        let device = devices.removeValue(forKey: ObjectIdentifier(controller))
        lock.unlock()
        guard let device else { return }
        if let pad = controller.extendedGamepad { unbind(pad) }
        buffer.push(.gamepadConnection(device: device, name: controller.vendorName ?? "", connected: false))
    }

    /// **Per-element** handlers: they fire with both hardware and software controllers, unlike the whole-profile
    /// `valueChangedHandler`, which is never called on software controllers (tests).
    private func bind(_ pad: GCExtendedGamepad, device: Int) {
        func button(_ b: GCControllerButtonInput?, _ id: GamepadButton) {
            b?.valueChangedHandler = { [weak self] _, value, pressed in
                self?.deliver(.gamepadButton(device: device, button: id, pressed: pressed, value: value))
            }
        }
        button(pad.buttonA, .a); button(pad.buttonB, .b); button(pad.buttonX, .x); button(pad.buttonY, .y)
        button(pad.leftShoulder, .leftShoulder); button(pad.rightShoulder, .rightShoulder)
        button(pad.leftThumbstickButton, .leftThumbstick); button(pad.rightThumbstickButton, .rightThumbstick)
        button(pad.buttonMenu, .menu); button(pad.buttonOptions, .options); button(pad.buttonHome, .home)
        button(pad.dpad.up, .dpadUp); button(pad.dpad.down, .dpadDown)
        button(pad.dpad.left, .dpadLeft); button(pad.dpad.right, .dpadRight)
        // GameController uses Y up; Forge uses Y down on the analog sticks.
        pad.leftThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.deliver(.gamepadAxis(device: device, axis: .leftX, value: x))
            self?.deliver(.gamepadAxis(device: device, axis: .leftY, value: -y))
        }
        pad.rightThumbstick.valueChangedHandler = { [weak self] _, x, y in
            self?.deliver(.gamepadAxis(device: device, axis: .rightX, value: x))
            self?.deliver(.gamepadAxis(device: device, axis: .rightY, value: -y))
        }
        pad.leftTrigger.valueChangedHandler = { [weak self] _, value, _ in
            self?.deliver(.gamepadAxis(device: device, axis: .leftTrigger, value: value))
        }
        pad.rightTrigger.valueChangedHandler = { [weak self] _, value, _ in
            self?.deliver(.gamepadAxis(device: device, axis: .rightTrigger, value: value))
        }
    }

    private func unbind(_ pad: GCExtendedGamepad) {
        let buttons: [GCControllerButtonInput?] = [
            pad.buttonA, pad.buttonB, pad.buttonX, pad.buttonY, pad.leftShoulder, pad.rightShoulder, pad.leftThumbstickButton,
            pad.rightThumbstickButton, pad.buttonMenu, pad.buttonOptions, pad.buttonHome, pad.dpad.up, pad.dpad.down,
            pad.dpad.left, pad.dpad.right, pad.leftTrigger, pad.rightTrigger,
        ]
        buttons.forEach { $0?.valueChangedHandler = nil }
        pad.leftThumbstick.valueChangedHandler = nil
        pad.rightThumbstick.valueChangedHandler = nil
    }

    private func deliver(_ event: InputEvent) {
        onDelivery?(Thread.current)
        buffer.push(event)
    }
}
