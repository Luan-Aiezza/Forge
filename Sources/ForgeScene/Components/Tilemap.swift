// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// Mapa de tiles (3.8, fatia mínima): grade quadrada sobre um atlas em grade. Os dados são texto CSV —
/// uma linha de células por linha de texto — para o diff do git mostrar a célula que mudou.
/// Célula: vazia ou `-1` = sem tile; senão o índice do tile no atlas (da esquerda para a direita, de cima para baixo),
/// seguido de bandeiras opcionais `h` (espelha na horizontal), `v` (vertical), `t` (transpõe). Ex.: `3,,12h,7vt`.
/// Forma da célula (`TileSet.tile_shape` do Godot). A imagem do tile já vem na forma (losango, hexágono) dentro do atlas.
public enum TileShape: String, FieldEnum {
    /// Grade quadrada.
    case square
    /// Losango (isométrico), células crescendo para a direita e para baixo na tela (`layout = diamond right`).
    case isometric
    /// Hexágono de ponta para cima; linhas ímpares deslocadas meia largura para a direita.
    case hexagonalPointy
    /// Hexágono de lado para cima; colunas ímpares deslocadas meia altura para baixo.
    case hexagonalFlat
}

@Component("tilemap")
public struct Tilemap: Equatable {
    @Prop(assetKind: "texture") public var tileset: AssetRef = AssetRef(path: "")
    public var shape: TileShape = .square
    @Prop(min: 1) public var tileSize: SIMD2<Float> = SIMD2(16, 16)
    /// Colunas do atlas (quantos tiles por linha na imagem).
    @Prop(min: 1) public var columns: Int = 1
    /// Pixels entre tiles no atlas e margem da imagem (como `separation` e `margins` do `TileSetAtlasSource`).
    public var spacing: Int = 0
    public var margin: Int = 0
    @Prop(multiline: true) public var data: String = ""
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Grade já interpretada. `empty` = -1.
public struct TilemapGrid: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        public var tile: Int
        public var flipH = false, flipV = false, transpose = false
        public static let empty = Cell(tile: -1)
        public var isEmpty: Bool { tile < 0 }
        public init(tile: Int, flipH: Bool = false, flipV: Bool = false, transpose: Bool = false) {
            self.tile = tile; self.flipH = flipH; self.flipV = flipV; self.transpose = transpose
        }
    }

    public static let maxCells = 4_000_000
    public private(set) var rows: [[Cell]]
    public var height: Int { rows.count }
    public var width: Int { rows.map(\.count).max() ?? 0 }

    public init(rows: [[Cell]] = []) { self.rows = rows }

    /// `nil` se a célula tem sintaxe inválida ou a grade passa de `maxCells`.
    public init?(csv: String, maxCells: Int = TilemapGrid.maxCells) {
        var rows: [[Cell]] = []
        var total = 0
        for line in csv.split(separator: "\n", omittingEmptySubsequences: false) {
            var row: [Cell] = []
            if line.allSatisfy({ $0 == " " || $0 == "\r" }) { rows.append(row); continue }   // linha em branco = linha sem células
            for token in line.split(separator: ",", omittingEmptySubsequences: false) {
                let t = token.trimmingCharacters(in: .whitespaces)
                if t.isEmpty { row.append(.empty); continue }
                var digits = "", flags = ""
                for ch in t { if ch.isNumber || (ch == "-" && digits.isEmpty) { digits.append(ch) } else { flags.append(ch) } }
                guard let id = Int(digits), id >= -1, id < 1 << 24, flags.allSatisfy({ "hvt".contains($0) }), Set(flags).count == flags.count else { return nil }
                row.append(Cell(tile: id, flipH: flags.contains("h"), flipV: flags.contains("v"), transpose: flags.contains("t")))
            }
            total += row.count
            if total > maxCells { return nil }
            rows.append(row)
        }
        while let last = rows.last, last.isEmpty { rows.removeLast() }   // linhas finais em branco
        self.rows = rows
    }

    public subscript(x: Int, y: Int) -> Cell {
        get { y >= 0 && y < rows.count && x >= 0 && x < rows[y].count ? rows[y][x] : .empty }
        set {
            guard x >= 0, y >= 0, x < 1 << 16, y < 1 << 16 else { return }
            while rows.count <= y { rows.append([]) }
            while rows[y].count <= x { rows[y].append(.empty) }
            rows[y][x] = newValue
        }
    }

    /// Texto canônico (linhas com o mesmo comprimento; sem espaços; vazio onde não há tile).
    public var csv: String {
        let w = width
        return rows.map { row in
            (0..<w).map { x -> String in
                guard x < row.count, !row[x].isEmpty else { return "" }
                let c = row[x]
                return String(c.tile) + (c.flipH ? "h" : "") + (c.flipV ? "v" : "") + (c.transpose ? "t" : "")
            }.joined(separator: ",")
        }.joined(separator: "\n")
    }
}

extension TilemapGrid {
    /// Grade de navegação (A\*) com o tamanho do mapa: as células em que `blocked` devolve `true` ficam sólidas; células **vazias** são
    /// caminháveis (`emptyBlocks: true` inverte: só o que tem tile é caminhável, como um piso).
    public func navigation(emptyBlocks: Bool = false, blocked: (Cell) -> Bool = { _ in false }) -> AStarGrid {
        let grid = AStarGrid(width: max(1, width), height: max(1, height))
        for y in 0..<max(1, height) {
            for x in 0..<max(1, width) {
                let c = self[x, y]
                let solid = c.isEmpty ? emptyBlocks : blocked(c)
                if solid { grid.setSolid(.init(x, y)) }
            }
        }
        return grid
    }
}
