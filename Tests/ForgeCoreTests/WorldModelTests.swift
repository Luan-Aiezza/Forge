// Copyright © 2026 Luan Aiezza.

import Testing
@testable import ForgeCore

/// Modelo de referência: um dicionário simples que o `World` deve imitar.
private struct ModelEntity: Equatable {
    var position: Position?
    var velocity: Velocity?
    var health: Health?
}

private struct ModelWorld {
    var entities: [Entity: ModelEntity] = [:]
    var dead: [Entity] = []
}

@Suite struct ReferenceModel {
    private func check(_ world: World, _ model: ModelWorld, seed: UInt64, step: Int) {
        let ctx = "seed \(seed), op \(step)"
        #expect(world.entityCount == model.entities.count, "\(ctx): entityCount")
        var posCount = 0, velCount = 0, hpCount = 0
        for (entity, expected) in model.entities {
            #expect(world.isAlive(entity), "\(ctx): isAlive")
            #expect(world.get(Position.self, for: entity) == expected.position, "\(ctx): Position")
            #expect(world.get(Velocity.self, for: entity) == expected.velocity, "\(ctx): Velocity")
            #expect(world.get(Health.self, for: entity) == expected.health, "\(ctx): Health")
            if expected.position != nil { posCount += 1 }
            if expected.velocity != nil { velCount += 1 }
            if expected.health != nil { hpCount += 1 }
        }
        #expect(world.count(of: Position.self) == posCount, "\(ctx): count Position")
        #expect(world.count(of: Velocity.self) == velCount, "\(ctx): count Velocity")
        #expect(world.count(of: Health.self) == hpCount, "\(ctx): count Health")
        for entity in model.dead {
            #expect(!world.isAlive(entity), "\(ctx): dead handle")
            #expect(world.get(Position.self, for: entity) == nil, "\(ctx): dead handle component")
        }
        // A consulta com dois componentes visita exatamente a interseção.
        var visited = Set<Entity>()
        world.forEach(Position.self, Velocity.self) { e, _, _ in visited.insert(e) }
        let expected = Set(model.entities.filter { $0.value.position != nil && $0.value.velocity != nil }.keys)
        #expect(visited == expected, "\(ctx): forEach(Position, Velocity)")
    }

    @Test(arguments: Array(1...40))
    func randomOperationsMatchTheModel(seed: Int) {
        var rng = SplitMix64(seed: UInt64(seed))
        var world = World()
        var model = ModelWorld()
        var snapshots: [(World, ModelWorld)] = []

        for step in 0..<1500 {
            let alive = Array(model.entities.keys)
            switch Int.random(in: 0..<100, using: &rng) {
            case 0..<22:   // spawn com componentes aleatórios
                var m = ModelEntity()
                let x = Float.random(in: -100...100, using: &rng)
                let e = world.spawn()
                if Bool.random(using: &rng) { m.position = Position(x: x, y: x * 2); world.insert(m.position!, to: e) }
                if Bool.random(using: &rng) { m.velocity = Velocity(dx: x, dy: -x); world.insert(m.velocity!, to: e) }
                if Bool.random(using: &rng) { m.health = Health(hp: Int(x)); world.insert(m.health!, to: e) }
                model.entities[e] = m
                model.dead.removeAll { $0 == e }
            case 22..<34:  // destroy
                guard let e = alive.randomElement(using: &rng) else { break }
                let destroyed = world.destroy(e)
                #expect(destroyed)
                model.entities[e] = nil
                model.dead.append(e)
            case 34..<38:  // destroy de handle morto: no-op
                if let e = model.dead.randomElement(using: &rng) {
                    let destroyedAgain = world.destroy(e)
                    #expect(!destroyedAgain)
                }
            case 38..<62:  // insert/replace
                guard let e = alive.randomElement(using: &rng) else { break }
                let v = Float.random(in: -50...50, using: &rng)
                switch Int.random(in: 0..<3, using: &rng) {
                case 0:
                    world.insert(Position(x: v, y: v), to: e)
                    model.entities[e]!.position = Position(x: v, y: v)
                case 1:
                    world.insert(Velocity(dx: v, dy: v), to: e)
                    model.entities[e]!.velocity = Velocity(dx: v, dy: v)
                default:
                    world.insert(Health(hp: Int(v)), to: e)
                    model.entities[e]!.health = Health(hp: Int(v))
                }
            case 62..<80:  // remove
                guard let e = alive.randomElement(using: &rng) else { break }
                switch Int.random(in: 0..<3, using: &rng) {
                case 0:
                    let removed = world.remove(Position.self, from: e)
                    #expect(removed == (model.entities[e]!.position != nil))
                    model.entities[e]!.position = nil
                case 1:
                    let removed = world.remove(Velocity.self, from: e)
                    #expect(removed == (model.entities[e]!.velocity != nil))
                    model.entities[e]!.velocity = nil
                default:
                    let removed = world.remove(Health.self, from: e)
                    #expect(removed == (model.entities[e]!.health != nil))
                    model.entities[e]!.health = nil
                }
            case 80..<90:  // update em massa
                world.update(Position.self, Velocity.self) { _, p, v in p.x += v.dx }
                for e in alive {
                    if var m = model.entities[e], let p = m.position, let v = m.velocity {
                        m.position = Position(x: p.x + v.dx, y: p.y)
                        model.entities[e] = m
                    }
                }
            default:       // snapshot (guardado para conferir o isolamento no fim)
                if snapshots.count < 5 { snapshots.append((world, model)) }
            }
            if step % 50 == 0 { check(world, model, seed: UInt64(seed), step: step) }
        }
        check(world, model, seed: UInt64(seed), step: 1500)
        // Cada snapshot guardado continua igual ao modelo da hora em que foi tirado.
        for (snap, snapModel) in snapshots { check(snap, snapModel, seed: UInt64(seed), step: -1) }
    }

