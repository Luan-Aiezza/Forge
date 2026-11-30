// Copyright © 2026 Luan Aiezza.

import Testing
import ForgeMath
@testable import ForgeScene

@Suite struct AtlasPackerTests {
    private struct RNG { var s: UInt64; mutating func next(_ n: Int) -> Int { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return Int(s % UInt64(n)) } }

    private func check(_ r: AtlasPacker.Result, padding: Int, items: [AtlasPacker.Item], sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(r.placements.count == items.count, sourceLocation: sourceLocation)
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0) })
        for p in r.placements {
            #expect(p.width == byName[p.name]?.width && p.height == byName[p.name]?.height, sourceLocation: sourceLocation)
            #expect(p.x >= padding && p.y >= padding && p.x + p.width + padding <= r.width && p.y + p.height + padding <= r.height, "dentro do atlas com margem", sourceLocation: sourceLocation)
        }
        // nenhuma sobreposição, contando o padding de cada lado (dois itens ficam a ≥ padding um do outro)
        for (i, a) in r.placements.enumerated() {
            for b in r.placements[(i + 1)...] {
                let apart = a.x + a.width + padding <= b.x || b.x + b.width + padding <= a.x || a.y + a.height + padding <= b.y || b.y + b.height + padding <= a.y
                #expect(apart, "\(a.name) e \(b.name) se sobrepõem", sourceLocation: sourceLocation)
            }
        }
    }

    @Test func packsWithoutOverlapAndIsDeterministic() throws {
        var rng = RNG(s: 31)
        for n in [1, 2, 5, 20, 100, 200] {
            let items = (0..<n).map { AtlasPacker.Item(name: "s\($0)", width: 4 + rng.next(60), height: 4 + rng.next(60)) }
            for padding in [0, 1, 2] {
                let r = try AtlasPacker(padding: padding).pack(items)
                check(r, padding: padding, items: items)
                #expect(r.width & (r.width - 1) == 0 && r.height & (r.height - 1) == 0, "potência de 2")
                #expect(try AtlasPacker(padding: padding).pack(items.reversed()) == r, "a ordem de entrada não muda o resultado")
            }
        }
    }

    @Test func choosesTheSmallestPowerOfTwoThatFitsAndFillsWell() throws {
        let four = (0..<4).map { AtlasPacker.Item(name: "q\($0)", width: 30, height: 30) }
        let r = try AtlasPacker(padding: 1).pack(four)
        #expect(r.width * r.height <= 128 * 128 && r.occupancy > 0.4)
        let exact = (0..<4).map { AtlasPacker.Item(name: "e\($0)", width: 32, height: 32) }
        let e = try AtlasPacker(padding: 0).pack(exact)
        #expect(e.width == 64 && e.height == 64 && e.occupancy == 1, "4 quadrados de 32 sem padding preenchem 64×64")
        let single = try AtlasPacker(padding: 1).pack([.init(name: "x", width: 100, height: 20)])
        #expect(single.width == 128 && single.height == 32 || single.width == 128 && single.height == 64 || single.width >= 102)
    }

    @Test func nonPowerOfTwoTrimsToContent() throws {
        let items = [AtlasPacker.Item(name: "a", width: 50, height: 20), .init(name: "b", width: 30, height: 20)]
        let r = try AtlasPacker(padding: 1, powerOfTwo: false).pack(items)
        check(r, padding: 1, items: items)
        #expect(r.width * r.height <= 84 * 22, "lado a lado (82×22) é menor que empilhado")
    }

    @Test func rejectsInvalidInput() {
        #expect(throws: AtlasPacker.PackError.empty) { try AtlasPacker().pack([]) }
        #expect(throws: AtlasPacker.PackError.invalidSize(name: "z")) { try AtlasPacker().pack([.init(name: "z", width: 0, height: 4)]) }
        #expect(throws: AtlasPacker.PackError.duplicateName("d")) { try AtlasPacker().pack([.init(name: "d", width: 1, height: 1), .init(name: "d", width: 2, height: 2)]) }
        #expect(throws: AtlasPacker.PackError.tooLarge(name: "big", maxSize: 64)) { try AtlasPacker(maxSize: 64).pack([.init(name: "big", width: 64, height: 10)]) }
        #expect(throws: AtlasPacker.PackError.doesNotFit(maxSize: 64)) {
            try AtlasPacker(maxSize: 64).pack((0..<30).map { .init(name: "n\($0)", width: 30, height: 30) })
        }
    }
}

@Suite struct TilemapGridTests {
    @Test func parsesFlagsEmptiesAndRoundTrips() throws {
        let grid = try #require(TilemapGrid(csv: "3,,12h,7vt\n0,1,2,3\n"))
        #expect(grid.width == 4 && grid.height == 2)
        #expect(grid[0, 0].tile == 3 && grid[1, 0].isEmpty && grid[2, 0] == .init(tile: 12, flipH: true) && grid[3, 0] == .init(tile: 7, flipV: true, transpose: true))
        #expect(grid[99, 99].isEmpty && grid[-1, 0].isEmpty, "fora da grade é vazio")
        #expect(grid.csv == "3,,12h,7vt\n0,1,2,3")
        #expect(TilemapGrid(csv: grid.csv) == grid)
    }

