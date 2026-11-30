// Copyright © 2026 Luan Aiezza.

import Foundation

/// Busca de caminho em grade (A\*), porta do `AStarGrid2D` do Godot 4.8-dev (`core/math/a_star_grid_2d.cpp`): células sólidas, peso por
/// célula, modos de diagonal, heurísticas, desempate por `g` maior e caminho parcial até o ponto mais próximo do destino.
/// Sem `jumping` (Jump Point Search).
public final class AStarGrid {
    public struct Cell: Hashable, Sendable { public var x: Int, y: Int; public init(_ x: Int, _ y: Int) { self.x = x; self.y = y } }
    public enum DiagonalMode: Sendable { case always, never, atLeastOneWalkable, onlyIfNoObstacles }
    public enum Heuristic: Sendable { case euclidean, manhattan, octile, chebyshev }

    public let width: Int, height: Int
    /// Vizinhança: `square` (4/8 vizinhos, ver `diagonalMode`; serve também para mapas isométricos, que são quadrados em coordenadas de célula)
    /// ou hexagonal (6 vizinhos; `oddRow` = linhas ímpares deslocadas, `hexagonalPointy`; `oddColumn` = colunas ímpares deslocadas, `hexagonalFlat`).
    public enum Topology: Sendable { case square, hexOddRow, hexOddColumn }
    public var topology = Topology.square
    /// Arestas extras (`NavigationLink2D`): atalhos que ligam células distantes.
    public private(set) var links: [Cell: [Cell]] = [:]
    public func addLink(from a: Cell, to b: Cell, bidirectional: Bool = true) {
        guard contains(a), contains(b), a != b else { return }
        links[a, default: []].append(b)
        if bidirectional { links[b, default: []].append(a) }
    }
    public var diagonalMode = DiagonalMode.always
    /// Custo entre vizinhos (padrão do Godot: euclidiana) e estimativa até o destino.
    public var computeHeuristic = Heuristic.euclidean
    public var estimateHeuristic = Heuristic.euclidean
    private var solid: [Bool]
    private var weights: [Float]

    public init(width: Int, height: Int) {
        precondition(width > 0 && height > 0 && width * height <= 16_000_000, "grade inválida")
        self.width = width; self.height = height
        solid = [Bool](repeating: false, count: width * height)
        weights = [Float](repeating: 1, count: width * height)
    }

    public func contains(_ c: Cell) -> Bool { c.x >= 0 && c.y >= 0 && c.x < width && c.y < height }
    private func i(_ c: Cell) -> Int { c.y * width + c.x }

    public func isSolid(_ c: Cell) -> Bool { contains(c) ? solid[i(c)] : true }   // fora da grade conta como parede
    public func setSolid(_ c: Cell, _ value: Bool = true) { if contains(c) { solid[i(c)] = value } }
    public func weight(_ c: Cell) -> Float { contains(c) ? weights[i(c)] : 1 }
    /// `weight_scale` do Godot: multiplica o custo de **entrar** na célula (≥ 0; 0 faz a célula de graça).
    public func setWeight(_ c: Cell, _ w: Float) { if contains(c), w >= 0, w.isFinite { weights[i(c)] = w } }
    public func fillSolid(x: Int, y: Int, width w: Int, height h: Int, _ value: Bool = true) {
        for yy in max(0, y)..<max(0, min(height, y + h)) { for xx in max(0, x)..<max(0, min(width, x + w)) { solid[yy * width + xx] = value } }
    }

    private func cube(_ c: Cell) -> (q: Int, r: Int) {
        topology == .hexOddRow ? (c.x - (c.y - (c.y & 1)) / 2, c.y) : (c.x, c.y - (c.x - (c.x & 1)) / 2)
    }

    func cost(_ h: Heuristic, _ a: Cell, _ b: Cell) -> Float {
        if topology != .square {   // distância em passos entre hexágonos (coordenadas cúbicas)
            let p = cube(a), q = cube(b)
            let dq = p.q - q.q, dr = p.r - q.r
            return Float(max(abs(dq), abs(dr), abs(dq + dr)))
        }
        let dx = Float(abs(a.x - b.x)), dy = Float(abs(a.y - b.y))
        switch h {
        case .euclidean: return (dx * dx + dy * dy).squareRoot()
        case .manhattan: return dx + dy
        case .octile: let f = Float(2).squareRoot() - 1; return dx < dy ? f * dx + dy : f * dy + dx
        case .chebyshev: return max(dx, dy)
        }
    }

    private func hexNeighbors(of c: Cell) -> [Cell] {
        let odd = topology == .hexOddRow ? (c.y & 1 == 1) : (c.x & 1 == 1)
        let d: [(Int, Int)]
        switch (topology, odd) {
        case (.hexOddRow, false): d = [(1, 0), (-1, 0), (0, -1), (-1, -1), (0, 1), (-1, 1)]
        case (.hexOddRow, true): d = [(1, 0), (-1, 0), (1, -1), (0, -1), (1, 1), (0, 1)]
        case (_, false): d = [(0, -1), (0, 1), (1, -1), (1, 0), (-1, -1), (-1, 0)]
        case (_, true): d = [(0, -1), (0, 1), (1, 0), (1, 1), (-1, 0), (-1, 1)]
        }
        return d.map { Cell(c.x + $0.0, c.y + $0.1) }.filter { !isSolid($0) }
    }

