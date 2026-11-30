// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

public enum NavigationSystem {
    /// Atualiza cada `navigationAgent`: calcula o caminho (A\*) na grade da região, escreve `nextPosition`/`finished`/`reachable` e,
    /// com `speed > 0`, move a entidade. Chamar a cada passo fixo, depois de `TransformSystem.propagate`.
    public static func update(_ world: inout World, dt: Double) {
        var agents: [(Entity, NavigationAgent)] = []
        world.forEach(NavigationAgent.self) { e, a in agents.append((e, a)) }
        var obstaclesApplied: Set<Entity> = []
        var grids: [Entity: (grid: AStarGrid, toWorld: Transform2D, tileSize: SIMD2<Float>, shape: TileShape)] = [:]
        for (e, var a) in agents {
            guard let re = a.region, world.isAlive(re), let region = world.get(NavigationRegion.self, for: re),
                  let me = region.tilemap, world.isAlive(me), let map = world.get(Tilemap.self, for: me),
                  let g = world.get(GlobalTransform.self, for: e) else { continue }
            if grids[re] == nil, let tiles = TilemapGrid(csv: map.data), tiles.width > 0 {
                let blocked = Set(region.blockedTiles.split { $0 == "," || $0 == " " }.compactMap { Int($0) })
                let grid = tiles.navigation(emptyBlocks: region.emptyBlocks) { blocked.contains($0.tile) }
                grid.diagonalMode = region.allowDiagonals ? .onlyIfNoObstacles : .never
                grid.topology = switch map.shape { case .hexagonalPointy: .hexOddRow; case .hexagonalFlat: .hexOddColumn; default: .square }
                grids[re] = (grid, world.get(GlobalTransform.self, for: me)?.matrix ?? .identity, map.tileSize, map.shape)
            }
            if let entry = grids[re], !obstaclesApplied.contains(re) {   // obstáculos e atalhos valem uma vez por região e passo
                obstaclesApplied.insert(re)
                world.forEach(NavigationObstacle.self) { oe, o in
                    guard o.enabled, let og = world.get(GlobalTransform.self, for: oe)?.matrix.origin else { return }
                    let c = TilemapGeometry.cell(at: entry.toWorld.affineInverse.xform(og), shape: entry.shape, tileSize: entry.tileSize)
                    let reach = Int((o.radius / min(entry.tileSize.x, entry.tileSize.y)).rounded(.up)) + 1
                    for dy in -reach...reach {
                        for dx in -reach...reach {
                            let cell = AStarGrid.Cell(c.x + dx, c.y + dy)
                            let center = entry.toWorld.xform(TilemapGeometry.center(x: cell.x, y: cell.y, shape: entry.shape, tileSize: entry.tileSize))
                            if (center - og).length < o.radius { entry.grid.setSolid(cell) }
                        }
                    }
                }
                world.forEach(NavigationLink.self) { le, l in
                    guard l.region == re, let lg = world.get(GlobalTransform.self, for: le)?.matrix else { return }
                    func cell(_ p: SIMD2<Float>) -> AStarGrid.Cell {
                        let c = TilemapGeometry.cell(at: entry.toWorld.affineInverse.xform(lg.xform(p)), shape: entry.shape, tileSize: entry.tileSize)
                        return .init(c.x, c.y)
                    }
                    entry.grid.addLink(from: cell(l.start), to: cell(l.end), bidirectional: l.bidirectional)
                }
            }
            guard let entry = grids[re] else { a.finished = true; a.reachable = false; world.insert(a, to: e); continue }
            let inv = entry.toWorld.affineInverse
            func cell(_ p: SIMD2<Float>) -> AStarGrid.Cell {
                let c = TilemapGeometry.cell(at: inv.xform(p), shape: entry.shape, tileSize: entry.tileSize)
                return .init(c.x, c.y)
            }
            func center(_ c: AStarGrid.Cell) -> SIMD2<Float> {
                entry.toWorld.xform(TilemapGeometry.center(x: c.x, y: c.y, shape: entry.shape, tileSize: entry.tileSize))
            }
            let pos = g.matrix.origin
            let path = entry.grid.path(from: cell(pos), to: cell(a.target))
            a.reachable = !path.isEmpty
            let arrived = (pos - a.target).length <= max(a.targetDistance, 0.001)
            if path.isEmpty || arrived {
                a.finished = true
                a.nextPosition = pos
            } else {
                a.finished = false
                a.nextPosition = path.count > 1 ? (path.count == 2 && cell(a.target) == path[1] ? a.target : center(path[1])) : a.target
                if a.speed > 0, var t = world.get(Transform.self, for: e) {
                    let delta = a.nextPosition - pos
                    let dist = delta.length
                    let step = min(dist, a.speed * Float(dt))
                    if dist > 0 {
                        let parent = world.parent(of: e).flatMap { world.get(GlobalTransform.self, for: $0)?.matrix } ?? .identity
                        t.position = parent.affineInverse.xform(pos + delta / dist * step)
                        world.insert(t, to: e)
                    }
                }
            }
            world.insert(a, to: e)
        }
    }
}
