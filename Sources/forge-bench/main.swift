// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeTesting

// forge-bench: roda os benchmarks, grava a linha de base e acusa regressão.
//
//   swift run -c release forge-bench                 roda e mostra os números
//   swift run -c release forge-bench --record        grava a linha de base desta máquina
//   swift run -c release forge-bench --check         compara com a linha de base; sai com 1 se houver regressão
//
// Benchmarks só são comparáveis na mesma máquina e em build release. A linha de base guarda uma
// entrada por máquina (modelo, chip e núcleos).

struct Options {
    var record = false
    var check = false
    var warnOnly = false
    var allowDebug = false
    var list = false
    var filter: String?
    var baselinePath: String?
    var tolerance = 0.25
}

func parse(_ args: [String]) -> Options? {
    let boolFlags: [String: WritableKeyPath<Options, Bool>] = [
        "--record": \.record, "--check": \.check, "--warn-only": \.warnOnly,
        "--allow-debug": \.allowDebug, "--list": \.list,
    ]
    var options = Options()
    var iterator = args.makeIterator()
    while let arg = iterator.next() {
        if let flag = boolFlags[arg] {
            options[keyPath: flag] = true
        } else if arg == "--filter" {
            options.filter = iterator.next()
        } else if arg == "--baseline" {
            options.baselinePath = iterator.next()
        } else if arg == "--tolerance", let value = iterator.next().flatMap(Double.init), value > 0 {
            options.tolerance = value
        } else {
            return nil
        }
    }
    return options
}

let usage = """
uso: forge-bench [--record | --check] [--warn-only] [--filter texto] [--list]
                 [--baseline caminho] [--tolerance 0.25] [--allow-debug]
"""

/// Sobe a partir do diretório atual até achar o `Package.swift`.
func packageRoot() -> URL {
    var url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    while url.path != "/" {
        if FileManager.default.fileExists(atPath: url.appendingPathComponent("Package.swift").path) { return url }
        url.deleteLastPathComponent()
    }
    return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
}

func padded(_ text: String, _ width: Int) -> String { text.padding(toLength: width, withPad: " ", startingAt: 0) }

func format(_ ms: Double) -> String { String(format: "%9.3f", ms) }

func verdictMark(_ verdict: BaselineVerdict) -> String {
    switch verdict {
    case .regression: "  REGRESSÃO"
    case .improved: "  melhorou"
    case .ok, .noBaseline: ""
    }
}

func report(_ comparisons: [BaselineComparison], hasBaseline: Bool) {
    let nameWidth = (comparisons.map(\.name.count).max() ?? 10) + 2
    print("\(padded("benchmark", nameWidth))   mediana ms      p95 ms   vs base")
    for c in comparisons {
        var line = "\(padded(c.name, nameWidth)) \(format(c.current.median))  \(format(c.current.p95))"
        if let ratio = c.ratio {
            line += String(format: "   %+5.1f%%", (ratio - 1) * 100) + verdictMark(c.verdict)
        } else if hasBaseline {
            line += "   (sem base)"
        }
        print(line)
    }
}

/// Decide o código de saída de `--check`.
func evaluate(_ comparisons: [BaselineComparison], options: Options) -> Int32 {
    let regressions = comparisons.filter { $0.verdict == .regression }
    let missing = comparisons.filter { $0.verdict == .noBaseline }.count
    if missing > 0 { print("\naviso: \(missing) benchmark(s) sem linha de base nesta máquina (rode --record).") }
    guard !regressions.isEmpty else {
        print("\nsem regressões.")
        return 0
    }
    print("\n\(regressions.count) regressão(ões) acima de \(Int(options.tolerance * 100))%.")
    return options.warnOnly ? 0 : 1
}

func execute(_ options: Options, cases: [BenchmarkCase], machine: MachineInfo) throws -> Int32 {
    let hasGPU = OffscreenContext.isAvailable
    if !hasGPU { print("aviso: sem GPU Metal; benchmarks de GPU ignorados.") }
    let results = cases.filter { hasGPU || !$0.requiresGPU }.map { $0.run() }

    let baselineURL = options.baselinePath.map { URL(fileURLWithPath: $0) }
        ?? packageRoot().appendingPathComponent("Benchmarks/baseline.json")
    var baseline = try BenchmarkBaseline.load(from: baselineURL)
    print("\nmáquina: \(machine.model), \(machine.chip), \(machine.cores) núcleos, macOS \(machine.osVersion)\n")
    let comparisons = baseline.compare(results, machine: machine, policy: RegressionPolicy(tolerance: options.tolerance))
    report(comparisons, hasBaseline: baseline.machines[machine.identifier] != nil)

    if options.record {
        baseline.record(results, machine: machine)
        try baseline.save(to: baselineURL)
        print("\nlinha de base gravada em \(baselineURL.path)")
    }
    return options.check ? evaluate(comparisons, options: options) : 0
}

func main() -> Int32 {
    guard let options = parse(Array(CommandLine.arguments.dropFirst())) else {
        print(usage)
        return 2
    }
    var cases = Suite.all
    if let filter = options.filter { cases = cases.filter { $0.name.contains(filter) } }
    if options.list {
        cases.forEach { print($0.name + ($0.requiresGPU ? "  (GPU)" : "")) }
        return 0
    }

    let machine = MachineInfo.current
    if machine.isDebugBuild {
        if options.record || options.check, !options.allowDebug {
            print("erro: build de debug. Use `swift run -c release forge-bench` (ou --allow-debug para ignorar).")
            return 2
        }
        print("aviso: build de debug; os números não são comparáveis.")
    }
    do {
        return try execute(options, cases: cases, machine: machine)
    } catch {
        print("erro: \(error)")
        return 2
    }
}

exit(main())
