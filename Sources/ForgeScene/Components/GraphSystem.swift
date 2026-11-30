// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

public enum GraphSystem {
    static let portRadius: Float = 8

    /// The `graphNode` children of a graph, in order.
    public static func nodes(of graph: Entity, in world: inout World) -> [Entity] {
        world.children(of: graph).filter { world.get(GraphNode.self, for: $0) != nil }
    }

    /// Dragging nodes by their title and wiring output ports to input ports. Call every step after `TransformSystem.propagate`.
    public static func update(_ world: inout World, pointer: UIPointer?) {
        var graphs: [(Entity, GraphEdit)] = []
        world.forEach(GraphEdit.self) { e, g in graphs.append((e, g)) }
        for (e, var g) in graphs {
            g.changed = false
            if UISystem.isHidden(e, world) { continue }
            let children = nodes(of: e, in: &world)
            if let p = pointer, let gt = world.get(GlobalTransform.self, for: e) {
                let local = gt.matrix.affineInverse.xform(UISystem.isInCanvas(e, world) ? p.canvas : p.world)
                if p.justPressed, abs(local.x) <= g.size.x / 2, abs(local.y) <= g.size.y / 2 {
                    g.dragNode = -1; g.linkFrom = ""
                    // topmost node first (later children draw on top)
                    for (i, n) in children.enumerated().reversed() {
                        guard let node = world.get(GraphNode.self, for: n), let t = world.get(Transform.self, for: n) else { continue }
                        let rel = local - t.position
                        if node.outputs > 0, let port = (0..<node.outputs).first(where: { (rel - node.port($0, output: true)).length <= portRadius }) {
                            g.linkFrom = "\(i):\(port)"; g.linkEnd = local; break
                        }
                        if abs(rel.x) <= node.size.x / 2, rel.y >= -node.size.y / 2, rel.y <= -node.size.y / 2 + node.titleHeight {
                            g.dragNode = i; g.dragGrab = local - t.position; break
                        }
                        if abs(rel.x) <= node.size.x / 2, abs(rel.y) <= node.size.y / 2 { break }   // clicks on a body only block what is behind
                    }
                }
                if p.down {
                    if g.dragNode >= 0, g.dragNode < children.count, var t = world.get(Transform.self, for: children[g.dragNode]) {
                        t.position = local - g.dragGrab
                        world.insert(t, to: children[g.dragNode])
                    }
                    if !g.linkFrom.isEmpty { g.linkEnd = local }
                } else {
                    if !g.linkFrom.isEmpty { connect(&g, to: local, children: children, world: &world) }
                    g.dragNode = -1; g.linkFrom = ""
                }
            }
            if g != world.get(GraphEdit.self, for: e) { world.insert(g, to: e) }
        }
    }

    private static func connect(_ g: inout GraphEdit, to point: SIMD2<Float>, children: [Entity], world: inout World) {
        let from = g.linkFrom.split(separator: ":").compactMap { Int($0) }
        guard from.count == 2 else { return }
        for (i, n) in children.enumerated() where i != from[0] {
            guard let node = world.get(GraphNode.self, for: n), let t = world.get(Transform.self, for: n), node.inputs > 0 else { continue }
            guard let port = (0..<node.inputs).first(where: { (point - t.position - node.port($0, output: false)).length <= portRadius }) else { continue }
            let line = "\(from[0]):\(from[1])>\(i):\(port)"
            if !g.connections.split(separator: "\n").contains(Substring(line)) {
                g.connections += (g.connections.isEmpty || g.connections.hasSuffix("\n") ? "" : "\n") + line
                g.changed = true
            }
            return
        }
    }
}
