// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeDisplaySpike

@Suite struct FrameMetricsTests {
    private func record(
        tick: Double, callback: Double? = nil, presented: Double = 0, texture: (Int, Int) = (100, 100),
        expected: (Int, Int) = (100, 100), main: Bool = true, acquire: Double = 0, gpu: Double = 0
    ) -> FrameRecord {
        FrameRecord(
            tick: tick, callbackStart: callback ?? tick, acquireMs: acquire, encodeMs: 0.5, textureWidth: texture.0,
            textureHeight: texture.1, expectedWidth: expected.0, expectedHeight: expected.1, onMainThread: main,
            presented: presented, gpuMs: gpu)
    }

    @Test func distributionOfKnownValues() {
        let d = Distribution([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        #expect(d.mean == 5.5 && d.max == 10 && d.count == 10)
        #expect(d.p50 == 5 && d.p95 == 10 && d.p99 == 10)
        #expect(abs(d.stdev - 2.8722813232690143) < 1e-12)
        #expect(Distribution([]) == Distribution())
        #expect(Distribution([7]).p99 == 7)
    }

    @Test func steadyTicksHaveNoDroppedFrames() {
        let nominal = 1.0 / 60
        let records = (0..<120).map { record(tick: Double($0) * nominal) }
        let s = FrameAnalysis.summarize(records: records, events: [], nominalInterval: nominal)
        #expect(s.droppedTicks == 0)
        #expect(abs(s.tickInterval.mean - 1000.0 / 60) < 1e-9)
        #expect(s.tickInterval.stdev < 1e-9)
    }

    @Test func gapsCountEveryMissedVsync() {
        let nominal = 1.0 / 60
        // ticks 0, 1, 2, depois um salto de 4 períodos (3 perdidos), depois 1 salto de 2 (1 perdido).
        let ticks = [0, 1, 2, 6, 8].map { Double($0) * nominal }
        let s = FrameAnalysis.summarize(records: ticks.map { record(tick: $0) }, events: [], nominalInterval: nominal)
        #expect(s.droppedTicks == 4)
        #expect(abs(s.tickInterval.max - 4000.0 / 60) < 1e-9)
    }

    @Test func callbackDelayAndPresentLatencyAreMeasuredFromTheRightInstants() {
        let r = record(tick: 10.000, callback: 10.003, presented: 10.020)
        let s = FrameAnalysis.summarize(records: [r], events: [], nominalInterval: 1.0 / 60)
        #expect(abs(s.callbackDelay.mean - 3) < 1e-9)       // vsync → callback
        #expect(abs(s.presentLatency.mean - 17) < 1e-9)     // callback → tela
        #expect(s.presentedFrames == 1)
    }

    @Test func unpresentedFramesAreExcludedFromLatencyAndMismatch() {
        let a = record(tick: 0, presented: 0.02, texture: (50, 50), expected: (100, 100))
        let b = record(tick: 1, presented: 0, texture: (50, 50), expected: (100, 100))   // nunca apresentado
        let s = FrameAnalysis.summarize(records: [a, b], events: [], nominalInterval: 1)
        #expect(s.presentedFrames == 1 && s.sizeMismatchFrames == 1 && s.presentLatency.count == 1)
    }

    @Test func offMainThreadFramesAreCounted() {
        let s = FrameAnalysis.summarize(
            records: [record(tick: 0, main: false), record(tick: 1, main: true), record(tick: 2, main: false)],
            events: [], nominalInterval: 1)
        #expect(s.framesOffMainThread == 2)
    }

    @Test func resizeLatencyIsTheFirstPresentedFrameWithTheNewSizeAfterTheEvent() {
        let events = [
            ResizeEvent(time: 1.0, width: 200, height: 100),    // atendido por um quadro em 1.050
            ResizeEvent(time: 2.0, width: 300, height: 100),    // nenhum quadro 300×100 depois: superado
        ]
        let records = [
            record(tick: 0.9, presented: 0.95, texture: (200, 100)),     // antes do evento: não vale
            record(tick: 1.0, presented: 1.020, texture: (100, 100)),    // tamanho antigo
            record(tick: 1.03, presented: 1.050, texture: (200, 100)),   // atende
            record(tick: 1.06, presented: 1.080, texture: (200, 100)),
        ]
        let s = FrameAnalysis.summarize(records: records, events: events, nominalInterval: 1.0 / 60)
        #expect(s.resizeEvents == 2 && s.resizeMatched == 1)
        #expect(abs(s.resizeToCorrectFrame.mean - 50) < 1e-9)
    }

    @Test func logIsThreadSafeAndOrdersPresentedUpdates() async {
        let log = FrameLog()
        await withTaskGroup(of: Void.self) { group in
            for t in 0..<8 {
                group.addTask {
                    for i in 0..<250 {
                        let idx = log.append(FrameRecord(
                            tick: Double(t * 1000 + i), callbackStart: 0, acquireMs: 0, encodeMs: 0, textureWidth: 1,
                            textureHeight: 1, expectedWidth: 1, expectedHeight: 1, onMainThread: false))
                        log.setPresented(idx, time: 1, gpuMs: 2)
                    }
                }
            }
        }
        let snap = log.snapshot
        #expect(snap.records.count == 2000)
        #expect(snap.records.allSatisfy { $0.presented == 1 && $0.gpuMs == 2 })
    }
}
