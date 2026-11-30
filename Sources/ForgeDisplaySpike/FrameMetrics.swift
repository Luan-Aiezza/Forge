// Copyright © 2026 Luan Aiezza.

import Foundation
import os

/// A recorded frame. Times are in seconds on the `CACurrentMediaTime` timebase
/// (the same as `CADisplayLink.timestamp` and `MTLDrawable.presentedTime`).
public struct FrameRecord: Sendable {
    /// Vsync timestamp reported by the display link.
    public var tick: Double
    /// When our callback started running.
    public var callbackStart: Double
    /// Time spent waiting for `nextDrawable()` (ms).
    public var acquireMs: Double
    /// CPU time to encode the frame (ms).
    public var encodeMs: Double
    public var textureWidth: Int
    public var textureHeight: Int
    public var expectedWidth: Int
    public var expectedHeight: Int
    public var onMainThread: Bool
    /// `false` for extra draws outside the display link (synchronous on resize).
    public var fromDisplayLink = true
    /// When the frame appeared on screen (0 = never presented).
    public var presented: Double = 0
    public var gpuMs: Double = 0

    public var sizeMismatch: Bool { textureWidth != expectedWidth || textureHeight != expectedHeight }
}

/// Expected size change, used to measure how long until a frame with the right size appears.
public struct ResizeEvent: Sendable, Equatable {
    public var time: Double
    public var width: Int
    public var height: Int
    public init(time: Double, width: Int, height: Int) { self.time = time; self.width = width; self.height = height }
}

/// Thread-safe log of frames and resize events.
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
    /// Interval between vsyncs reported by the display link (ms).
    public var tickInterval = Distribution()
    /// Vsyncs that passed without a callback (the interval was longer than nominal).
    public var droppedTicks = 0
    /// Time between the vsync and the start of our callback (ms): scheduling latency.
    public var callbackDelay = Distribution()
    /// From callback start until the frame appears on screen (ms): presentation latency.
    public var presentLatency = Distribution()
    public var acquire = Distribution()
    public var encode = Distribution()
    public var gpu = Distribution()
    /// Frames presented with a texture size different from expected (the system stretches the frame).
    public var sizeMismatchFrames = 0
    public var presentedFrames = 0
    public var framesOffMainThread = 0
    public var resizeEvents = 0
    /// Resize events for which a frame with the right size was presented afterwards.
    public var resizeMatched = 0
    /// From the resize event until the first frame presented at the new size (ms).
    public var resizeToCorrectFrame = Distribution()
    /// Filled in by the executable (not derived from the frame records).
    public var setFrameSizePerFrame = 0.0
    public var skippedTicks = 0
    /// Frames drawn outside the display link.
    public var extraFrames = 0
}

public enum FrameAnalysis {
    /// `nominalInterval` in seconds (e.g. 1/60).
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
            // Each vsync beyond the expected one between two callbacks is a dropped frame.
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