    // MARK: - Hierarquia contra um modelo

    private struct ModelTree {
        var parent: [Entity: Entity?] = [:]
        var order: [Entity?: [Entity]] = [nil: []]

        func preOrder() -> [Entity] {
            var out: [Entity] = []
            func visit(_ e: Entity) { out.append(e); for c in order[e] ?? [] { visit(c) } }
            for r in order[nil] ?? [] { visit(r) }
            return out
        }
        func isAncestor(_ a: Entity, of b: Entity) -> Bool {
            var cur = parent[b] ?? nil
            while let p = cur { if p == a { return true }; cur = parent[p] ?? nil }
            return false
        }
        mutating func detach(_ e: Entity) {
            let p = parent[e] ?? nil
            order[p]?.removeAll { $0 == e }
        }
        mutating func attach(_ e: Entity, to p: Entity?, at index: Int?) {
            var list = order[p] ?? []
            list.removeAll { $0 == e }
            let i = min(max(index ?? list.count, 0), list.count)
            list.insert(e, at: i)
            order[p] = list
            parent[e] = .some(p)
        }
        mutating func destroySubtree(_ e: Entity) -> [Entity] {
            var gone: [Entity] = []
            func collect(_ x: Entity) { for c in order[x] ?? [] { collect(c) }; gone.append(x) }
            collect(e)
            detach(e)
            for x in gone { parent[x] = nil; order[x] = nil }
            return gone
        }
    }

