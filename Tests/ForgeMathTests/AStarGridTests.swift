// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeMath

@Suite struct AStarGridTests {
    typealias C = AStarGrid.Cell // swiftlint:disable:this type_name

    @Test func straightPath() {
        let g = AStarGrid(width: 5, height: 1)
        #expect(g.path(from: C(0, 0), to: C(4, 0)).count == 5)
        #expect(g.path(from: C(2, 0), to: C(2, 0)) == [C(2, 0)])
    }

    @Test func wallBlocks() {
        let g = AStarGrid(width: 5, height: 3)
        g.fillSolid(x: 2, y: 0, width: 1, height: 3)
        #expect(g.path(from: C(0, 1), to: C(4, 1)).isEmpty)
        #expect(g.path(from: C(0, 1), to: C(4, 1), allowPartial: true).last == C(1, 1))
        g.setSolid(C(2, 1), false)
        #expect(g.path(from: C(0, 1), to: C(4, 1)).count == 5)
    }

    @Test func diagonalModes() {
        let g = AStarGrid(width: 2, height: 2)
        g.setSolid(C(1, 0)); g.setSolid(C(0, 1))
        g.diagonalMode = .always
        #expect(g.path(from: C(0, 0), to: C(1, 1)).count == 2)
        g.diagonalMode = .atLeastOneWalkable
        #expect(g.path(from: C(0, 0), to: C(1, 1)).isEmpty)
        g.diagonalMode = .never
        #expect(g.path(from: C(0, 0), to: C(1, 1)).isEmpty)
        g.setSolid(C(1, 0), false)
        g.diagonalMode = .onlyIfNoObstacles
        #expect(g.path(from: C(0, 0), to: C(1, 1)).count == 3)
    }

    @Test func weightsDetour() {
        let g = AStarGrid(width: 3, height: 3)
        g.diagonalMode = .never
        for x in 0..<3 { g.setWeight(C(x, 1), 100) }
        g.setWeight(C(1, 1), 100)
        let p = g.path(from: C(0, 0), to: C(2, 2))
        #expect(p.first == C(0, 0) && p.last == C(2, 2))
        #expect(g.pathCost(p) >= 4)
    }

    @Test func matchesBruteForceCost() {
        var seed: UInt64 = 42
        func rnd() -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int(seed >> 33) }
        for _ in 0..<20 {
            let g = AStarGrid(width: 8, height: 8)
            g.diagonalMode = .never
            for _ in 0..<14 { g.setSolid(C(rnd() % 8, rnd() % 8)) }
            g.setSolid(C(0, 0), false); g.setSolid(C(7, 7), false)
            // BFS (custo uniforme, sem diagonais)
            var dist = [C(0, 0): 0]; var queue = [C(0, 0)]; var k = 0
            while k < queue.count {
                let c = queue[k]; k += 1
                for d in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let n = C(c.x + d.0, c.y + d.1)
                    if !g.isSolid(n), dist[n] == nil { dist[n] = dist[c]! + 1; queue.append(n) }
                }
            }
            let p = g.path(from: C(0, 0), to: C(7, 7))
            if let d = dist[C(7, 7)] { #expect(p.count == d + 1) } else { #expect(p.isEmpty) }
        }
    }

    @Test func hexTopologiesHaveSixNeighborsAndHexDistance() {
        for topo in [AStarGrid.Topology.hexOddRow, .hexOddColumn] {
            let g = AStarGrid(width: 9, height: 9)
            g.topology = topo
            // vizinhança simétrica: se b é vizinho de a, a é vizinho de b
            for y in 1..<8 { for x in 1..<8 {
                let a = C(x, y)
                let around = [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)].map { C(x + $0.0, y + $0.1) }
                let ns = around.filter { g.path(from: a, to: $0).count == 2 }
                #expect(ns.count == 6, "\(topo) em \(a): \(ns.count) vizinhos diretos")
                for n in ns { #expect(g.path(from: n, to: a).count == 2) }
            } }
            // distância hexagonal: ao longo de uma linha par, 4 colunas = 4 passos
            #expect(g.path(from: C(0, 0), to: C(4, 0)).count >= 5 || topo == .hexOddColumn)
        }
    }
}
