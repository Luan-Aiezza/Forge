// Copyright © 2026 Luan Aiezza.

#if os(macOS)
import AppKit
import SwiftUI

/// `NSApplication` com o contorno do bug do AppKit em que **`keyUp` com Command apertado não chega à janela**
/// (`platform/macos/godot_application.mm:162-169`, de cocoadev "GameKeyboardHandlingAlmost"). O Godot reenvia o evento
/// para `keyWindow`; aqui se prefere `event.window` porque `keyWindow` é `nil` quando o app não está ativo.
public final class SpikeApplication: NSApplication {
    public nonisolated(unsafe) static var commandKeyUpWorkaround = true

    public override func sendEvent(_ event: NSEvent) {
        if Self.commandKeyUpWorkaround, event.type == .keyUp, event.modifierFlags.contains(.command) {
            (event.window ?? keyWindow)?.sendEvent(event)
        } else {
            super.sendEvent(event)
        }
    }
}

/// View que captura teclado, ponteiro, rolagem e texto (IME) e os converte em `InputEvent`s para a `InputBuffer`.
/// Teclado segue o modelo do Godot (`godot_content_view.mm`): tecla física separada do texto; eco não muda estado;
/// modificadores derivados de `flagsChanged`; perda de foco solta tudo; durante composição de IME a tecla não vai ao jogo.
@MainActor
public final class InputHostView: NSView, @preconcurrency NSTextInputClient {
    public let buffer: InputBuffer
    public var textInputActive = false
    /// Registro bruto do que o AppKit entregou (para os testes e o relatório).
    public private(set) var received: [String] = []
    public private(set) var performKeyEquivalentCalls = 0

    private var modifiers = ModifierTracker()
    private var marked: NSAttributedString?
    private var imeSuppressNextKeyUp = false
    private var observers: [NSObjectProtocol] = []

    public init(buffer: InputBuffer, frame: NSRect = NSRect(x: 0, y: 0, width: 400, height: 300)) {
        self.buffer = buffer
        super.init(frame: frame)
    }

    public required init?(coder: NSCoder) { fatalError("sem storyboard") }

    public override var acceptsFirstResponder: Bool { true }
    /// O primeiro clique que ativa a janela também chega ao jogo (senão o jogador clica duas vezes).
    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    public override func becomeFirstResponder() -> Bool { true }