    @Test(arguments: Array(1...30))
    func randomHierarchyOperationsMatchTheModel(seed: Int) {
        var rng = SplitMix64(seed: UInt64(seed) &* 7919)
        var world = World()
        var model = ModelTree()
        var members: [Entity] = []

        for step in 0..<600 {
            switch Int.random(in: 0..<100, using: &rng) {
            case 0..<30:   // novo nó, sob um pai aleatório ou raiz
                let e = world.spawn()
                let parent = Bool.random(using: &rng) ? members.randomElement(using: &rng) : nil
                let index = Bool.random(using: &rng) ? Int.random(in: -1...5, using: &rng) : nil
                world.setParent(e, to: parent, at: index)
                model.attach(e, to: parent, at: index)
                members.append(e)
            case 30..<65:  // reparent / reordenar
                guard let e = members.randomElement(using: &rng) else { break }
                var newParent: Entity? = Bool.random(using: &rng) ? members.randomElement(using: &rng) : nil
                if let p = newParent, p == e || model.isAncestor(e, of: p) { newParent = nil }
                let index = Bool.random(using: &rng) ? Int.random(in: -1...6, using: &rng) : nil
                world.setParent(e, to: newParent, at: index)
                model.detach(e)
                model.attach(e, to: newParent, at: index)
            case 65..<85:  // destroy em cascata
                guard let e = members.randomElement(using: &rng) else { break }
                let gone = Set(model.destroySubtree(e))
                let destroyed = world.destroy(e)
                #expect(destroyed)
                members.removeAll { gone.contains($0) }
                for g in gone { #expect(!world.isAlive(g)) }
            case 85..<93:  // invalida o cache por fora de `setParent`: obriga a reconstruir a partir dos componentes
                if let e = members.randomElement(using: &rng), let order = world.get(ChildOrder.self, for: e) {
                    world.insert(order, to: e)
                }
                _ = world.treeOrder()
            default:       // ler: usa o cache entre as mutações
                _ = world.treeOrder()
            }
            if step % 20 == 0 || step == 599 {
                #expect(world.treeOrder() == model.preOrder(), "seed \(seed), op \(step): pré-ordem")
                for m in members {
                    #expect(world.children(of: m) == (model.order[m] ?? []), "seed \(seed), op \(step): filhos")
                    #expect(world.parent(of: m) == (model.parent[m] ?? nil), "seed \(seed), op \(step): pai")
                }
                #expect(world.children(of: nil) == (model.order[nil] ?? []), "seed \(seed), op \(step): raízes")
            }
        }
    }

    @Test func entityLimitIsTheInt32Range() {
        #expect(World.maxEntities == Int(Int32.max))
    }
}

private func total(_ world: World) -> Double {
    var sum = 0.0
    world.forEach(Position.self, Velocity.self) { _, p, v in sum += Double(p.x) + Double(v.dx) }
    return sum
}

@Suite struct Concurrency {
    /// Snapshots são lidos em outras threads enquanto a simulação continua escrevendo.
    /// Rodar com `swift test --sanitize=thread` para detectar corrida de dados.
    @Test func snapshotsAreStableWhileTheSimulationKeepsWriting() async {
        var world = World()
        var ids: [Entity] = []
        for i in 0..<5000 { ids.append(world.spawn(Position(x: Float(i), y: 0), Velocity(dx: 1, dy: 0))) }

        let allStable = await withTaskGroup(of: Bool.self, returning: Bool.self) { group in
            for round in 0..<12 {
                let snapshot = world                 // O(1)
                let expected = total(snapshot)
                group.addTask {
                    for _ in 0..<40 where total(snapshot) != expected { return false }
                    return true
                }
                // A simulação escreve em paralelo com as leituras: copy-on-write isola o snapshot.
                world.update(Position.self, Velocity.self) { _, p, v in p.x += v.dx * 2 }
                ids.append(world.spawn(Position(x: Float(round), y: 1), Velocity(dx: 3, dy: 0)))
                world.destroy(ids.removeFirst())
                world.insert(Health(hp: round), to: ids[round])
            }
            var ok = true
            for await stable in group { ok = ok && stable }
            return ok
        }
        #expect(allStable)
    }

    @Test func manyReadersOfTheSameSnapshotAgree() async {
        var world = World()
        for i in 0..<2000 { world.spawn(Position(x: Float(i), y: 0), Velocity(dx: 1, dy: 0)) }
        let snapshot = world
        let expected = total(snapshot)
        let results = await withTaskGroup(of: Double.self, returning: [Double].self) { group in
            for _ in 0..<16 { group.addTask { total(snapshot) } }
            var out: [Double] = []
            for await value in group { out.append(value) }
            return out
        }
        #expect(results.allSatisfy { $0 == expected })
        world.update(Position.self) { _, p in p.x = -1 }   // escrever depois não afeta os leitores
        #expect(total(snapshot) == expected)
    }
}
