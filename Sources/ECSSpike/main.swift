// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore

// Spike: custo do ECS por quadro. Uso: ECSSpike [entidades=100000] [quadros=200]
struct Position: Component { var x: Float; var y: Float }
struct Velocity: Component { var dx: Float; var dy: Float }
struct Tag: Component { var id: Int32 }

let n = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) ?? 100_000 : 100_000
let frames = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2]) ?? 200 : 200

func ms(_ body: () -> Void) -> Double {
    let t = DispatchTime.now().uptimeNanoseconds
    body()
    return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6
}

var world = World()
var entities: [Entity] = []
let spawnMs = ms {
    for i in 0..<n {
        entities.append(world.spawn(Position(x: Float(i), y: 0), Velocity(dx: 1, dy: 0.5), Tag(id: Int32(i))))
    }
}

var updateTimes: [Double] = [], readTimes: [Double] = [], snapTimes: [Double] = []
for _ in 0..<frames {
    updateTimes.append(ms {
        world.update(Position.self, Velocity.self) { _, p, v in p.x += v.dx * 0.016; p.y += v.dy * 0.016 }
    })
    var sum: Float = 0
    readTimes.append(ms { world.forEach(Position.self) { _, p in sum += p.x } })
    // Snapshot + 1ª escrita: paga a cópia (COW) de um storage.
    snapTimes.append(ms {
        let snap = world
        world.update(Position.self) { _, p in p.x += 0 }
        _ = snap.entityCount
    })
}

var destroyed = 0
let destroyMs = ms { for e in entities.prefix(n / 2) { world.destroy(e); destroyed += 1 } }
let singleMs = ms { for i in 0..<1000 { _ = world.get(Position.self, for: entities[n / 2 + i]) } }

func avg(_ a: [Double]) -> String { String(format: "%.3f ms", a.dropFirst(10).reduce(0, +) / Double(a.count - 10)) }
print("\(n) entidades (Position+Velocity+Tag), \(frames) quadros")
print(String(format: "spawn com 3 componentes: %.1f ms (%.0f ns/entidade)", spawnMs, spawnMs * 1e6 / Double(n)))
print("update(Position, Velocity): \(avg(updateTimes))")
print("forEach(Position) leitura:   \(avg(readTimes))")
print("snapshot + 1ª escrita (COW): \(avg(snapTimes))")
print(String(format: "destroy de %d entidades: %.1f ms (%.0f ns/entidade, 3 storages)", destroyed, destroyMs, destroyMs * 1e6 / Double(destroyed)))
print(String(format: "get ×1000: %.3f ms", singleMs))
