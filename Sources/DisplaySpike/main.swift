// Copyright © 2026 Luan Aiezza.

import AppKit
import SwiftUI
import QuartzCore
import ForgeDisplaySpike

// S2: mede loop de exibição, resize e latência. Uso: DisplaySpike [--interactive] [--seconds N]

let arguments = CommandLine.arguments
let interactive = arguments.contains("--interactive")
func option(_ name: String) -> String? {
    guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
    return arguments[i + 1]
}
let coalesceOption = arguments.contains("--coalesce")
let onlyScenarios = option("--scenarios")?.split(separator: ",").map(String.init)
let onlyConfigs = option("--configs")?.split(separator: ",").map(String.init)
let drawableCounts = option("--drawables")?.split(separator: ",").compactMap { Int($0) } ?? [3]
let seconds: Double = {
    if let i = arguments.firstIndex(of: "--seconds"), i + 1 < arguments.count, let v = Double(arguments[i + 1]) { return v }
    return 3
}()

enum Scenario: String, CaseIterable {
    case idle, load6, load12, load20, stall40, resize, resizeLoad6
    var loadMs: Double { self == .load6 || self == .resizeLoad6 ? 6 : self == .load12 ? 12 : self == .load20 ? 20 : 0 }
    var resizes: Bool { self == .resize || self == .resizeLoad6 }
}

@MainActor
final class Harness {
    let window: NSWindow
    let host = MetalHostView(frame: NSRect(x: 0, y: 0, width: 800, height: 500))
    let log = FrameLog()
    let renderer: FrameRenderer
    var timers: [Timer] = []
    var coalesce = false

    init?() {
        guard let renderer = FrameRenderer(log: log) else { return nil }
        self.renderer = renderer
        window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 800, height: 500), styleMask: [.titled, .resizable, .closable],
            backing: .buffered, defer: false)
        let root = ZStack(alignment: .topLeading) {
            MetalSurface(host: host)
            Text("S2 spike").foregroundStyle(.white).padding(8)
        }
        window.contentView = NSHostingView(rootView: root)
        window.level = .floating
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        window.contentMinSize = NSSize(width: 300, height: 200)
    }

    func run(config: DisplayConfig, scenario: Scenario, drawables: Int, duration: Double) async -> FrameSummary {
        window.setContentSize(NSSize(width: 800, height: 500))
        try? await Task.sleep(for: .milliseconds(300))
        log.reset()
        host.coalesceTransactionDraw = coalesce
        host.start(config: config, renderer: renderer, drawables: drawables)
        let startTime = CACurrentMediaTime()
        let callsBefore = host.setFrameSizeCalls

        if scenario.loadMs > 0 {
            let ms = scenario.loadMs
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { _ in busyWait(milliseconds: ms) }
            RunLoop.main.add(t, forMode: .common)
            timers.append(t)
        }
        if scenario == .stall40 {
            // Trava a main por 40 ms a cada 100 ms (alerta, layout pesado de SwiftUI, GC de um app hospedeiro).
            let t = Timer(timeInterval: 0.1, repeats: true) { _ in busyWait(milliseconds: 40) }
            RunLoop.main.add(t, forMode: .common)
            timers.append(t)
        }
        if scenario.resizes {
            let t = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    let phase = (CACurrentMediaTime() - startTime) / 1.0 * 2 * .pi
                    self?.window.setContentSize(NSSize(width: 800 + 300 * sin(phase), height: 500 + 120 * cos(phase)))
                }
            }
            RunLoop.main.add(t, forMode: .common)
            timers.append(t)
        }
        try? await Task.sleep(for: .seconds(duration))
        host.stop()
        timers.forEach { $0.invalidate() }
        timers.removeAll()
        try? await Task.sleep(for: .milliseconds(200))    // deixa os handlers de apresentação chegarem
        let snap = log.snapshot
        var summary = FrameAnalysis.summarize(records: snap.records, events: snap.events, nominalInterval: 1.0 / 60)
        summary.setFrameSizePerFrame = Double(host.setFrameSizeCalls - callsBefore) / Double(max(1, summary.frames))
        summary.skippedTicks = snap.skipped
        return summary
    }
}

func fmt(_ d: Distribution) -> String {
    String(format: "%6.2f/%6.2f/%6.2f", d.mean, d.p99, d.max)
}

