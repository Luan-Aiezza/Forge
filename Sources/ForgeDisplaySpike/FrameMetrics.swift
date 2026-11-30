// Copyright © 2026 Luan Aiezza.

import Foundation
import os

/// Um quadro registrado pelo spike. Tempos em segundos na base de `CACurrentMediaTime`
/// (a mesma de `CADisplayLink.timestamp` e de `MTLDrawable.presentedTime`).
public struct FrameRecord: Sendable {
    /// Timestamp do vsync informado pelo display link.
    public var tick: Double
    /// Quando o nosso callback começou a rodar.
    public var callbackStart: Double
    /// Tempo gasto esperando `nextDrawable()` (ms).
    public var acquireMs: Double
    /// Tempo de CPU para codificar o quadro (ms).
    public var encodeMs: Double
    public var textureWidth: Int
    public var textureHeight: Int
    public var expectedWidth: Int
    public var expectedHeight: Int
    public var onMainThread: Bool
    /// `false` para desenhos extras fora do display link (síncronos no resize).
    public var fromDisplayLink = true
    /// Quando o quadro apareceu na tela (0 = nunca foi apresentado).
    public var presented: Double = 0
    public var gpuMs: Double = 0

    public var sizeMismatch: Bool { textureWidth != expectedWidth || textureHeight != expectedHeight }
}

/// Mudança de tamanho esperada, para medir quanto demora até um quadro com o tamanho certo aparecer.
public struct ResizeEvent: Sendable, Equatable {
    public var time: Double
    public var width: Int
    public var height: Int
    public init(time: Double, width: Int, height: Int) { self.time = time; self.width = width; self.height = height }
}

/// Registro thread-safe de quadros e eventos de resize.
public final class FrameLog: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var records: [FrameRecord] = []
    private var events: [ResizeEvent] = []
    private var skippedTicks = 0

    public init() {}

    @discardableResult
    public func append(_ record: FrameRecord) -> Int {
        lock.withLock {
            records.append(record)
            return records.count - 1
        }
    }

    public func setPresented(_ index: Int, time: Double, gpuMs: Double) {
        lock.withLock {
            guard records.indices.contains(index) else { return }
            records[index].presented = time
            if gpuMs > 0 { records[index].gpuMs = gpuMs }
        }
    }

    public func setGPU(_ index: Int, gpuMs: Double) {
        lock.withLock {
            guard records.indices.contains(index) else { return }
            records[index].gpuMs = gpuMs
        }
    }

    public func addResize(_ event: ResizeEvent) { lock.withLock { events.append(event) } }
    public func addSkippedTick() { lock.withLock { skippedTicks += 1 } }

    public var snapshot: (records: [FrameRecord], events: [ResizeEvent], skipped: Int) {
        lock.withLock { (records, events, skippedTicks) }
    }

    public func reset() {
        lock.withLock {
            records.removeAll()
            events.removeAll()
            skippedTicks = 0
        }
    }
}

public struct Distribution: Equatable, Sendable {
    public var mean = 0.0, stdev = 0.0, p50 = 0.0, p95 = 0.0, p99 = 0.0, max = 0.0
    public var count = 0

    public init() {}

    public init(_ values: [Double]) {
        guard !values.isEmpty else { return }
        let sorted = values.sorted()
        count = values.count
        mean = values.reduce(0, +) / Double(count)
        stdev = (values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(count)).squareRoot()
        func rank(_ q: Double) -> Double { sorted[Swift.min(count - 1, Int((q * Double(count)).rounded(.up)) - 1 + (q == 0 ? 1 : 0))] }
        p50 = rank(0.5); p95 = rank(0.95); p99 = rank(0.99)
        max = sorted[count - 1]
    }
}

public struct FrameSummary: Equatable, Sendable {
    public var frames = 0
    /// Intervalo entre vsyncs informados pelo display link (ms).
    public var tickInterval = Distribution()
    /// Vsyncs que passaram sem callback (o intervalo foi maior que o nominal).
    public var droppedTicks = 0
    /// Tempo entre o vsync e o início do nosso callback (ms): latência de agendamento.
    public var callbackDelay = Distribution()
    /// Do início do callback até o quadro aparecer na tela (ms): latência de apresentação.
    public var presentLatency = Distribution()
    public var acquire = Distribution()
    public var encode = Distribution()
    public var gpu = Distribution()
    /// Quadros apresentados com textura de tamanho diferente do esperado (o sistema estica o quadro).
    public var sizeMismatchFrames = 0
    public var presentedFrames = 0
    public var framesOffMainThread = 0
    public var resizeEvents = 0
    /// Eventos de resize para os quais algum quadro com o tamanho certo foi apresentado depois.
    public var resizeMatched = 0
    /// Do evento de resize até o primeiro quadro apresentado com o tamanho novo (ms).
    public var resizeToCorrectFrame = Distribution()
    /// Preenchidos pelo executável (não vêm dos registros de quadro).
    public var setFrameSizePerFrame = 0.0
    public var skippedTicks = 0
    /// Quadros desenhados fora do display link.
    public var extraFrames = 0
}

public enum FrameAnalysis {
    /// `nominalInterval` em segundos (ex.: 1/60).
    public static func summarize(
        records: [FrameRecord], events: [ResizeEvent], nominalInterval: Double
    ) -> FrameSummary {
        var s = FrameSummary()
        s.frames = records.count
        guard !records.isEmpty else { return s }

        let linked = records.filter(\.fromDisplayLink)
        s.extraFrames = records.count - linked.count
        var intervals: [Double] = []
        for i in 1..<max(linked.count, 1) where linked.count > 1 {
            let delta = linked[i].tick - linked[i - 1].tick
            guard delta > 0 else { continue }
            intervals.append(delta * 1000)
            // Cada vsync a mais que o esperado entre dois callbacks é um quadro perdido.
            let missed = Int((delta / nominalInterval).rounded()) - 1
            if missed > 0 { s.droppedTicks += missed }
        }
        s.tickInterval = Distribution(intervals)
        s.callbackDelay = Distribution(records.map { ($0.callbackStart - $0.tick) * 1000 })
        s.acquire = Distribution(records.map(\.acquireMs))
        s.encode = Distribution(records.map(\.encodeMs))
        let presented = records.filter { $0.presented > 0 }
        s.presentedFrames = presented.count
        s.presentLatency = Distribution(presented.map { ($0.presented - $0.callbackStart) * 1000 })
        s.gpu = Distribution(presented.map(\.gpuMs))
        s.sizeMismatchFrames = presented.filter(\.sizeMismatch).count
        s.framesOffMainThread = records.filter { !$0.onMainThread }.count

        s.resizeEvents = events.count
        var latencies: [Double] = []
        for event in events {
            let match = presented
                .filter { $0.textureWidth == event.width && $0.textureHeight == event.height && $0.presented >= event.time }
                .map(\.presented).min()
            if let match { latencies.append((match - event.time) * 1000) }
        }
        s.resizeMatched = latencies.count
        s.resizeToCorrectFrame = Distribution(latencies)
        return s
    }
}