    private func neighbors(of c: Cell) -> [Cell] {
        var out = baseNeighbors(of: c)
        if let extra = links[c] { out.append(contentsOf: extra.filter { !isSolid($0) && !out.contains($0) }) }
        return out
    }

    private func baseNeighbors(of c: Cell) -> [Cell] {
        if topology != .square { return hexNeighbors(of: c) }
        func free(_ x: Int, _ y: Int) -> Bool { !isSolid(Cell(x, y)) }
        var out: [Cell] = []
        let top = free(c.x, c.y - 1), right = free(c.x + 1, c.y), bottom = free(c.x, c.y + 1), left = free(c.x - 1, c.y)
        if top { out.append(Cell(c.x, c.y - 1)) }
        if right { out.append(Cell(c.x + 1, c.y)) }
        if bottom { out.append(Cell(c.x, c.y + 1)) }
        if left { out.append(Cell(c.x - 1, c.y)) }
        let td0: Bool, td1: Bool, td2: Bool, td3: Bool
        switch diagonalMode {
        case .always: (td0, td1, td2, td3) = (true, true, true, true)
        case .never: (td0, td1, td2, td3) = (false, false, false, false)
        case .atLeastOneWalkable: (td0, td1, td2, td3) = (left || top, top || right, right || bottom, bottom || left)
        case .onlyIfNoObstacles: (td0, td1, td2, td3) = (left && top, top && right, right && bottom, bottom && left)
        }
        if td0, free(c.x - 1, c.y - 1) { out.append(Cell(c.x - 1, c.y - 1)) }
        if td1, free(c.x + 1, c.y - 1) { out.append(Cell(c.x + 1, c.y - 1)) }
        if td2, free(c.x + 1, c.y + 1) { out.append(Cell(c.x + 1, c.y + 1)) }
        if td3, free(c.x - 1, c.y + 1) { out.append(Cell(c.x - 1, c.y + 1)) }
        return out
    }

    private struct Node { var cell: Cell; var g: Float; var f: Float; var h: Float }

    /// Caminho de `from` até `to` (inclusive os dois). Vazio se `from` for sólido, estiver fora da grade, ou se `to` for sólido/inalcançável
    /// — a menos que `allowPartial`: aí vai até a célula alcançada mais perto do destino (desempate: menor `g`), como o Godot.
    public func path(from: Cell, to: Cell, allowPartial: Bool = false) -> [Cell] {
        guard contains(from), contains(to), !solid[i(from)] else { return [] }
        if from == to { return [from] }
        if solid[i(to)] && !allowPartial { return [] }
        var gScore: [Cell: Float] = [from: 0]
        var parent: [Cell: Cell] = [:]
        var closed: Set<Cell> = []
        // fila de prioridade: menor f; empate → maior g (mais perto do destino), como `SortPoints`
        var heap: [Node] = [Node(cell: from, g: 0, f: cost(estimateHeuristic, from, to), h: cost(estimateHeuristic, from, to))]
        func better(_ a: Node, _ b: Node) -> Bool { a.f < b.f || (a.f == b.f && a.g > b.g) }
        func push(_ n: Node) {
            heap.append(n)
            var k = heap.count - 1
            while k > 0 { let p = (k - 1) / 2; if better(heap[k], heap[p]) { heap.swapAt(k, p); k = p } else { break } }
        }
        func pop() -> Node {
            let top = heap[0]
            let last = heap.removeLast()
            if !heap.isEmpty {
                heap[0] = last
                var k = 0
                while true {
                    let l = 2 * k + 1, r = l + 1
                    var m = k
                    if l < heap.count, better(heap[l], heap[m]) { m = l }
                    if r < heap.count, better(heap[r], heap[m]) { m = r }
                    if m == k { break }
                    heap.swapAt(k, m); k = m
                }
            }
            return top
        }
        var closest = Node(cell: from, g: 0, f: heap[0].f, h: heap[0].h)   // `abs_f_score` = só a estimativa
        var found = false
        while !heap.isEmpty {
            let cur = pop()
            if closed.contains(cur.cell) { continue }   // entrada velha da fila
            if cur.h < closest.h || (cur.h == closest.h && cur.g < closest.g) { closest = cur }
            if cur.cell == to { found = true; break }
            closed.insert(cur.cell)
            for n in neighbors(of: cur.cell) where !closed.contains(n) {
                let g = cur.g + cost(computeHeuristic, cur.cell, n) * weights[i(n)]
                if let old = gScore[n], g >= old { continue }
                gScore[n] = g
                parent[n] = cur.cell
                let h = cost(estimateHeuristic, n, to)
                push(Node(cell: n, g: g, f: g + h, h: h))
            }
        }
        let end = found ? to : (allowPartial ? closest.cell : nil)
        guard var c = end else { return [] }
        var out = [c]
        while let p = parent[c] { out.append(p); c = p }
        return out.reversed()
    }

    /// Custo total de um caminho (para comparar e testar).
    public func pathCost(_ p: [Cell]) -> Float {
        zip(p, p.dropFirst()).reduce(0) { $0 + cost(computeHeuristic, $1.0, $1.1) * weights[i($1.1)] }
    }
}
