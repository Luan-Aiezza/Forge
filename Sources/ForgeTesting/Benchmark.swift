// Copyright © 2026 Luan Aiezza.

import Foundation

/// Benchmark statistics, in milliseconds.
public struct BenchmarkStats: Codable, Equatable, Sendable {
    public var median: Double
    public var mean: Double
    public var p95: Double
    public var min: Double
    public var max: Double
    public var count: Int

    /// `samples` must not be empty. The percentile uses the nearest-rank method.
    public init(samples: [Double]) {
        precondition(!samples.isEmpty, "BenchmarkStats: no samples")
        let sorted = samples.sorted()
        let n = sorted.count
        count = n
        min = sorted[0]
        max = sorted[n - 1]
        mean = sorted.reduce(0, +) / Double(n)
        median = n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2
        p95 = sorted[Swift.min(n - 1, Int((0.95 * Double(n)).rounded(.up)) - 1)]
    }
}

public struct BenchmarkResult: Codable, Equatable, Sendable {
    public var name: String
    public var stats: BenchmarkStats
}

public enum Benchmark {
    /// Measures wall-clock time of `body`. `setup` runs before each iteration and is **not** timed.
    public static func measure<State>(
        _ name: String, warmup: Int = 3, iterations: Int = 20,
        setup: () -> State, run body: (inout State) -> Void
    ) -> BenchmarkResult {
        var samples: [Double] = []
        samples.reserveCapacity(iterations)
        for i in 0..<(warmup + iterations) {
            var state = setup()
            let start = DispatchTime.now().uptimeNanoseconds
            body(&state)
            let end = DispatchTime.now().uptimeNanoseconds
            if i >= warmup { samples.append(Double(end - start) / 1_000_000) }
        }
        return BenchmarkResult(name: name, stats: BenchmarkStats(samples: samples))
    }

    public static func measure(
        _ name: String, warmup: Int = 3, iterations: Int = 20, _ body: () -> Void
    ) -> BenchmarkResult {
        measure(name, warmup: warmup, iterations: iterations, setup: { () }, run: { _ in body() })
    }

    /// For timings that `body` measures itself (e.g. GPU time): `body` returns milliseconds.
    public static func measureReported(
        _ name: String, warmup: Int = 3, iterations: Int = 20, _ body: () -> Double
    ) -> BenchmarkResult {
        var samples: [Double] = []
        for i in 0..<(warmup + iterations) {
            let ms = body()
            if i >= warmup { samples.append(ms) }
        }
        return BenchmarkResult(name: name, stats: BenchmarkStats(samples: samples))
    }
}

// MARK: - Machine

/// Identifies the machine that produced the numbers. Benchmarks are only comparable on the same machine.
public struct MachineInfo: Codable, Equatable, Sendable {
    public var model: String
    public var chip: String
    public var cores: Int
    public var osVersion: String
    public var isDebugBuild: Bool

    /// Stable baseline key for the machine (excludes OS version and build type).
    public var identifier: String { "\(model)|\(chip)|\(cores)c" }

    public static var current: MachineInfo {
        #if DEBUG
        let debug = true
        #else
        let debug = false
        #endif
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return MachineInfo(
            model: sysctlString("hw.model") ?? "unknown",
            chip: sysctlString("machdep.cpu.brand_string") ?? "unknown",
            cores: ProcessInfo.processInfo.activeProcessorCount,
            osVersion: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            isDebugBuild: debug)
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(bytes: bytes, encoding: .utf8)
    }
}

// MARK: - Baseline

public struct MachineBaseline: Codable, Equatable, Sendable {
    public var info: MachineInfo
    public var recordedAt: String
    public var entries: [String: BenchmarkStats]
}

/// Versioned JSON file with each machine's baselines (`Benchmarks/baseline.json`).
public struct BenchmarkBaseline: Codable, Equatable, Sendable {
    public var schema = 1
    public var machines: [String: MachineBaseline] = [:]

    public init() {}

    public static func load(from url: URL) throws -> BenchmarkBaseline {
        guard FileManager.default.fileExists(atPath: url.path) else { return BenchmarkBaseline() }
        let baseline = try JSONDecoder().decode(BenchmarkBaseline.self, from: Data(contentsOf: url))
        guard baseline.schema == 1 else {
            throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: "unsupported schema \(baseline.schema)"])
        }
        return baseline
    }

    /// Deterministic JSON (sorted keys) for clean diffs.
    public func save(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (encoder.encode(self) + Data("\n".utf8)).write(to: url, options: .atomic)
    }

    /// Records (or replaces) results for `machine`, keeping other machines.
    public mutating func record(_ results: [BenchmarkResult], machine: MachineInfo, date: Date = Date()) {
        var entries = machines[machine.identifier]?.entries ?? [:]
        for r in results { entries[r.name] = r.stats }
        machines[machine.identifier] = MachineBaseline(
            info: machine, recordedAt: ISO8601DateFormatter().string(from: date), entries: entries)
    }
}

// MARK: - Comparison

public enum BaselineVerdict: String, Equatable, Sendable {
    case ok
    case improved
    case regression
    case noBaseline
}

/// When a difference counts as a regression.
public struct RegressionPolicy: Equatable, Sendable {
    /// Relative median increase above which it is a regression (0.25 = +25%).
    public var tolerance: Double
    /// Absolute differences below this (ms) are noise and never count.
    public var absoluteFloorMs: Double

    public init(tolerance: Double = 0.25, absoluteFloorMs: Double = 0.02) {
        self.tolerance = tolerance
        self.absoluteFloorMs = absoluteFloorMs
    }
}

public struct BaselineComparison: Equatable, Sendable {
    public var name: String
    public var current: BenchmarkStats
    public var baseline: BenchmarkStats?
    /// `current.median / baseline.median`.
    public var ratio: Double?
    public var verdict: BaselineVerdict
}

extension BenchmarkBaseline {
    public func compare(
        _ results: [BenchmarkResult], machine: MachineInfo, policy: RegressionPolicy = RegressionPolicy()
    ) -> [BaselineComparison] {
        let known = machines[machine.identifier]?.entries ?? [:]
        return results.map { result in
            guard let base = known[result.name], base.median > 0 else {
                return BaselineComparison(name: result.name, current: result.stats, baseline: nil, ratio: nil, verdict: .noBaseline)
            }
            let ratio = result.stats.median / base.median
            let delta = result.stats.median - base.median
            let verdict: BaselineVerdict
            if ratio > 1 + policy.tolerance, delta > policy.absoluteFloorMs {
                verdict = .regression
            } else if ratio < 1 - policy.tolerance, -delta > policy.absoluteFloorMs {
                verdict = .improved
            } else {
                verdict = .ok
            }
            return BaselineComparison(name: result.name, current: result.stats, baseline: base, ratio: ratio, verdict: verdict)
        }
    }
}
