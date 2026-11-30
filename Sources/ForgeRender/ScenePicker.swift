// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeMath
import ForgeScene

/// Picking (3.6): quais entidades estão sob um ponto da tela, da **mais à frente** para a de trás, na mesma ordem
/// de desenho do renderer ((camada, z, ordem da árvore)). Considera `Sprite` (retângulo transformado), `Text` e
/// `Tilemap` (só células não vazias). Sprites com alfa < 0,007 não são clicáveis (como não são desenhados).
public enum ScenePicker {
    public static func entities(at screenPoint: Vector2, in world: inout World, viewport: Vector2) -> [Entity] {
        TransformSystem.propagate(&world)
        let toScreen = SceneRenderer.currentCamera(in: world, viewport: viewport)?.worldToScreen ?? .identity
        var entities = world.treeOrder()
        let listed = Set(entities)
        world.forEachEntity { if !listed.contains($0) { entities.append($0) } }
        var hits: [(entity: Entity, layer: Int, z: Int, order: Int)] = []
        for (order, e) in entities.enumerated() {
            guard let g = world.get(GlobalTransform.self, for: e) else { continue }
            let local = (toScreen * g.matrix).affineInverse.xform(screenPoint)   // ponto da tela no espaço local da entidade
            if let s = world.get(Sprite.self, for: e), s.tint.w >= 0.007 {
                let size = s.size == .zero ? Vector2(8, 8) : s.size
                if Rect2(position: s.offset - size * 0.5, size: size).contains(local) { hits.append((e, s.layer, s.z, order)) }
            } else if let t = world.get(Text.self, for: e), !t.text.isEmpty {
                let l = TextLayout.make(text: t.text, fontName: "", size: Double(t.size), maxWidth: Double(t.maxWidth), align: t.align)
                if Rect2(x: 0, y: 0, width: Float(l.width), height: Float(l.height)).contains(local) { hits.append((e, t.layer, t.z, order)) }
            } else if let m = world.get(Tilemap.self, for: e), let grid = TilemapGrid(csv: m.data), m.tileSize.x > 0, m.tileSize.y > 0 {
                let cell = TilemapGeometry.cell(at: local, shape: m.shape, tileSize: m.tileSize)
                if cell.x >= 0, cell.y >= 0, !grid[cell.x, cell.y].isEmpty { hits.append((e, m.layer, m.z, order)) }
            }
        }
        return hits.sorted { a, b in (a.layer, a.z, a.order) > (b.layer, b.z, b.order) }.map(\.entity)
    }

    /// A entidade mais à frente sob o ponto, ou `nil`.
    public static func topEntity(at p: Vector2, in world: inout World, viewport: Vector2) -> Entity? { entities(at: p, in: &world, viewport: viewport).first }
}

/// Linhas e formas de depuração (3.6/3.14), desenhadas por cima da cena com o mesmo pipeline de sprites.
/// Em espaço de **mundo** (seguem a câmera) ou de **tela** (fixas). Esvaziado a cada quadro com `clear()`.
public final class DebugDraw {
    public struct Item { var instance: SpriteInstance; var screenSpace: Bool }
    public private(set) var items: [Item] = []
    public init() {}

    public func clear() { items.removeAll(keepingCapacity: true) }

    public func line(from a: Vector2, to b: Vector2, color: Color = .white, width: Float = 1, screen: Bool = false) {
        let d = b - a
        let len = d.length
        guard len > 0, width > 0 else { return }
        var inst = SpriteInstance()
        inst.setTransform(position: a, rotation: d.angle)
        inst.dstRect = SIMD4(0, -width / 2, len, width)
        inst.modulation = color.simd
        items.append(Item(instance: inst, screenSpace: screen))
    }

    public func rect(_ r: Rect2, color: Color = .white, width: Float = 1, screen: Bool = false) {
        let p = [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]
        for i in 0..<4 { line(from: p[i], to: p[(i + 1) % 4], color: color, width: width, screen: screen) }
    }

    public func circle(center: Vector2, radius: Float, color: Color = .white, width: Float = 1, segments: Int = 24, screen: Bool = false) {
        let n = max(3, min(segments, 256))
        var prev = center + Vector2(radius, 0)
        for i in 1...n {
            let a = Float(i) / Float(n) * 2 * .pi
            let next = center + Vector2(cosf(a), sinf(a)) * radius
            line(from: prev, to: next, color: color, width: width, screen: screen)
            prev = next
        }
    }

    public func cross(at p: Vector2, size: Float = 4, color: Color = .white, screen: Bool = false) {
        line(from: p - Vector2(size, 0), to: p + Vector2(size, 0), color: color, screen: screen)
        line(from: p - Vector2(0, size), to: p + Vector2(0, size), color: color, screen: screen)
    }
}
