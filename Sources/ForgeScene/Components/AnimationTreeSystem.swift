// Copyright © 2026 Luan Aiezza.

import ForgeCore

public enum AnimationTreeSystem {
    struct Machine {
        var animation: [String: String] = [:]
        var edges: [String: [(to: String, auto: Bool)]] = [:]
        init(_ tree: AnimationTree) {
            for line in tree.states.split(separator: "\n") {
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, !parts[0].isEmpty { animation[parts[0]] = parts[1] }
            }
            for line in tree.transitions.split(separator: "\n") {
                var text = line.trimmingCharacters(in: .whitespaces)
                var auto = false
                if text.hasSuffix(":auto") { auto = true; text = String(text.dropLast(5)) }
                let parts = text.split(separator: ">").map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2 { edges[parts[0], default: []].append((parts[1], auto)) }
            }
        }

        /// Primeiro passo de um caminho mais curto (busca em largura) de `from` até `to`; `nil` se não há caminho.
        func nextStep(from: String, to: String) -> String? {
            if from == to { return to }
            var queue = [(from, nil as String?)], seen: Set<String> = [from], i = 0
            while i < queue.count {
                let (state, first) = queue[i]; i += 1
                for e in edges[state] ?? [] where !seen.contains(e.to) {
                    let f = first ?? e.to
                    if e.to == to { return f }
                    seen.insert(e.to); queue.append((e.to, f))
                }
            }
            return nil
        }
    }

    /// Aplica `travel` e as transições `:auto`; troca a animação do `animationPlayer` apontado (reinicia em 0 e toca).
    /// Chamar antes do `AnimationPlayerSystem`.
    public static func update(_ world: inout World) {
        var trees: [(Entity, AnimationTree)] = []
        world.forEach(AnimationTree.self) { e, t in trees.append((e, t)) }
        for (e, var t) in trees {
            let before = t
            t.changed = false
            let machine = Machine(t)
            func enter(_ state: String) {
                guard let anim = machine.animation[state], let pe = t.player, world.isAlive(pe), var p = world.get(AnimationPlayer.self, for: pe) else { return }
                p.animation = anim; p.time = 0; p.playing = true; p.finished = false
                world.insert(p, to: pe)
            }
            if t.current.isEmpty, let first = t.states.split(separator: "\n").first?.split(separator: "=").first {   // estado inicial
                t.current = first.trimmingCharacters(in: .whitespaces); enter(t.current); t.changed = true
            }
            if !t.travel.isEmpty {
                if t.travel == t.current { t.travel = "" } else if machine.animation[t.travel] != nil {
                    // sem transições declaradas, qualquer estado pode ser pedido; com elas, só por um caminho
                    let step = machine.edges.isEmpty ? t.travel : machine.nextStep(from: t.current, to: t.travel)
                    if let step { t.current = step; enter(step); t.changed = true; if step == t.travel { t.travel = "" } } else { t.travel = "" }
                } else { t.travel = "" }
            }
            if let pe = t.player, let p = world.get(AnimationPlayer.self, for: pe), p.finished,
               let auto = machine.edges[t.current]?.first(where: { $0.auto }) {
                t.current = auto.to; enter(auto.to); t.changed = true
            }
            if t != before { world.insert(t, to: e) }
        }
    }
}