    public override func resignFirstResponder() -> Bool {
        releaseAll()
        return true
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        guard let window else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseAll() }
        })
        observers.append(center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.releaseAll() }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.buffer.push(.focus(true)) }
        })
    }

    private func releaseAll() {
        modifiers.reset()
        marked = nil
        buffer.push(.marked(nil))
        buffer.push(.focus(false))
    }

    // MARK: teclado

    public override func performKeyEquivalent(with event: NSEvent) -> Bool {
        performKeyEquivalentCalls += 1
        received.append("performKeyEquivalent(\(event.keyCode))")
        return false          // deixa o menu do app agir (Cmd+Q, Cmd+H…); o que ninguém tratar vira keyDown
    }

    private func modifierSet(_ flags: NSEvent.ModifierFlags) -> KeyModifiers {
        var m: KeyModifiers = []
        if flags.contains(.shift) { m.insert(.shift) }
        if flags.contains(.control) { m.insert(.control) }
        if flags.contains(.option) { m.insert(.option) }
        if flags.contains(.command) { m.insert(.command) }
        if flags.contains(.capsLock) { m.insert(.capsLock) }
        return m
    }

    public override func keyDown(with event: NSEvent) {
        received.append("keyDown(\(event.keyCode))")
        guard let key = MacKeyMap.physicalKey(forKeyCode: event.keyCode) else { return }
        if textInputActive, marked != nil {
            // Composição em andamento: a tecla pertence ao IME, não ao jogo; o keyUp correspondente também é descartado.
            imeSuppressNextKeyUp = true
            interpretKeyEvents([event])
            return
        }
        buffer.push(.key(physical: key, pressed: true, echo: event.isARepeat, modifiers: modifierSet(event.modifierFlags)))
        if textInputActive { interpretKeyEvents([event]) }
    }

    public override func keyUp(with event: NSEvent) {
        received.append("keyUp(\(event.keyCode))")
        if imeSuppressNextKeyUp { imeSuppressNextKeyUp = false; return }
        guard let key = MacKeyMap.physicalKey(forKeyCode: event.keyCode) else { return }
        buffer.push(.key(physical: key, pressed: false, echo: false, modifiers: modifierSet(event.modifierFlags)))
    }

    public override func flagsChanged(with event: NSEvent) {
        received.append("flagsChanged(\(event.keyCode))")
        guard let change = modifiers.flagsChanged(keyCode: event.keyCode, modifierFlags: event.modifierFlags.rawValue) else { return }
        buffer.push(.key(physical: change.key, pressed: change.pressed, echo: false, modifiers: modifierSet(event.modifierFlags)))
    }

    // MARK: ponteiro

    /// Posição em pontos, origem no canto superior esquerdo, Y para baixo (ADR 0014).
    public func canvasPosition(of event: NSEvent) -> (x: Double, y: Double) {
        let p = convert(event.locationInWindow, from: nil)
        return (Double(p.x), Double(bounds.height - p.y))
    }

    private func mouseButton(_ event: NSEvent, pressed: Bool) {
        received.append("mouse(\(event.buttonNumber), \(pressed))")
        let p = canvasPosition(of: event)
        buffer.push(.mouseButton(button: UInt8(clamping: event.buttonNumber), pressed: pressed, x: p.x, y: p.y))
    }

    private func mouseMove(_ event: NSEvent) {
        let p = canvasPosition(of: event)
        buffer.push(.mouseMotion(x: p.x, y: p.y, dx: Double(event.deltaX), dy: Double(event.deltaY)))
    }

    public override func mouseDown(with event: NSEvent) { mouseButton(event, pressed: true) }
    public override func mouseUp(with event: NSEvent) { mouseButton(event, pressed: false) }
    public override func rightMouseDown(with event: NSEvent) { mouseButton(event, pressed: true) }
    public override func rightMouseUp(with event: NSEvent) { mouseButton(event, pressed: false) }
    public override func otherMouseDown(with event: NSEvent) { mouseButton(event, pressed: true) }
    public override func otherMouseUp(with event: NSEvent) { mouseButton(event, pressed: false) }
    public override func mouseMoved(with event: NSEvent) { mouseMove(event) }
    public override func mouseDragged(with event: NSEvent) { mouseMove(event) }
    public override func rightMouseDragged(with event: NSEvent) { mouseMove(event) }

    public override func scrollWheel(with event: NSEvent) {
        buffer.push(.scroll(dx: Double(event.scrollingDeltaX), dy: Double(event.scrollingDeltaY), precise: event.hasPreciseScrollingDeltas))
    }

    public override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: bounds, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self, userInfo: nil))
    }

    // MARK: NSTextInputClient (IME)

    public func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        received.append("insertText(\(text))")
        marked = nil
        buffer.push(.marked(nil))
        if !text.isEmpty { buffer.push(.text(text)) }
    }

    public func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        let text = (string as? NSAttributedString) ?? NSAttributedString(string: (string as? String) ?? "")
        received.append("setMarkedText(\(text.string))")
        marked = text.length == 0 ? nil : text
        buffer.push(.marked(marked?.string))
    }

    public func unmarkText() {
        received.append("unmarkText")
        if let pending = marked?.string, !pending.isEmpty { buffer.push(.text(pending)) }
        marked = nil
        buffer.push(.marked(nil))
    }

    public func hasMarkedText() -> Bool { marked != nil }
    public func markedRange() -> NSRange { marked.map { NSRange(location: 0, length: $0.length) } ?? NSRange(location: NSNotFound, length: 0) }
    public func selectedRange() -> NSRange { NSRange(location: marked?.length ?? 0, length: 0) }
    public func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    public func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? { nil }
    public func characterIndex(for point: NSPoint) -> Int { 0 }

    /// Onde a janela de candidatos do IME aparece: o jogo informa a posição do campo de texto; aqui, o centro da view.
    public func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window else { return .zero }
        let local = NSRect(x: bounds.midX, y: bounds.midY, width: 1, height: 20)
        return window.convertToScreen(convert(local, to: nil))
    }

    public override func doCommand(by selector: Selector) {
        received.append("doCommand(\(NSStringFromSelector(selector)))")
    }
}

/// Hospeda a view dentro do SwiftUI (`NSViewRepresentable`), como fará o `ForgeView`.
public struct InputSurface: NSViewRepresentable {
    let host: InputHostView
    public init(host: InputHostView) { self.host = host }
    public func makeNSView(context: Context) -> InputHostView { host }
    public func updateNSView(_ nsView: InputHostView, context: Context) {}
}
#endif