    @Test func rejectsBadSyntaxAndHugeGrids() {
        for bad in ["x", "1,2,a", "3hh", "3q", "-2", "99999999999"] { #expect(TilemapGrid(csv: bad) == nil, "\(bad)") }
        #expect(TilemapGrid(csv: String(repeating: "1,", count: 100) + "\n") != nil)
        #expect(TilemapGrid(csv: "1,1,1\n1,1,1", maxCells: 5) == nil && TilemapGrid(csv: "1,1,1\n1,1,1", maxCells: 6) != nil, "o limite de células vale")
        #expect(TilemapGrid.maxCells == 4_000_000)
    }

    @Test func editingGrowsTheGridAndKeepsRowsAligned() {
        var g = TilemapGrid()
        g[2, 1] = .init(tile: 5)
        #expect(g.height == 2 && g.width == 3 && g.csv == ",,\n,,5")
        g[0, 0] = .init(tile: 1, flipH: true)
        #expect(g.csv == "1h,,\n,,5")
        #expect(TilemapGrid().csv == "")
    }

    @Test func tilemapIsPartOfTheStandardSchemaAndSurvivesTheFile() throws {
        let r = ComponentRegistry.standard()
        let text = #"{"kind":"scene","version":1,"entities":[{"id":"m","components":{"tilemap":{"tileSize":[8,8],"columns":4,"data":"0,1\n2,3"}}}]}"#
        let s = try SceneFile.read(Array(text.utf8))
        #expect(SceneValidator(registry: r).validate(s).filter { $0.severity >= .error }.isEmpty)
        #expect(try SceneFile.read(s.write(registry: r)) == s)
    }
}

@Suite struct TilemapGeometryTests {
    private let shapes: [TileShape] = [.square, .isometric, .hexagonalPointy, .hexagonalFlat]
    private let tile = SIMD2<Float>(32, 16)

    @Test func everyCellCenterMapsBackToItsCell() {
        for shape in shapes {
            let t = shape == .isometric ? SIMD2<Float>(32, 16) : (shape == .square ? SIMD2<Float>(16, 16) : SIMD2<Float>(32, 28))
            for y in 0..<12 {
                for x in 0..<12 {
                    let c = TilemapGeometry.center(x: x, y: y, shape: shape, tileSize: t)
                    let back = TilemapGeometry.cell(at: c, shape: shape, tileSize: t)
                    #expect(back.x == x && back.y == y, "\(shape) (\(x),\(y)) → \(back)")
                }
            }
        }
    }

    @Test func knownPositions() {
        #expect(TilemapGeometry.center(x: 0, y: 0, shape: .isometric, tileSize: tile) == SIMD2(0, 8))
        #expect(TilemapGeometry.center(x: 1, y: 0, shape: .isometric, tileSize: tile) == SIMD2(16, 16), "x cresce para a direita e para baixo")
        #expect(TilemapGeometry.center(x: 0, y: 1, shape: .isometric, tileSize: tile) == SIMD2(-16, 16), "y cresce para a esquerda e para baixo")
        let t = SIMD2<Float>(32, 36)
        #expect(TilemapGeometry.center(x: 0, y: 1, shape: .hexagonalPointy, tileSize: t) == SIMD2(32, 45), "linha ímpar desloca meia largura")
        #expect(TilemapGeometry.center(x: 1, y: 0, shape: .hexagonalFlat, tileSize: t) == SIMD2<Float>(40, 36), "coluna ímpar desce meia altura")
        #expect(TilemapGeometry.origin(x: 2, y: 3, shape: .square, tileSize: SIMD2(8, 8)) == SIMD2(16, 24))
    }

    @Test func pointsInsideADiamondBelongToThatCell() {
        for y in 2..<6 {
            for x in 2..<6 {
                let c = TilemapGeometry.center(x: x, y: y, shape: .isometric, tileSize: tile)
                for (dx, dy) in [(7, 0), (-7, 0), (0, 3), (0, -3), (5, 2), (-5, -2)] as [(Float, Float)] {   // dentro do losango 32×16
                    let cell = TilemapGeometry.cell(at: c + SIMD2(dx, dy), shape: .isometric, tileSize: tile)
                    #expect(cell.x == x && cell.y == y, "(\(x),\(y)) + (\(dx),\(dy)) → \(cell)")
                }
                // fora do losango (canto da caixa): é de outra célula
                let corner = TilemapGeometry.cell(at: c + SIMD2(15, 7), shape: .isometric, tileSize: tile)
                #expect(corner.x != x || corner.y != y)
            }
        }
    }

    @Test func visibleRangeCoversEveryCellInsideTheRect() {
        var seed: UInt64 = 5
        func rnd() -> Float { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Float(seed % 1000) / 1000 }
        for shape in shapes {
            let t = shape == .square ? SIMD2<Float>(16, 16) : SIMD2<Float>(32, 20)
            for _ in 0..<60 {
                let x0 = rnd() * 300 - 100, y0 = rnd() * 300 - 100
                let rect = (minX: x0, minY: y0, maxX: x0 + 30 + rnd() * 120, maxY: y0 + 30 + rnd() * 120)
                let cols = 24, rows = 24
                let area = Rect2(position: SIMD2(rect.minX, rect.minY), size: SIMD2(rect.maxX - rect.minX, rect.maxY - rect.minY))
                let range = TilemapGeometry.visibleRange(in: area, columns: cols, rows: rows, shape: shape, tileSize: t)
                for y in 0..<rows {
                    for x in 0..<cols {
                        let c = TilemapGeometry.center(x: x, y: y, shape: shape, tileSize: t)
                        guard c.x >= rect.minX, c.x <= rect.maxX, c.y >= rect.minY, c.y <= rect.maxY else { continue }
                        let r = range
                        #expect(r != nil && x >= r!.x0 && x <= r!.x1 && y >= r!.y0 && y <= r!.y1, "\(shape): (\(x),\(y)) fora da faixa \(String(describing: r))")
                    }
                }
            }
        }
        #expect(TilemapGeometry.visibleRange(in: Rect2(position: SIMD2(1e6, 1e6), size: SIMD2(1e6, 1e6)), columns: 4, rows: 4, shape: .square, tileSize: SIMD2(8, 8)) == nil)
    }
}
