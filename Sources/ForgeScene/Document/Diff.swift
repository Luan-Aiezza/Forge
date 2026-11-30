// Copyright © 2026 Luan Aiezza.

import ForgeJSON

extension SceneFile {
    /// Commands that turn `a` into `b` (used to reload after an external change). Applying
    /// `diff(a, b)` to `a` yields exactly `b`. Entities with different IDs become `destroy` + `spawn`.
    public static func diff(from a: SceneFile, to b: SceneFile) -> [EditCommand] {
        var s = a
        var out: [EditCommand] = []
        func run(_ c: EditCommand) { if (try? c.apply(to: &s)) != nil { out.append(c) } }

        if SceneHeader(a) != SceneHeader(b) { run(.setHeader(SceneHeader(b))) }

        // 1. New entities (appended; the right position is fixed in step 3)
        for r in b.entities where !s.contains(r.id) {
            var rec = r
            let hold = rec.parent
            rec.parent = (hold.flatMap { s.contains($0) ? $0 : nil })
            run(.spawn(rec, index: nil))
        }
        // 2. Contents of entities present in both
        for r in b.entities {
            guard let cur = s.entity(r.id) else { continue }
            if cur.name != r.name || cur.extra != r.extra { run(.setMeta(entity: r.id, name: r.name, extra: r.extra)) }
            if cur.components != r.components {
                let before = s
                var attempt = s
                var cmds: [EditCommand] = []
                let sameShape = cur.components.keys == r.components.keys
                if sameShape {
                    for (name, newData) in r.components.members {
                        guard case .object(let nf) = newData, case .object(let of)? = cur.components[name], of != nf else { continue }
                        for k in Set(of.keys).union(nf.keys).sorted() where of[k] != nf[k] {
                            cmds.append(.setField(entity: r.id, component: name, field: k, value: nf[k]))
                        }
                    }
                }
                var ok = sameShape
                if ok { ok = !cmds.contains { (try? $0.apply(to: &attempt)) == nil } }
                if ok, attempt.entity(r.id)?.components == r.components {
                    s = attempt; out += cmds
                } else {
                    s = before
                    run(.setComponents(entity: r.id, r.components))
                }
            }
        }
        // 3. Hierarchy and order: walk `b` in pre-order so that `s[i] == b[i]`
        for (i, r) in b.entities.enumerated() {
            if i < s.entities.count, s.entities[i].id == r.id, s.entities[i].parent == r.parent { continue }
            let sibs = b.children(of: r.parent)
            let prev = sibs.firstIndex(of: r.id).flatMap { $0 > 0 ? sibs[$0 - 1] : nil }
            run(.reparent(entity: r.id, parent: r.parent, after: prev))
        }
        // 4. Whatever remains in `s` that is not in `b` was removed (plus its leftovers)
        let keep = Set(b.entities.map(\.id))
        for e in s.entities where !keep.contains(e.id) && (e.parent == nil || keep.contains(e.parent!)) { run(.destroy(entity: e.id)) }
        return out
    }
}
