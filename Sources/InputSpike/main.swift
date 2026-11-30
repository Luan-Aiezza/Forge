// Copyright © 2026 Luan Aiezza.

import AppKit
import SwiftUI
import Carbon.HIToolbox
import ForgeInput

// S5: verifica, com eventos sintéticos enviados por `NSApp.sendEvent`, o que o AppKit entrega à view de entrada.
// Uso: InputSpike [--cmd-bug]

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
                Text("S5 \(model.counter)").foregroundStyle(.white)
                TextField("campo", text: $model.text).focused($focus).frame(width: 160)
            }.padding(8)
        }
        .onChange(of: model.fieldFocused) { _, new in focus = new }
    }
}

nonisolated(unsafe) var failures = 0

@MainActor func responderName(_ w: NSWindow) -> String { w.firstResponder.map { String(describing: type(of: $0)) } ?? "nenhum" }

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
    print("macOS \(ProcessInfo.processInfo.operatingSystemVersionString); app ativo=\(NSApp.isActive) janela-chave=\(h.window.isKeyWindow) "
          + "a view do jogo é o primeiro respondente=\(h.window.firstResponder === h.host)")
    _ = h.drain()

    // A. teclas simples e identidade física
    h.send(h.key(.keyDown, 13, "w"), h.key(.keyUp, 13, "w"))
    var ev = h.drain()
    report(ev == [.key(physical: .w, pressed: true, echo: false, modifiers: []), .key(physical: .w, pressed: false, echo: false, modifiers: [])],
           "A1 W pressiona e solta", "\(ev)")
    h.send(h.key(.keyDown, 13, "z"), h.key(.keyUp, 13, "z"))      // mesma tecla física num layout AZERTY (produz "z")
    ev = h.drain()
    report(ev.count == 2 && ev[0] == .key(physical: .w, pressed: true, echo: false, modifiers: []),
           "A2 a tecla física não depende do caractere (kVK 13 com 'z' = W)", "\(ev)")
    h.send(h.key(.keyDown, 49, " "), h.key(.keyDown, 49, " ", repeated: true), h.key(.keyUp, 49, " "))
    ev = h.drain()
    report(ev.count == 3 && ev[1] == .key(physical: .space, pressed: true, echo: true, modifiers: []), "A3 repetição vira eco", "\(ev)")
    var state = InputState()
    state.define("jump", ActionDefinition([.key(.space)]))
    state.flush(ev, at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
    report(!state.isPressed("jump") && state.justPressed("jump", .update(frame: 1)), "A4 eco não duplica o carimbo; tap no mesmo lote conta")

    // B. modificadores
    h.send(h.flags(56, raw: (1 << 17) | 0x2), h.flags(60, raw: (1 << 17) | 0x2 | 0x4), h.flags(56, raw: (1 << 17) | 0x4), h.flags(60, raw: 0))
    ev = h.drain()
    let expected: [(PhysicalKey, Bool)] = [(.leftShift, true), (.rightShift, true), (.leftShift, false), (.rightShift, false)]
    let got: [(PhysicalKey, Bool)] = ev.compactMap { if case .key(let k, let p, _, _) = $0 { return (k, p) } else { return nil } }
    report(got.count == 4 && zip(got, expected).allSatisfy { $0 == $1 }, "B1 Shift esquerdo/direito por bits do dispositivo", "\(got)")

    // C. Command + keyUp (bug do AppKit)
    for workaround in [false, true] {
        SpikeApplication.commandKeyUpWorkaround = workaround
        let before = h.host.received.count
        h.send(h.flags(55, raw: (1 << 20) | 0x8), h.key(.keyDown, 40, "k", flags: .command), h.key(.keyUp, 40, "k", flags: .command), h.flags(55, raw: 0))
        let log = Array(h.host.received[before...])
        let gotKeyUp = log.contains("keyUp(40)")
        let gotKeyDown = log.contains("keyDown(40)")
        report(nil, "C\(workaround ? 2 : 1) Cmd+K com contorno \(workaround ? "LIGADO" : "desligado")",
               "keyDown na view: \(gotKeyDown), keyUp na view: \(gotKeyUp); log: \(log)")
        _ = h.drain()
        if workaround { report(gotKeyUp, "C3 com o contorno o keyUp com Command chega à view") }
        else { report(nil, "C0 sem o contorno o keyUp com Command \(gotKeyUp ? "chegou (bug não reproduzido com evento sintético)" : "se perdeu (bug reproduzido)")") }
    }
    // C4. Alternativa SEM subclasse de NSApplication (o ciclo de vida SwiftUI não deixa trocar a classe principal):
    // um monitor local de eventos recebe o keyUp com Command mesmo quando a janela não o recebe.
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
    report(monitorSaw, "C4 monitor local de eventos enxerga o keyUp com Command (alternativa sem subclasse)",
           "monitor viu: \(monitorSaw); a view recebeu keyUp: \(h.host.received[beforeMonitor...].contains("keyUp(40)"))")
    SpikeApplication.commandKeyUpWorkaround = true

    // D. ponteiro
    let pointInWindow = NSPoint(x: 100, y: 40)
    let hostOrigin = h.host.convert(NSPoint.zero, to: nil)
    let mouse = NSEvent.mouseEvent(with: .leftMouseDown, location: pointInWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: h.window.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
    h.send(mouse)
    ev = h.drain()
    let expectedY = Double(h.host.bounds.height) - Double(pointInWindow.y - hostOrigin.y)
    if case .mouseButton(_, true, let x, let y)? = ev.first {
        report(abs(x - Double(pointInWindow.x - hostOrigin.x)) < 0.01 && abs(y - expectedY) < 0.01, "D1 posição do mouse com Y para baixo", "(\(x), \(y)); escala \(h.window.backingScaleFactor)x")
    } else { report(false, "D1 mouseDown", "\(ev)") }

    // E. perda de foco: outra janela vira a chave
    h.send(h.key(.keyDown, 2, "d"))
    _ = h.drain()
    let other = NSWindow(contentRect: NSRect(x: 800, y: 200, width: 200, height: 150), styleMask: [.titled], backing: .buffered, defer: false)
    other.isReleasedWhenClosed = false
    other.level = .floating
    other.makeKeyAndOrderFront(nil)
    await h.settle(0.3)
    ev = h.drain()
    let lostFocus = ev.contains(.focus(false))
    report(lostFocus ? true : nil, "E1 outra janela vira a chave → `focus(false)`",
           lostFocus ? "janela perdeu o foco e soltou as teclas" : "NÃO observável aqui: janela-chave=\(h.window.isKeyWindow), app ativo=\(NSApp.isActive); eventos: \(ev)")
    var focusState = InputState()
    focusState.define("right", ActionDefinition([.key(.d)]))
    focusState.flush([.key(physical: .d, pressed: true, echo: false, modifiers: []), .focus(false)], at: .beforeUpdate(completedPhysicsFrames: 0, processFrame: 1))
    report(!focusState.isPressed("right") && focusState.justReleased("right", .update(frame: 1)), "E2 `focus(false)` solta a ação mantida")
    other.close()
    _ = h.window.makeFirstResponder(h.host)
    _ = h.drain()

    // F. SwiftUI × primeiro respondente
    for i in 1...20 { h.model.counter = i; await h.settle(0.01) }
    report(h.window.firstResponder === h.host, "F1 a view mantém o primeiro respondente depois de 20 atualizações do SwiftUI",
           "respondente agora: \(responderName(h.window))")
    h.model.fieldFocused = true
    await h.settle(0.3)
    let fieldHasFocus = h.window.firstResponder !== h.host
    report(nil, "F2 o `TextField` do SwiftUI toma o foco", "respondente: \(responderName(h.window)); tomou: \(fieldHasFocus)")
    if fieldHasFocus {
        let before = h.host.received.count
        h.send(h.key(.keyDown, 13, "w"), h.key(.keyUp, 13, "w"))
        let reached = h.host.received.count > before
        report(!reached, "F3 com o campo de texto focado a tecla NÃO chega ao jogo", "view recebeu: \(reached)")
        let released = h.drain()
        report(released.contains(.focus(false)), "F3b quando o campo toma o foco o jogo recebe `focus(false)` (solta as teclas)", "\(released)")
        h.model.fieldFocused = false
        await h.settle(0.3)
        report(nil, "F4 tirar o foco do campo devolve o respondente à view?", "respondente: \(responderName(h.window)); é a view do jogo: \(h.window.firstResponder === h.host)")
        let accepted = h.window.makeFirstResponder(h.host)
        let focusEvents = h.drain()
        h.send(h.key(.keyDown, 13, "w"), h.key(.keyUp, 13, "w"))
        report(h.drain().count == 2, "F5 `makeFirstResponder(host)` devolve as teclas ao jogo", "aceitou: \(accepted); respondente: \(responderName(h.window))")
    }

    // G. texto e IME
    h.host.textInputActive = true
    h.send(h.key(.keyDown, 0, "a"), h.key(.keyUp, 0, "a"))
    ev = h.drain()
    report(ev.contains(.text("a")) && ev.first == .key(physical: .a, pressed: true, echo: false, modifiers: []),
           "G1 com texto ativo: tecla física E texto digitado", "\(ev)")
    // Composição simulada (o AppKit chamaria estes métodos a partir do IME)
    h.host.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    h.send(h.key(.keyDown, 36, "\r"), h.key(.keyUp, 36, "\r"))      // Return confirma a composição: pertence ao IME
    ev = h.drain()
    let keysDuringComposition = ev.filter { if case .key = $0 { return true } else { return false } }
    report(keysDuringComposition.isEmpty, "G2 durante a composição as teclas não vão ao jogo (nem o keyUp)", "\(ev)")
    h.host.insertText("日本語", replacementRange: NSRange(location: NSNotFound, length: 0))
    ev = h.drain()
    report(ev == [.marked(nil), .text("日本語")], "G3 `insertText` confirma o texto e limpa a composição", "\(ev)")

    // G4. composição por tecla morta com o layout REAL do sistema (o teclado ABNT2 tem ´ ~ ^ `): o caso de IME que
    // existe nesta máquina, e que passa pelo mesmo `interpretKeyEvents`/`NSTextInputClient` de um IME de verdade.
    let currentID = KeyLayout.currentID() ?? "?"
    if let layout = KeyLayout.installed().first(where: { $0.id == currentID }), let dead = KeyLayout.deadKeys(in: layout).first {
        _ = h.drain()
        let deadChar = KeyLayout.character(keyCode: dead, in: layout) ?? "?"
        h.send(h.key(.keyDown, dead, deadChar), h.key(.keyUp, dead, deadChar))
        let afterDead = h.drain()
        h.send(h.key(.keyDown, 0, "a"), h.key(.keyUp, 0, "a"))
        let afterA = h.drain()
        let composed = afterDead.contains { if case .marked(let m?) = $0 { return !m.isEmpty } else { return false } }
        report(composed ? true : nil, "G4a tecla morta (kVK \(dead), layout \(currentID)) inicia composição (`marked`)",
               composed ? "\(afterDead)" : "NÃO exercido: evento sintético não passa pelo método de entrada do sistema (o texto inserido foi o `characters` do evento); precisa ser digitado de verdade — \(afterDead)")
        let aKeys = afterA.filter { if case .key = $0 { return true } else { return false } }
        let texts = afterA.compactMap { if case .text(let t) = $0 { return t } else { return nil } }
        report(composed ? (aKeys.isEmpty && texts.contains { $0.contains("á") }) : nil, "G4b a letra seguinte vira texto composto e NÃO vira tecla de jogo",
               "texto: \(texts); teclas: \(aKeys.count)")
    } else {
        report(nil, "G4 tecla morta", "layout atual \(currentID) sem teclas mortas")
    }
    h.host.textInputActive = false

    // H. IME real
    let sources = KeyLayout.installed().count
    report(nil, "H1 IME real", "TIS: \(sources) layouts instalados; o teste com IME de verdade (japonês/pinyin) exige um método de entrada habilitado e interação — ver SPIKES.md")

    print(failures == 0 ? "\nTudo verificado (sem FAIL)." : "\n\(failures) FAIL")
}

/// Contorno do Godot para app sem bundle iniciado do terminal (`godot_application.mm:177-199`): ativa o
/// SystemUIServer, transforma o processo em app de primeiro plano e se reativa. Sem isso `NSApp.isActive` fica falso.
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
/// Modo interativo: imprime cada evento que o jogo receberia, para o Luan digitar, usar IME, teclas mortas,
/// atalhos com Command, trocar de janela e (se houver) mexer num controle. F1 liga/desliga o modo de texto.
@MainActor
func interactive(seconds: Double) async {
    let h = Harness()
    let monitor = GamepadMonitor(buffer: h.buffer)
    monitor.start()
    h.window.makeKeyAndOrderFront(nil)
    _ = h.window.makeFirstResponder(h.host)
    print("Janela aberta por \(Int(seconds)) s. Tecle, digite (F1 alterna o modo de texto/IME), clique, role, troque de janela, use um controle.")
    let end = Date().addingTimeInterval(seconds)
    var state = InputState()
    var frame: UInt64 = 0
    while Date() < end {
        try? await Task.sleep(for: .milliseconds(16))
        frame += 1
        let events = h.drain()
        for e in events {
            if case .key(.init(0x3A), true, false, _) = e { h.host.textInputActive.toggle(); print("   [modo de texto: \(h.host.textInputActive)]") }
            print(e)
        }
        state.flush(events, at: .beforeUpdate(completedPhysicsFrames: frame, processFrame: frame))
    }
    monitor.stop()
    print("Fim. Teclas ainda apertadas no estado: \(state.physicalKeysDown.count); soltas por perda de foco: \(state.releasedByFocusLoss).")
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
