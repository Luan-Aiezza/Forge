// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeTesting

/// Tratamento da borda de alfa na importação (ADR 0013).
public enum AlphaBorder {
    /// Port de `Image::fix_alpha_edges` do Godot (`core/io/image.cpp:4468`).
    ///
    /// Para cada pixel com alfa **abaixo** de `threshold`, copia o **RGB** do pixel mais próximo
    /// (dentro de `radius`) cujo alfa seja **pelo menos** `threshold`. O alfa nunca muda. Sem isso, a
    /// filtragem linear mistura a cor das bordas com o RGB escondido sob a transparência (em geral
    /// preto) e desenha um contorno escuro em volta do sprite.
    ///
    /// Constantes do Godot: raio 4 e limiar de alfa 20.
    public static func fixed(_ image: RGBAImage, radius: Int = 4, threshold: UInt8 = 20) -> RGBAImage {
        var out = image
        let w = image.width, h = image.height
        for y in 0..<h {
            for x in 0..<w where image[x, y].a < threshold {
                var best = Int.max
                var color: (UInt8, UInt8, UInt8)?
                for ky in max(0, y - radius)...min(h - 1, y + radius) {
                    for kx in max(0, x - radius)...min(w - 1, x + radius) {
                        let dist = (y - ky) * (y - ky) + (x - kx) * (x - kx)
                        guard dist < best else { continue }
                        let p = image[kx, ky]
                        guard p.a >= threshold else { continue }
                        best = dist
                        color = (p.r, p.g, p.b)
                    }
                }
                if let color {
                    var p = out[x, y]
                    (p.r, p.g, p.b) = color
                    out[x, y] = p
                }
            }
        }
        return out
    }

    /// Pré-multiplica o alfa (opção de importação `premultiplyAlpha`).
    public static func premultiplied(_ image: RGBAImage) -> RGBAImage {
        var out = image
        for y in 0..<image.height {
            for x in 0..<image.width {
                var p = out[x, y]
                let a = Double(p.a) / 255
                p.r = UInt8((Double(p.r) * a).rounded())
                p.g = UInt8((Double(p.g) * a).rounded())
                p.b = UInt8((Double(p.b) * a).rounded())
                out[x, y] = p
            }
        }
        return out
    }
}

/// Atlas procedural para os testes: grade de tiles quadrados com *gutter* opcional.
public struct TestAtlas {
    public let image: RGBAImage
    public let tileSize: Int
    public let columns: Int
    public let padding: Int
    private let slot: Int

    /// `tiles[i]` é desenhado na célula `i`, em ordem de leitura. Com `padding > 0`, replica as bordas
    /// de cada tile em volta dele (equivalente a `use_texture_padding` do `TileSetAtlasSource`).
    public init(tiles: [RGBAImage], tileSize: Int, columns: Int, padding: Int) {
        precondition(tiles.allSatisfy { $0.width == tileSize && $0.height == tileSize })
        let rows = (tiles.count + columns - 1) / columns
        slot = tileSize + padding * 2
        var atlas = RGBAImage(width: columns * slot, height: rows * slot)
        for (i, tile) in tiles.enumerated() {
            let ox = (i % columns) * slot + padding, oy = (i / columns) * slot + padding
            for y in -padding..<(tileSize + padding) {
                for x in -padding..<(tileSize + padding) {
                    let sx = min(max(x, 0), tileSize - 1), sy = min(max(y, 0), tileSize - 1)
                    atlas[ox + x, oy + y] = tile[sx, sy]
                }
            }
        }
        image = atlas
        self.tileSize = tileSize
        self.columns = columns
        self.padding = padding
    }

    /// Retângulo UV (u, v, largura, altura) do conteúdo do tile `index`, sem o gutter.
    public func srcRect(_ index: Int) -> SIMD4<Float> {
        let ox = (index % columns) * slot + padding, oy = (index / columns) * slot + padding
        let w = Float(image.width), h = Float(image.height)
        return SIMD4(Float(ox) / w, Float(oy) / h, Float(tileSize) / w, Float(tileSize) / h)
    }

    // MARK: Tiles de teste

    public static func solid(_ size: Int, _ color: RGBAImage.Pixel) -> RGBAImage {
        RGBAImage(width: size, height: size, fill: color)
    }

    /// Xadrez de quadrados de `cell` pixels com duas cores: serve para checar amostragem `nearest`.
    public static func checker(_ size: Int, cell: Int, _ a: RGBAImage.Pixel, _ b: RGBAImage.Pixel) -> RGBAImage {
        var image = RGBAImage(width: size, height: size)
        for y in 0..<size {
            for x in 0..<size { image[x, y] = ((x / cell) + (y / cell)) % 2 == 0 ? a : b }
        }
        return image
    }

    /// Disco opaco sobre fundo **transparente com RGB preto** (como muitas ferramentas exportam).
    public static func disk(_ size: Int, radius: Float, _ color: RGBAImage.Pixel) -> RGBAImage {
        var image = RGBAImage(width: size, height: size, fill: .init(r: 0, g: 0, b: 0, a: 0))
        let c = Float(size) / 2
        for y in 0..<size {
            for x in 0..<size {
                let dx = Float(x) + 0.5 - c, dy = Float(y) + 0.5 - c
                if (dx * dx + dy * dy).squareRoot() <= radius { image[x, y] = color }
            }
        }
        return image
    }
}
