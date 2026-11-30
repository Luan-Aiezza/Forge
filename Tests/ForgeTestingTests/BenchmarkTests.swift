// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgeTesting

@Suite struct BenchmarkTests {
    @Test func statsForOddAndEvenCounts() {
        let odd = BenchmarkStats(samples: [5, 1, 3, 2, 4])
        #expect(odd.median == 3 && odd.min == 1 && odd.max == 5 && odd.mean == 3 && odd.count == 5)
        let even = BenchmarkStats(samples: [4, 1, 3, 2])
        #expect(even.median == 2.5)
    }

    @Test func p95UsesTheNearestRank() {
        let samples = (1...100).map(Double.init)
        #expect(BenchmarkStats(samples: samples).p95 == 95)
        #expect(BenchmarkStats(samples: [7]).p95 == 7)
        #expect(BenchmarkStats(samples: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]).p95 == 10)
    }

    @Test func measureSkipsWarmupAndExcludesSetup() {
        nonisolated(unsafe) var setups = 0
        nonisolated(unsafe) var bodies = 0
        let result = Benchmark.measure("x", warmup: 2, iterations: 5, setup: { setups += 1 }, run: { _ in bodies += 1 })
        #expect(setups == 7 && bodies == 7)
        #expect(result.stats.count == 5)
        #expect(result.name == "x")
    }

    @Test func measureReportedUsesTheValuesTheBodyReturns() {
        nonisolated(unsafe) var n = 0.0
        let result = Benchmark.measureReported("gpu", warmup: 1, iterations: 4) { n += 1; return n }
        // Descarta o 1 (aquecimento); sobram 2, 3, 4, 5.
        #expect(result.stats.min == 2 && result.stats.max == 5 && result.stats.median == 3.5)
    }
}

@Suite struct BaselineTests {
    private func machine(_ model: String = "Mac1,1", cores: Int = 8) -> MachineInfo {
        MachineInfo(model: model, chip: "Chip", cores: cores, osVersion: "26.0", isDebugBuild: false)
    }

    private func result(_ name: String, median: Double) -> BenchmarkResult {
        BenchmarkResult(name: name, stats: BenchmarkStats(samples: [median]))
    }

    @Test func recordsAndComparesOnTheSameMachine() {
        var baseline = BenchmarkBaseline()
        baseline.record([result("a", median: 10), result("b", median: 1)], machine: machine())

        let comparisons = baseline.compare(
            [result("a", median: 10.5), result("b", median: 1.0)], machine: machine())
        #expect(comparisons.allSatisfy { $0.verdict == .ok })
    }

    @Test func detectsRegressionImprovementAndNoise() {
        var baseline = BenchmarkBaseline()
        baseline.record([result("slow", median: 10), result("fast", median: 10), result("tiny", median: 0.01)], machine: machine())
        let c = baseline.compare(
            [result("slow", median: 14), result("fast", median: 6), result("tiny", median: 0.03)], machine: machine())
        #expect(c[0].verdict == .regression)       // +40%
        #expect(c[1].verdict == .improved)         // −40%
        #expect(c[2].verdict == .ok)               // +200%, mas abaixo do piso absoluto de 0,02 ms
        #expect(abs((c[0].ratio ?? 0) - 1.4) < 1e-12)
    }

    @Test func policyToleranceIsConfigurable() {
        var baseline = BenchmarkBaseline()
        baseline.record([result("a", median: 10)], machine: machine())
        let current = [result("a", median: 11.5)]
        #expect(baseline.compare(current, machine: machine())[0].verdict == .ok)
        #expect(baseline.compare(current, machine: machine(), policy: RegressionPolicy(tolerance: 0.1))[0].verdict == .regression)
    }

    @Test func otherMachinesAndNewBenchmarksHaveNoBaseline() {
        var baseline = BenchmarkBaseline()
        baseline.record([result("a", median: 10)], machine: machine("MacA"))
        let otherMachine = baseline.compare([result("a", median: 99)], machine: machine("MacB"))
        #expect(otherMachine[0].verdict == .noBaseline && otherMachine[0].ratio == nil)
        let newBenchmark = baseline.compare([result("novo", median: 1)], machine: machine("MacA"))
        #expect(newBenchmark[0].verdict == .noBaseline)
    }

    @Test func recordingKeepsOtherMachinesAndMergesEntries() {
        var baseline = BenchmarkBaseline()
        baseline.record([result("a", median: 1)], machine: machine("MacA"))
        baseline.record([result("a", median: 2)], machine: machine("MacB"))
        baseline.record([result("b", median: 3)], machine: machine("MacA"))
        #expect(baseline.machines.count == 2)
        #expect(Set(baseline.machines[machine("MacA").identifier]!.entries.keys) == ["a", "b"])
        #expect(baseline.machines[machine("MacB").identifier]!.entries["a"]!.median == 2)
    }

    @Test func fileRoundTripIsDeterministic() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("baseline-\(UUID().uuidString).json")
        var baseline = BenchmarkBaseline()
        baseline.record([result("b", median: 2), result("a", median: 1)], machine: machine(), date: Date(timeIntervalSince1970: 0))
        try baseline.save(to: url)
        let first = try Data(contentsOf: url)
        #expect(try BenchmarkBaseline.load(from: url) == baseline)
        try baseline.save(to: url)
        #expect(try Data(contentsOf: url) == first)
        #expect(String(bytes: first, encoding: .utf8)?.contains("\"a\" :") == true)
    }

    @Test func missingFileLoadsAsEmpty() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("nao-existe-\(UUID().uuidString).json")
        #expect(try BenchmarkBaseline.load(from: url).machines.isEmpty)
    }

    @Test func unknownSchemaIsRejected() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("schema-\(UUID().uuidString).json")
        try Data(#"{"schema": 99, "machines": {}}"#.utf8).write(to: url)
        #expect(throws: (any Error).self) { _ = try BenchmarkBaseline.load(from: url) }
    }

    @Test func machineIdentifierIgnoresOSAndBuildType() {
        var a = machine(), b = machine()
        a.osVersion = "26.0"; b.osVersion = "27.1"; b.isDebugBuild = true
        #expect(a.identifier == b.identifier)
        #expect(machine(cores: 8).identifier != machine(cores: 10).identifier)
    }

    @Test func currentMachineIsDescribed() {
        let info = MachineInfo.current
        #expect(info.cores > 0 && !info.model.isEmpty)
    }
}
