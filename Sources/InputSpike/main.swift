// Copyright © 2026 Luan Aiezza.

import AppKit
import SwiftUI
import Carbon.HIToolbox
import ForgeInput

// Verifies, with synthetic events sent through `NSApp.sendEvent`, what AppKit delivers to the input view.
// Usage: InputSpike [--cmd-bug]

final class SpikeModel: ObservableObject {
    @Published var counter = 0
    @Published var fieldFocused = false
    @Published var text = ""
}

struct RootView: View {
    @ObservedObject var model: SpikeModel
    let host: InputHostView
    @FocusState private var focus: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            InputSurface(host: host)
            VStack(alignment: .leading) {
                Text("Input \(model.counter)").foregroundStyle(.white)
                TextField("field", text: $model.text).focused($focus).frame(width: 160)
            }.padding(8)
        }
        .onChange(of: model.fieldFocused) { _, new in focus = new }
    }
}

nonisolated(unsafe) var failures = 0

@MainActor func responderName(_ w: NSWindow) -> String { w.firstResponder.map { String(describing: type(of: $0)) } ?? "none" }

func report(_ ok: Bool?, _ name: String, _ detail: String = "") {
    let tag = ok == true ? "PASS" : ok == false ? "FAIL" : "INFO"
    if ok == false { failures += 1 }
    print("[\(tag)] \(name)\(detail.isEmpty ? "" : " — \(detail)")")
}

@MainActor
final class Harness {
    let buffer = InputBuffer()
    let model = SpikeModel()
    let window: NSWindow
    let host: InputHostView

    init() {
        host = InputHostView(buffer: buffer)
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 500, height: 360), styleMask: [.titled, .closable, .resizable],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RootView(model: model, host: host))
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        _ = window.makeFirstResponder(host)
    }

    func key(_ type: NSEvent.EventType, _ code: UInt16, _ chars: String, flags: NSEvent.ModifierFlags = [], repeated: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                         windowNumber: window.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars,
                         isARepeat: repeated, keyCode: code)!
    }

    func flags(_ code: UInt16, raw: UInt) -> NSEvent {
        NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: raw),
                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                         characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
    }

    func send(_ events: NSEvent...) { events.forEach { NSApp.sendEvent($0) } }

    func drain() -> [InputEvent] { buffer.drain() }

    func settle(_ seconds: Double = 0.1) async { try? await Task.sleep(for: .seconds(seconds)) }
}