@MainActor
func runAll() async {
    guard let harness = Harness() else { print("sem Metal"); return }
    harness.coalesce = coalesceOption
    let screen = NSScreen.main
    print("Tela: \(screen?.frame.size ?? .zero) @\(screen?.backingScaleFactor ?? 0)x, "
          + "\(screen?.maximumFramesPerSecond ?? 0) Hz. Cada medida dura \(seconds) s.")
    let w = harness.window
    print("Janela: visível=\(w.isVisible) oclusão-visível=\(w.occlusionState.contains(.visible)) tela=\(w.screen?.localizedName ?? "nenhuma") ativo=\(NSApp.isActive)")
    print("Colunas: média/p99/máx em ms. tick=intervalo do vsync; atraso=vsync→callback; lat=callback→tela; "
          + "acq=espera nextDrawable; perd=vsyncs perdidos; esticados=quadros com textura≠view; "
          + "resize=setFrameSize→quadro correto; sfs/q=setFrameSize por quadro")
    print("config".padding(toLength: 16, withPad: " ", startingAt: 0) + "cenário".padding(toLength: 12, withPad: " ", startingAt: 0)
          + "dr  quadros  apres extra perd  tick                 atraso               lat                  acq                  esticados  resize(ok/total)  resize lat           sfs/q")
    let rows: [Scenario] = interactive ? [.idle] : Scenario.allCases
    for scenario in rows where onlyScenarios?.contains(scenario.rawValue) ?? true {
        for config in DisplayConfig.allCases where onlyConfigs?.contains(config.rawValue) ?? true {
            for drawables in drawableCounts {
                if interactive { print("\n>>> \(config.rawValue): arraste a borda da janela por \(Int(seconds)) s <<<") }
                let s = await harness.run(config: config, scenario: scenario, drawables: drawables, duration: seconds)
                let resize = s.resizeEvents == 0 ? "-" : "\(s.resizeMatched)/\(s.resizeEvents)"
                print(config.rawValue.padding(toLength: 16, withPad: " ", startingAt: 0)
                      + scenario.rawValue.padding(toLength: 12, withPad: " ", startingAt: 0)
                      + "\(drawables)   "
                      + String(format: "%6d  %5d %5d %4d  ", s.frames, s.presentedFrames, s.extraFrames, s.droppedTicks)
                      + "\(fmt(s.tickInterval))  \(fmt(s.callbackDelay))  \(fmt(s.presentLatency))  \(fmt(s.acquire))  "
                      + String(format: "%9d  ", s.sizeMismatchFrames)
                      + resize.padding(toLength: 16, withPad: " ", startingAt: 0) + "  "
                      + "\(fmt(s.resizeToCorrectFrame))  "
                      + String(format: "%.2f", s.setFrameSizePerFrame))
            }
        }
    }
}

/// CVDisplayLink só para comparar o jitter do callback (roda em thread própria, fora da main).
func measureCVDisplayLink(seconds: Double) {
    final class Box: @unchecked Sendable { var times: [Double] = []; let lock = NSLock() }
    let box = Box()
    var link: CVDisplayLink?
    CVDisplayLinkCreateWithActiveCGDisplays(&link)
    guard let link else { print("CVDisplayLink indisponível"); return }
    let ptr = Unmanaged.passRetained(box).toOpaque()
    CVDisplayLinkSetOutputCallback(link, { _, _, out, _, _, ctx in
        let b = Unmanaged<Box>.fromOpaque(ctx!).takeUnretainedValue()
        b.lock.lock(); b.times.append(CACurrentMediaTime()); b.lock.unlock()
        return kCVReturnSuccess
    }, ptr)
    CVDisplayLinkStart(link)
    Thread.sleep(forTimeInterval: seconds)
    CVDisplayLinkStop(link)
    box.lock.lock(); let t = box.times; box.lock.unlock()
    let deltas = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }
    let d = Distribution(deltas)
    print(String(format: "CVDisplayLink: %d callbacks, intervalo média/desvio/p99/máx = %.3f/%.3f/%.3f/%.3f ms, perdidos(>1,5 quadro) = %d",
                 t.count, d.mean, d.stdev, d.p99, d.max, deltas.filter { $0 > 25 }.count))
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.finishLaunching()
app.activate(ignoringOtherApps: true)
Task { @MainActor in
    if arguments.contains("--cv") { measureCVDisplayLink(seconds: seconds); exit(0) }
    await runAll()
    exit(0)
}
app.run()
