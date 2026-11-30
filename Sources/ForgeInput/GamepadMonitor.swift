// Copyright © 2026 Luan Aiezza.

import Foundation
import GameController

/// Ponte GameController → `InputEvent`. Os handlers do GameController rodam na `handlerQueue` do controle
/// (por padrão a **main**); aqui ela é uma fila própria, então os eventos nascem **fora da main** e só passam por
/// `InputBuffer`, nunca tocando o `World` (ADR 0015).
public final class GamepadMonitor: @unchecked Sendable {
    public let buffer: InputBuffer
    public let queue = DispatchQueue(label: "forge.input.gamepad", qos: .userInteractive)
    private var observers: [NSObjectProtocol] = []
    private var devices: [ObjectIdentifier: Int] = [:]
    private var nextDevice = 0
    private let lock = NSLock()
    /// Quando cada evento chegou (para medir a latência de entrega dos handlers nos testes).
    public var onDelivery: (@Sendable (Thread) -> Void)?

    public init(buffer: InputBuffer) { self.buffer = buffer }

    deinit { stop() }

    /// Começa a escutar conexões e liga os controles já presentes. `NotificationCenter` entrega na main por padrão;
    /// a configuração de `handlerQueue` deve acontecer logo na conexão.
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

    /// Liga um controle (também usado nos testes com controles de software, que não aparecem em `controllers()`).
    @discardableResult
    public func attach(_ controller: GCController) -> Int {
        lock.lock()
        let key = ObjectIdentifier(controller)
        let device = devices[key] ?? nextDevice
        if devices[key] == nil { devices[key] = device; nextDevice += 1 }
        lock.unlock()

        controller.handlerQueue = queue
        let name = controller.vendorName ?? "Controle \(device)"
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

    /// Handlers **por elemento**: disparam tanto com hardware quanto com controles de software, ao contrário do
    /// `valueChangedHandler` do perfil inteiro, que nos controles de software (testes) nunca é chamado.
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
        // GameController usa Y para cima; o Forge usa Y para baixo nos analógicos (ADR 0014).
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
