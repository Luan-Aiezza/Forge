// Copyright © 2026 Luan Aiezza.

import Foundation

/// Instância de sprite de **128 bytes**, no mesmo formato do `InstanceData` do canvas do Godot
/// (`servers/rendering/renderer_rd/renderer_canvas_render_rd.h:359`, com `static_assert == 128`).
///
/// Um sprite é **uma instância**: o vertex shader reconstrói os 4 cantos a partir de `dstRect` e
/// `srcRect`, sem vertex buffer, e a transformação vem de `world` (matriz 2×3).
public struct SpriteInstance: Sendable {
    /// Matriz 2×3 do item: eixos X e Y e a origem (colunas, como `model_matrix` no Godot).
    public var worldX = SIMD2<Float>(1, 0)
    public var worldY = SIMD2<Float>(0, 1)
    public var worldOrigin = SIMD2<Float>(0, 0)
    /// Reservado para 9-slice (etapa futura).
    public var ninepatchPixelSize = SIMD2<Float>(0, 0)
    /// Cor de modulação: sRGB, alpha reto (ADR 0013).
    public var modulation = SIMD4<Float>(1, 1, 1, 1)
    /// Reservado para 9-slice.
    public var ninepatchMargins = SIMD4<Float>(0, 0, 0, 0)
    /// Retângulo de destino em coordenadas locais do item: x, y, largura, altura.
    public var dstRect = SIMD4<Float>(0, 0, 0, 0)
    /// Retângulo de origem na textura em UV (0...1): u, v, largura, altura. **Largura ou altura
    /// negativa espelha o sprite** (a geometria é invertida; o UV usa o valor absoluto), como no Godot.
    public var srcRect = SIMD4<Float>(0, 0, 1, 1)
    public var padding = SIMD2<Float>(0, 0)
    public var flags: UInt32 = 0
    /// Deslocamento dos uniformes por instância (etapa 4.07); 0 = nenhum.
    public var instanceUniformsOffset: UInt32 = 0
    /// Índices de luz empacotados (16 luzes de 8 bits, como no Godot); 0 = sem luz.
    public var lights = SIMD4<UInt32>(0, 0, 0, 0)

    public init() {}

    public struct Flags {
        /// Troca os eixos do UV (equivale a `INSTANCE_FLAGS_TRANSPOSE_RECT`).
        public static let transposeRect: UInt32 = 1 << 5
        /// Só o triângulo `x + y ≤ 1` do quadrilátero unitário (os eixos do item são dois lados do triângulo).
        public static let triangle: UInt32 = 1 << 6
        /// A textura é amostrada pela posição no mundo: `uv = (mundo − ninepatchPixelSize) / (2 · padding.x) + 0.5` (luzes com sombra).
        public static let worldUV: UInt32 = 1 << 7
        /// Aceso por `Light2D` com a textura de normais do estado (`SpriteState.normal`).
        public static let lit: UInt32 = 1 << 8
        /// Não recebe a luz ambiente (as próprias luzes e a depuração).
        public static let noAmbient: UInt32 = 1 << 9
    }

    /// Sprite simples: retângulo `size` com o canto superior esquerdo em `position`.
    public init(position: SIMD2<Float>, size: SIMD2<Float>, src: SIMD4<Float> = SIMD4(0, 0, 1, 1),
                modulation: SIMD4<Float> = SIMD4(1, 1, 1, 1)) {
        worldOrigin = position
        dstRect = SIMD4(0, 0, size.x, size.y)
        srcRect = src
        self.modulation = modulation
    }

    /// Define a transformação a partir de escala e rotação (radianos, positiva de +X para +Y, ADR 0014).
    public mutating func setTransform(position: SIMD2<Float>, rotation: Float, scale: SIMD2<Float> = SIMD2(1, 1)) {
        let c = cos(rotation), s = sin(rotation)
        worldX = SIMD2(c * scale.x, s * scale.x)
        worldY = SIMD2(-s * scale.y, c * scale.y)
        worldOrigin = position
    }

    public static var stride: Int { MemoryLayout<SpriteInstance>.stride }
}