@MainActor
func run() async {
    let h = Harness()
    await h.settle(0.3)
    h.window.makeKeyAndOrderFront(nil)
    _ = h.window.makeFirstResponder(h.host)
    await h.settle(0.2)
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString); app active=\(NSApp.isActive) key-window=\(h.window.isKeyWindow) "
          + "game view is first responder=\(h.window.firstResponder === h.host)")
    _ = h.drain()

    // A. plain keys and physical identity
    h.send(h.key(.keyDown, 13, "w"), h.key(.keyUp, 13, "w"))
    var ev = h.drain()
    report(ev == [.key(physical: .w, pressed: true, echo: false, modifiers: []), .key(physical: .w, pressed: false, echo: false, modifiers: [])],
           "A1 W press and release", "\(ev)")
    h.send(h.key(.keyDown, 13, "z"), h.key(.keyUp, 13, "z"))      // same physical key on an AZERTY layout (produces "z")
    ev = h.drain()
    report(ev.count == 2 && ev[0] == .key(physical: .w, pressed: true, echo: false, modifiers: []),
           "A2 the physical key does not depend on the character (kVK 13 with 'z' = W)", "\(ev)")
    h.send(h.key(.keyDown, 49, " "), h.key(.keyDown, 49, " ", repeated: true), h.key(.keyUp, 49, " "))
    ev = h.drain()
    report(ev.count == 3 && ev[1] == .key(physical: .space, pressed: true, echo: true, modifiers: []), "A3 repeat becomes echo", "\(ev)")
    var state = InputState()
    state.define("jump", ActionDefinition([.key(.space)]))
    state.flush(ev, at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
    report(!state.isPressed("jump") && state.justPressed("jump", .update(frame: 1)), "A4 echo does not duplicate the stamp; tap in the same batch counts")

    // B. modifiers
    h.send(h.flags(56, raw: (1 << 17) | 0x2), h.flags(60, raw: (1 << 17) | 0x2 | 0x4), h.flags(56, raw: (1 << 17) | 0x4), h.flags(60, raw: 0))
    ev = h.drain()
    let expected: [(PhysicalKey, Bool)] = [(.leftShift, true), (.rightShift, true), (.leftShift, false), (.rightShift, false)]
    let got: [(PhysicalKey, Bool)] = ev.compactMap { if case .key(let k, let p, _, _) = $0 { return (k, p) } else { return nil } }
    report(got.count == 4 && zip(got, expected).allSatisfy { $0 == $1 }, "B1 left/right Shift by device bits", "\(got)")

    // C. Command + keyUp (AppKit bug)
    for workaround in [false, true] {
        SpikeApplication.commandKeyUpWorkaround = workaround
        let before = h.host.received.count
        h.send(h.flags(55, raw: (1 << 20) | 0x8), h.key(.keyDown, 40, "k", flags: .command), h.key(.keyUp, 40, "k", flags: .command), h.flags(55, raw: 0))
        let log = Array(h.host.received[before...])
        let gotKeyUp = log.contains("keyUp(40)")
        let gotKeyDown = log.contains("keyDown(40)")
        report(nil, "C\(workaround ? 2 : 1) Cmd+K with workaround \(workaround ? "ON" : "off")",
               "keyDown in view: \(gotKeyDown), keyUp in view: \(gotKeyUp); log: \(log)")
        _ = h.drain()
        if workaround { report(gotKeyUp, "C3 with the workaround, keyUp with Command reaches the view") }
        else { report(nil, "C0 without the workaround, keyUp with Command \(gotKeyUp ? "arrived (bug not reproduced with a synthetic event)" : "was lost (bug reproduced)")") }
    }
    // C4. Alternative WITHOUT subclassing NSApplication (the SwiftUI lifecycle does not allow replacing the principal class):
    // a local event monitor receives the keyUp with Command even when the window does not.
    SpikeApplication.commandKeyUpWorkaround = false
    nonisolated(unsafe) var monitorSaw = false
    let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyUp) { event in
        if event.modifierFlags.contains(.command) { monitorSaw = true }
        return event
    }
    let beforeMonitor = h.host.received.count
    h.send(h.flags(55, raw: (1 << 20) | 0x8), h.key(.keyDown, 40, "k", flags: .command), h.key(.keyUp, 40, "k", flags: .command), h.flags(55, raw: 0))
    if let monitor { NSEvent.removeMonitor(monitor) }
    _ = h.drain()
    report(monitorSaw, "C4 local event monitor sees the keyUp with Command (alternative without subclass)",
           "monitor saw: \(monitorSaw); view received keyUp: \(h.host.received[beforeMonitor...].contains("keyUp(40)"))")
    SpikeApplication.commandKeyUpWorkaround = true

    // D. pointer
    let pointInWindow = NSPoint(x: 100, y: 40)
    let hostOrigin = h.host.convert(NSPoint.zero, to: nil)
    let mouse = NSEvent.mouseEvent(with: .leftMouseDown, location: pointInWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: h.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    h.send(mouse)
    ev = h.drain()
    let expectedY = Double(h.host.bounds.height) - Double(pointInWindow.y - hostOrigin.y)
    if case .mouseButton(_, true, let x, let y)? = ev.first {
        report(abs(x - Double(pointInWindow.x - hostOrigin.x)) < 0.01 && abs(y - expectedY) < 0.01, "D1 mouse position with Y down", "(\(x), \(y)); scale \(h.window.backingScaleFactor)x")
    } else { report(false, "D1 mouseDown", "\(ev)") }

    // E. focus loss: another window becomes key
    h.send(h.key(.keyDown, 2, "d"))
    _ = h.drain()
    let other = NSWindow(contentRect: NSRect(x: 800, y: 200, width: 200, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
    other.isReleasedWhenClosed = false
    other.level = .floating
    other.makeKeyAndOrderFront(nil)
    await h.settle(0.3)
    ev = h.drain()
    let lostFocus = ev.contains(.focus(false))
    report(lostFocus ? true : nil, "E1 another window becomes key → `focus(false)`",
           lostFocus ? "window lost focus and released the keys" : "NOT observable here: key-window=\(h.window.isKeyWindow), app active=\(NSApp.isActive); events: \(ev)")
    var focusState = InputState()
    focusState.define("right", ActionDefinition([.key(.d)]))
    focusState.flush([.key(physical: .d, pressed: true, echo: false, modifiers: []), .focus(false)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
    report(!focusState.isPressed("right") && focusState.justReleased("right", .update(frame: 1)), "E2 `focus(false)` releases the held action")
    other.close()
    _ = h.window.makeFirstResponder(h.host)
    _ = h.drain()

    // F. SwiftUI vs first responder
    for i in 1...20 { h.model.counter = i; await h.settle(0.01) }
    report(h.window.firstResponder === h.host, "F1 the view keeps first responder after 20 SwiftUI updates",
           "responder now: \(responderName(h.window))")
    h.model.fieldFocused = true
    await h.settle(0.3)
    let fieldHasFocus = h.window.firstResponder !== h.host
    report(nil, "F2 the SwiftUI `TextField` takes focus", "responder: \(responderName(h.window)); took: \(fieldHasFocus)")
    if fieldHasFocus {
        let before = h.host.received.count
        h.send(h.key(.keyDown, 13, "w"), h.key(.keyUp, 13, "w"))
        let reached = h.host.received.count > before
        report(!reached, "F3 with the text field focused the key does NOT reach the game", "view received: \(reached)")
        let released = h.drain()
        report(released.contains(.focus(false)), "F3b when the field takes focus the game receives `focus(false)` (releases the keys)", "\(released)")
        h.model.fieldFocused = false
        await h.settle(0.3)
        report(nil, "F4 does removing focus from the field return the responder to the view?", "responder: \(responderName(h.window)); is game view: \(h.window.firstResponder === h.host)")
        let accepted = h.window.makeFirstResponder(h.host)
        let focusEvents = h.drain()
        h.send(h.key(.keyDown, 13, "w"), h.key(.keyUp, 13, "w"))
        report(h.drain().count == 2, "F5 `makeFirstResponder(host)` returns the keys to the game", "accepted: \(accepted); responder: \(responderName(h.window))")
    }

    // G. text and IME
    h.host.textInputActive = true
    h.send(h.key(.keyDown, 0, "a"), h.key(.keyUp, 0, "a"))
    ev = h.drain()
    report(ev.contains(.text("a")) && ev.first == .key(physical: .a, pressed: true, echo: false, modifiers: []),
           "G1 with text active: physical key AND typed text", "\(ev)")
    // Simulated composition (AppKit would call these methods from the IME)
    h.host.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    h.send(h.key(.keyDown, 36, "\r"), h.key(.keyUp, 36, "\r"))      // Return confirms the composition: it belongs to the IME
    ev = h.drain()
    let keysDuringComposition = ev.filter { if case .key = $0 { return true } else { return false } }
    report(keysDuringComposition.isEmpty, "G2 during composition the keys do not go to the game (nor the keyUp)", "\(ev)")
    h.host.insertText("日本語", replacementRange: NSRange(location: NSNotFound, length: 0))
    ev = h.drain()
    report(ev == [.marked(nil), .text("日本語")], "G3 `insertText` commits the text and clears the composition", "\(ev)")

    // G4. dead-key composition with the REAL system layout (the ABNT2 keyboard has ´ ~ ^ `): the IME case that
    // exists on this machine, and goes through the same `interpretKeyEvents`/`NSTextInputClient` as a real IME.
    let currentID = KeyLayout.currentID() ?? "?"
    if let layout = KeyLayout.installed().first(where: { $0.id == currentID }), let dead = KeyLayout.deadKeys(in: layout).first {
        _ = h.drain()
        let deadChar = KeyLayout.character(keyCode: dead, in: layout) ?? "?"
        h.send(h.key(.keyDown, dead, deadChar), h.key(.keyUp, dead, deadChar))
        let afterDead = h.drain()
        h.send(h.key(.keyDown, 0, "a"), h.key(.keyUp, 0, "a"))
        let afterA = h.drain()
        let composed = afterDead.contains { if case .marked(let m?) = $0 { return !m.isEmpty } else { return false } }
        report(composed ? true : nil, "G4a dead key (kVK \(dead), layout \(currentID)) starts composition (`marked`)",
               composed ? "\(afterDead)" : "NOT exercised: a synthetic event does not go through the system input method (the inserted text was the event's `characters`); it has to be typed for real — \(afterDead)")
        let aKeys = afterA.filter { if case .key = $0 { return true } else { return false } }
        let texts = afterA.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        report(composed ? (aKeys.isEmpty && texts.contains { $0.contains("á") }) : nil, "G4b the next letter becomes composed text and does NOT become a game key",
               "text: \(texts); keys: \(aKeys.count)")
    } else {
        report(nil, "G4 dead key", "current layout \(currentID) has no dead keys")
    }
    h.host.textInputActive = false

    // H. real IME
    let sources = KeyLayout.installed().count
    report(nil, "H1 real IME", "TIS: \(sources) layouts installed; testing with a real IME (Japanese/pinyin) requires an enabled input method and interaction")

    print(failures == 0 ? "\nAll verified (no FAIL)." : "\n\(failures) FAIL")
}

/// Godot's workaround for a bundle-less app launched from the terminal: activates
/// SystemUIServer, turns the process into a foreground app and reactivates itself. Without it `NSApp.isActive` stays false.
@MainActor
func forceActivation() async {
    for running in NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systemuiserver") {
        running.activate(options: [])
        break
    }
    try? await Task.sleep(for: .milliseconds(30))
    var psn = ProcessSerialNumber(highLongOfPSN: 0, lowLongOfPSN: UInt32(kCurrentProcess))
    TransformProcessType(&psn, ProcessApplicationTransformState(kProcessTransformToForegroundApplication))
    try? await Task.sleep(for: .milliseconds(30))
    NSRunningApplication.current.activate(options: [.activateAllWindows])
    try? await Task.sleep(for: .milliseconds(300))
}

setvbuf(stdout, nil, _IONBF, 0)
/// Interactive mode: prints each event the game would receive, for typing, using an IME, dead keys,
/// Command shortcuts, switching windows and (if present) using a controller. F1 toggles text mode.
@MainActor
func interactive(seconds: Double) async {
    let h = Harness()
    let monitor = GamepadMonitor(buffer: h.buffer)
    monitor.start()
    h.window.makeKeyAndOrderFront(nil)
    _ = h.window.makeFirstResponder(h.host)
    print("Window open for \(Int(seconds)) s. Press keys, type (F1 toggles text/IME mode), click, scroll, switch windows, use a controller.")
    let end = Date().addingTimeInterval(seconds)
    var state = InputState()
    var frame: UInt64 = 0
    while Date() < end {
        try? await Task.sleep(for: .milliseconds(16))
        frame += 1
        let events = h.drain()
        for e in events {
            if case .key(.init(0x3A), true, false, _) = e { h.host.textInputActive.toggle(); print("   [text mode: \(h.host.textInputActive)]") }
            print(e)
        }
        state.flush(events, at: .beforeUpdate(completedPhysicsFrames: frame, processFrame: frame))
    }
    monitor.stop()
    print("End. Keys still pressed in state: \(state.physicalKeysDown.count); released by focus loss: \(state.releasedByFocusLoss).")
}

let app = SpikeApplication.shared
app.setActivationPolicy(.regular)
app.finishLaunching()
app.activate(ignoringOtherApps: true)
Task { @MainActor in
    if CommandLine.arguments.contains("--force-activation") { await forceActivation() }
    if CommandLine.arguments.contains("--interactive") {
        let i = CommandLine.arguments.firstIndex(of: "--seconds").flatMap { Double(CommandLine.arguments[$0 + 1]) } ?? 40
        await interactive(seconds: i)
        exit(0)
    }
    await run()
    exit(failures == 0 ? 0 : 1)
}
app.run()
