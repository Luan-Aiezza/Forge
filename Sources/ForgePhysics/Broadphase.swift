// Copyright © 2026 Luan Aiezza.

import Foundation

/// Árvore de AABBs (broadphase). Folhas guardam um `payload` (objeto e índice da forma); as caixas das folhas são **gordas**
/// (com folga), então um objeto só é reinserido quando sai da caixa. Inserção por menor crescimento de área; a árvore é
/// reconstruída de cima para baixo (divisão pela mediana do eixo mais longo) quando acumula mutações.
struct AABBTree {
    struct Node {
        var box: Rect2
        var parent = -1, left = -1, right = -1
        /// `>= 0` nas folhas.
        var payload = -1
        var isLeaf: Bool { payload >= 0 }
    }

    private(set) var nodes: [Node] = []
    private var free: [Int] = []
    private(set) var root = -1
    private var mutations = 0
    private(set) var leafCount = 0

    private static func union(_ a: Rect2, _ b: Rect2) -> Rect2 { a.merge(b) }
    private static func area(_ r: Rect2) -> Float { r.size.x * r.size.y }
    static func contains(_ outer: Rect2, _ inner: Rect2) -> Bool {
        inner.position.x >= outer.position.x && inner.position.y >= outer.position.y
            && inner.position.x + inner.size.x <= outer.position.x + outer.size.x && inner.position.y + inner.size.y <= outer.position.y + outer.size.y
    }

    private mutating func allocate(_ box: Rect2, payload: Int = -1) -> Int {
        let n = Node(box: box, payload: payload)
        if let i = free.popLast() { nodes[i] = n; return i }
        nodes.append(n)
        return nodes.count - 1
    }

    /// Cria uma folha e devolve o índice do nó (estável até `remove`).
    mutating func insert(_ box: Rect2, payload: Int) -> Int {
        let leaf = allocate(box, payload: payload)
        leafCount += 1
        attach(leaf)
        return leaf
    }

    mutating func remove(_ leaf: Int) {
        detach(leaf)
        nodes[leaf].payload = -1
        free.append(leaf)
        leafCount -= 1
        maybeRebuild()
    }

    /// Troca a caixa de uma folha (o índice do nó não muda).
    mutating func move(_ leaf: Int, to box: Rect2) {
        detach(leaf)
        nodes[leaf].box = box
        attach(leaf)
        maybeRebuild()
    }

    private mutating func attach(_ leaf: Int) {
        mutations += 1
        guard root >= 0 else { root = leaf; nodes[leaf].parent = -1; return }
        var cur = root
        while !nodes[cur].isLeaf {
            let l = nodes[cur].left, r = nodes[cur].right
            let growL = Self.area(Self.union(nodes[l].box, nodes[leaf].box)) - Self.area(nodes[l].box)
            let growR = Self.area(Self.union(nodes[r].box, nodes[leaf].box)) - Self.area(nodes[r].box)
            cur = growL <= growR ? l : r
        }
        let oldParent = nodes[cur].parent
        let p = allocate(Self.union(nodes[cur].box, nodes[leaf].box))
        nodes[p].parent = oldParent; nodes[p].left = cur; nodes[p].right = leaf
        nodes[cur].parent = p; nodes[leaf].parent = p
        if oldParent < 0 { root = p } else if nodes[oldParent].left == cur { nodes[oldParent].left = p } else { nodes[oldParent].right = p }
        refit(from: oldParent)
    }

    private mutating func detach(_ leaf: Int) {
        mutations += 1
        if leaf == root { root = -1; return }
        let p = nodes[leaf].parent
        let s = nodes[p].left == leaf ? nodes[p].right : nodes[p].left
        let g = nodes[p].parent
        nodes[s].parent = g
        if g < 0 { root = s } else if nodes[g].left == p { nodes[g].left = s } else { nodes[g].right = s }
        free.append(p)
        refit(from: g)
        nodes[leaf].parent = -1
    }

    private mutating func refit(from start: Int) {
        var n = start
        while n >= 0 {
            nodes[n].box = Self.union(nodes[nodes[n].left].box, nodes[nodes[n].right].box)
            n = nodes[n].parent
        }
    }

    private mutating func maybeRebuild() {
        if mutations > max(256, leafCount * 2) { rebuild() }
    }

