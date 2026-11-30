// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgePhysics

private func scenarioFile() throws -> Data {
    // Tests/ForgePhysicsTests/ScenarioTests.swift → raiz do repositório → Docs/oracle/scenarios.json
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try Data(contentsOf: root.appendingPathComponent("Docs/oracle/scenarios.json"))
}

@Suite struct ScenarioTests {
    @Test func allScenariosRunAndAreDeterministic() throws {
        let root = try ScenarioRunner.load(scenarioFile())
        let a = try ScenarioRunner.run(root: root), b = try ScenarioRunner.run(root: root)
        #expect(a.count >= 17)
        #expect(a == b, "a simulação deve ser determinística")
        for (name, samples) in a {
            #expect(samples.allSatisfy { $0.position.x.isFinite && $0.position.y.isFinite && $0.velocity.x.isFinite && $0.velocity.y.isFinite }, "\(name): NaN/∞")
        }
    }

    @Test func sampleOutcomesMatchTheExpectedBehaviour() throws {
        let r = try ScenarioRunner.run(root: ScenarioRunner.load(scenarioFile()))
        func last(_ n: String) -> FrameSample { r[n]!.last! }
        #expect(last("fall_onto_flat_floor").onFloor && abs(last("fall_onto_flat_floor").position.y - 60) < 0.1)
        #expect(last("walk_into_wall").onWall && last("walk_into_wall").position.x < 80)
        #expect(last("stand_on_30deg_slope").onFloor)
        #expect(!last("walk_off_ledge").onFloor && last("walk_off_ledge").position.y > 100)
        #expect(last("land_on_one_way_from_above").onFloor && abs(last("land_on_one_way_from_above").position.y + 5) < 0.2)
        #expect(last("jump_through_one_way_from_below").position.y < 0)
        #expect(abs(last("ride_horizontal_platform").position.x - 250) < 3)
        #expect(!r["walk_into_60deg_slope"]!.contains { $0.onFloor && $0.floorNormal.dot(Vec2(0, -1)) < 0.9 }, "60° nunca vira chão")
        #expect(r["walk_into_60deg_slope"]!.last!.position.x < 165, "a rampa de 60° bloqueia o avanço")
        // O ritmo do 'step_down' não perde o chão em nenhum quadro depois de começar a andar.
        #expect(r["step_down_0_9px_with_snap"]!.dropFirst(10).allSatisfy { $0.onFloor })
    }

    @Test func comparisonReportsZeroErrorAgainstItselfAndFindsADifference() throws {
        let root = try ScenarioRunner.load(scenarioFile())
        let results = try ScenarioRunner.run(root: root)
        let data = ScenarioRunner.json(results)
        let same = try ScenarioRunner.compare(data, data)
        #expect(same.allSatisfy { $0.maxPositionError == 0 && $0.firstFlagMismatch == nil })
        var changed = results
        changed["walk_on_flat_floor"]![50].position.x += 1
        changed["walk_into_wall"]![20].onFloor.toggle()
        let diff = try ScenarioRunner.compare(data, ScenarioRunner.json(changed))
        #expect(diff.first { $0.scenario == "walk_on_flat_floor" }!.maxPositionError > 0.9)
        #expect(diff.first { $0.scenario == "walk_into_wall" }!.firstFlagMismatch == 20)
    }

    /// Só roda com o resultado real do Godot (ver `Docs/oracle/README.md`).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["FORGE_GODOT_ORACLE"] != nil))
    func forgeMatchesTheRecordedGodotRun() throws {
        let path = try #require(ProcessInfo.processInfo.environment["FORGE_GODOT_ORACLE"])
        let godot = try #require(FileManager.default.contents(atPath: path))
        let forge = ScenarioRunner.json(try ScenarioRunner.run(root: ScenarioRunner.load(scenarioFile())))
        for row in try ScenarioRunner.compare(godot, forge) {
            #expect(row.maxPositionError < 0.05, "\(row.scenario): erro de posição \(row.maxPositionError)")
            #expect(row.firstFlagMismatch == nil, "\(row.scenario): flags divergem no quadro \(String(describing: row.firstFlagMismatch))")
        }
    }
}
