// Copyright © 2026 Luan Aiezza.

import Foundation
import Testing
@testable import ForgePhysics

@Suite struct BroadphaseTests {
    private struct RNG { var s: UInt64; mutating func f(_ lo: Float, _ hi: Float) -> Float { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return lo + Float(s % 100_001) / 100_000 * (hi - lo) } }

    private func brute(_ space: Space, _ area: Rect2) -> [[Int]] {
        var out: [[Int]] = []
        for o in space.objects { for i in o.shapes.indices where o.shapeAABB(i).intersects(area) { out.append([o.id, i]) } }
        return out.sorted { $0.lexicographicallyPrecedes($1) }
    }

    @Test func treeQueriesMatchBruteForceThroughMovesAddsAndRemovals() {
        var rng = RNG(s: 77)
        let space = Space()
        var bodies: [CollisionObject] = []
        for _ in 0..<400 {
            let shapes = (0..<(1 + Int(rng.f(0, 2.99)))).map { _ in
                ShapeInstance(RectangleShape(halfExtents: Vec2(rng.f(2, 12), rng.f(2, 12))), transform: Transform2D(origin: Vec2(rng.f(-10, 10), rng.f(-10, 10))))
            }
            bodies.append(space.addBody(.rigid, at: Vec2(rng.f(-500, 500), rng.f(-500, 500)), shapes: shapes))
        }
        for round in 0..<60 {
            var gen = SeededGenerator(state: UInt64(round + 1))
            for b in bodies.shuffled(using: &gen).prefix(80) { b.transform.origin += Vec2(rng.f(-40, 40), rng.f(-40, 40)) }
            if round % 7 == 0, let victim = bodies.popLast() { space.removeBody(victim) }
            if round % 5 == 0 { bodies.append(space.addBody(.static, at: Vec2(rng.f(-500, 500), rng.f(-500, 500)), shapes: [ShapeInstance(CircleShape(radius: 8))])) }
            if round % 11 == 0, let b = bodies.first { b.shapes.append(ShapeInstance(CircleShape(radius: 5))) }   // changes the shape count
            let area = Rect2(position: Vec2(rng.f(-600, 400), rng.f(-600, 400)), size: Vec2(rng.f(10, 300), rng.f(10, 300)))
            let got = space.shapes(touching: area).map { [$0.object.id, $0.shape] }
            #expect(got == brute(space, area), "round \(round)")
        }
    }

    @Test func rebuildKeepsEveryLeafFindable() {
        var tree = AABBTree()
        var nodes: [Int: Int] = [:]
        for i in 0..<300 { nodes[i] = tree.insert(Rect2(position: Vec2(Float(i % 20) * 10, Float(i / 20) * 10), size: Vec2(8, 8)), payload: i) }
        for i in stride(from: 0, to: 300, by: 3) { tree.remove(nodes[i]!); nodes[i] = nil }
        tree.rebuild()
        var found: Set<Int> = []
        tree.query(Rect2(position: Vec2(-5, -5), size: Vec2(500, 500))) { found.insert($0) }
        #expect(found == Set(nodes.keys) && tree.leafCount == nodes.count)
        var some: Set<Int> = []
        tree.query(Rect2(position: Vec2(0, 0), size: Vec2(25, 25))) { some.insert($0) }
        #expect(some.isSubset(of: found) && some.count <= 12 && !some.isEmpty, "a small query does not return everything")
    }

    @Test func manyBodiesStayCheap() {
        let space = Space()
        for y in 0..<70 { for x in 0..<70 { space.addBody(.static, at: Vec2(Float(x) * 20, Float(y) * 20), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(8, 8)))]) } }   // 4,900 bodies
        let hero = CharacterBody(space: space, at: Vec2(10, -40), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(6, 8)))])
        hero.motionMode = .floating
        let t0 = ContinuousClock.now
        for i in 0..<200 {
            hero.velocity = Vec2(60, 40 + Float(i % 3))
            hero.moveAndSlide(delta: 1.0 / 60)
        }
        let perCall = Double((ContinuousClock.now - t0) / .microseconds(1)) / 200
        print("BVH: slide movement with 4,900 bodies = \(perCall) µs per call (debug)")
        #expect(perCall < 3000, "the linear search took ≈ 1.6 ms in release before the BVH; in debug the tree must stay well below 3 ms")
        #expect(space.objects.count == 4901)
    }
}

struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state }
}