    /// Reconstrói a estrutura mantendo os índices das folhas.
    mutating func rebuild() {
        mutations = 0
        var leaves: [Int] = []
        var internalNodes: [Int] = []
        var stack = root >= 0 ? [root] : []
        while let n = stack.popLast() {
            if nodes[n].isLeaf { leaves.append(n) } else { internalNodes.append(n); stack.append(nodes[n].left); stack.append(nodes[n].right) }
        }
        free.append(contentsOf: internalNodes)
        root = leaves.isEmpty ? -1 : build(&leaves, 0, leaves.count, parent: -1)
    }

    private mutating func build(_ ids: inout [Int], _ lo: Int, _ hi: Int, parent: Int) -> Int {
        if hi - lo == 1 { nodes[ids[lo]].parent = parent; return ids[lo] }
        var box = nodes[ids[lo]].box
        for i in (lo + 1)..<hi { box = Self.union(box, nodes[ids[i]].box) }
        let axisX = box.size.x >= box.size.y
        ids[lo..<hi].sort { a, b in
            let ca = axisX ? nodes[a].box.position.x + nodes[a].box.size.x / 2 : nodes[a].box.position.y + nodes[a].box.size.y / 2
            let cb = axisX ? nodes[b].box.position.x + nodes[b].box.size.x / 2 : nodes[b].box.position.y + nodes[b].box.size.y / 2
            return ca < cb
        }
        let p = allocate(box)
        nodes[p].parent = parent
        let mid = (lo + hi) / 2
        nodes[p].left = build(&ids, lo, mid, parent: p)
        nodes[p].right = build(&ids, mid, hi, parent: p)
        return p
    }

    /// Chama `visit` com o payload de cada folha cuja caixa gorda toca `box`.
    func query(_ box: Rect2, _ visit: (Int) -> Void) {
        guard root >= 0 else { return }
        var stack = [root]
        while let n = stack.popLast() {
            guard nodes[n].box.intersects(box) else { continue }
            if nodes[n].isLeaf { visit(nodes[n].payload) } else { stack.append(nodes[n].left); stack.append(nodes[n].right) }
        }
    }
}

extension Space {
    static let broadphaseMargin: Float = 6
    static func leafKey(_ id: Int, _ shape: Int) -> Int { id << 16 | shape }

    /// Reinsere na árvore o que se mexeu desde a última consulta (só quando a forma saiu da caixa gorda).
    func syncBroadphase() {
        for id in moved {
            guard let o = byID[id] else { continue }
            let old = leafCounts[id] ?? 0
            if old != o.shapes.count {
                for i in 0..<old { if let n = leafNode[Self.leafKey(id, i)] { tree.remove(n); leafNode[Self.leafKey(id, i)] = nil; fat[Self.leafKey(id, i)] = nil } }
                for i in o.shapes.indices {
                    let box = o.shapeAABB(i).grow(Self.broadphaseMargin)
                    leafNode[Self.leafKey(id, i)] = tree.insert(box, payload: Self.leafKey(id, i))
                    fat[Self.leafKey(id, i)] = box
                }
                leafCounts[id] = o.shapes.count
                continue
            }
            for i in o.shapes.indices {
                let key = Self.leafKey(id, i), actual = o.shapeAABB(i)
                if let f = fat[key], !AABBTree.contains(f, actual), let n = leafNode[key] {
                    let box = actual.grow(Self.broadphaseMargin)
                    tree.move(n, to: box)
                    fat[key] = box
                }
            }
        }
        moved.removeAll(keepingCapacity: true)
    }

    func dropFromBroadphase(_ id: Int) {
        for i in 0..<(leafCounts[id] ?? 0) {
            let key = Self.leafKey(id, i)
            if let n = leafNode[key] { tree.remove(n) }
            leafNode[key] = nil; fat[key] = nil
        }
        leafCounts[id] = nil
        moved.remove(id)
    }

    /// (objeto, índice da forma) cuja caixa **real** toca `area`, na ordem estável (id, forma).
    func shapes(touching area: Rect2) -> [(object: CollisionObject, shape: Int)] {
        syncBroadphase()
        var out: [(CollisionObject, Int)] = []
        tree.query(area) { key in
            guard let o = byID[key >> 16] else { return }
            let i = key & 0xFFFF
            if i < o.shapes.count, o.shapeAABB(i).intersects(area) { out.append((o, i)) }
        }
        out.sort { ($0.0.id, $0.1) < ($1.0.id, $1.1) }
        return out
    }
}
