// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath
import ForgeScene
import Testing
@testable import ForgeRender

@Suite struct NavigationAndLightTests {
    private func scene(csv: String, agentAt: SIMD2<Float>, target: SIMD2<Float>, speed: Float = 0, blocked: String = "1") -> (World, Entity) {
        var w = World()
        let map = w.spawn()
        var tm = Tilemap(); tm.tileSize = SIMD2(10, 10); tm.data = csv
        w.insert(tm, to: map); w.insert(Transform(), to: map)
        let reg = w.spawn()
        var nr = NavigationRegion(); nr.tilemap = map; nr.blockedTiles = blocked; nr.allowDiagonals = false
        w.insert(nr, to: reg)
        let agent = w.spawn()
        var t = Transform(); t.position = agentAt
        w.insert(t, to: agent)
        var na = NavigationAgent(); na.region = reg; na.target = target; na.speed = speed
        w.insert(na, to: agent)
        TransformSystem.propagate(&w)
        return (w, agent)
    }

    @Test func goesAroundWall() {
        // 3x3: wall (id 1) in the middle of the center column, except at the bottom
        let csv = "0,1,0\n0,1,0\n0,0,0"
        var (w, a) = scene(csv: csv, agentAt: SIMD2(5, 5), target: SIMD2(25, 5))
        NavigationSystem.update(&w, dt: 0.1)
        let n = w.get(NavigationAgent.self, for: a)!
        #expect(n.reachable && !n.finished)
        #expect(n.nextPosition == SIMD2(5, 15))   // goes down, does not cross the wall
    }

    @Test func unreachableAndArrived() {
        var (w, a) = scene(csv: "0,1,0", agentAt: SIMD2(5, 5), target: SIMD2(25, 5))
        NavigationSystem.update(&w, dt: 0.1)
        #expect(w.get(NavigationAgent.self, for: a)!.reachable == false && w.get(NavigationAgent.self, for: a)!.finished)
        var (w2, b) = scene(csv: "0,0,0", agentAt: SIMD2(5, 5), target: SIMD2(6, 5))
        NavigationSystem.update(&w2, dt: 0.1)
        #expect(w2.get(NavigationAgent.self, for: b)!.finished)
    }

    @Test func movesWithSpeed() {
        var (w, a) = scene(csv: "0,0,0", agentAt: SIMD2(5, 5), target: SIMD2(25, 5), speed: 10)
        NavigationSystem.update(&w, dt: 0.5)
        #expect(w.get(Transform.self, for: a)!.position == SIMD2(10, 5))
    }

    @Test func worksOnIsometricAndHexMaps() {
        for shape in [TileShape.isometric, .hexagonalPointy, .hexagonalFlat] {
            var w = World()
            let map = w.spawn()
            var tm = Tilemap(); tm.tileSize = SIMD2(20, 10); tm.shape = shape; tm.data = "0,0,0,0\n0,1,1,0\n0,0,0,0\n0,0,0,0"
            w.insert(tm, to: map); w.insert(Transform(), to: map)
            let reg = w.spawn()
            var nr = NavigationRegion(); nr.tilemap = map; nr.blockedTiles = "1"
            w.insert(nr, to: reg)
            let start = TilemapGeometry.center(x: 0, y: 0, shape: shape, tileSize: tm.tileSize)
            let goal = TilemapGeometry.center(x: 3, y: 3, shape: shape, tileSize: tm.tileSize)
            let agent = w.spawn(Transform(position: start))
            var na = NavigationAgent(); na.region = reg; na.target = goal
            w.insert(na, to: agent)
            TransformSystem.propagate(&w)
            NavigationSystem.update(&w, dt: 0.1)
            let out = w.get(NavigationAgent.self, for: agent)!
            #expect(out.reachable && !out.finished && out.nextPosition != start, "\(shape)")
        }
    }

    @Test func glowFallsOffFromCenter() {
        let px = LightShape.glowPixels()
        let n = LightShape.size
        func alpha(_ x: Int, _ y: Int) -> UInt8 { px[(y * n + x) * 4 + 3] }
        #expect(alpha(n / 2, n / 2) > 200 && alpha(0, 0) == 0 && alpha(n / 2, 2) < alpha(n / 2, n / 2 - 8))
    }

    @Test func lightComponentsAreRegistered() {
        let r = ComponentRegistry.standard()
        for name in ["light", "canvasModulate", "navigationRegion", "navigationAgent"] { #expect(r.descriptor(named: name) != nil, "\(name)") }
    }
}

@Suite struct NavigationExtrasTests {
    private func world(csv: String, blocked: String = "1") -> (World, Entity) {
        var w = World()
        let map = w.spawn()
        var tm = Tilemap(); tm.tileSize = SIMD2(10, 10); tm.data = csv
        w.insert(tm, to: map); w.insert(Transform(), to: map)
        let reg = w.spawn()
        var nr = NavigationRegion(); nr.tilemap = map; nr.blockedTiles = blocked; nr.allowDiagonals = false
        w.insert(nr, to: reg)
        return (w, reg)
    }
    private func agent(_ w: inout World, region: Entity, from: SIMD2<Float>, to: SIMD2<Float>) -> Entity {
        let a = w.spawn(Transform(position: from))
        var na = NavigationAgent(); na.region = region; na.target = to
        w.insert(na, to: a)
        TransformSystem.propagate(&w)
        return a
    }

    @Test func linkConnectsRegionsSeparatedByAWall() throws {
        var (w, reg) = world(csv: "0,1,0\n0,1,0\n0,1,0")   // wall from end to end
        let a = agent(&w, region: reg, from: SIMD2(5, 5), to: SIMD2(25, 5))
        NavigationSystem.update(&w, dt: 0.1)
        #expect(w.get(NavigationAgent.self, for: a)?.reachable == false)
        var link = NavigationLink(); link.region = reg; link.start = SIMD2(0, 0); link.end = SIMD2(20, 0)
        _ = w.spawn(Transform(position: SIMD2(5, 5)), link)
        TransformSystem.propagate(&w)
        NavigationSystem.update(&w, dt: 0.1)
        let n = try #require(w.get(NavigationAgent.self, for: a))
        #expect(n.reachable && n.nextPosition == SIMD2(25, 5), "the shortcut leads straight to the other side")
    }

    @Test func obstaclesBlockTheCellsAroundThem() throws {
        var (w, reg) = world(csv: "0,0,0\n0,0,0\n0,0,0")
        let a = agent(&w, region: reg, from: SIMD2(5, 15), to: SIMD2(25, 15))
        var o = NavigationObstacle(); o.radius = 6
        let obstacle = w.spawn(Transform(position: SIMD2(15, 15)), o)   // blocks the center
        TransformSystem.propagate(&w)
        NavigationSystem.update(&w, dt: 0.1)
        let n = try #require(w.get(NavigationAgent.self, for: a))
        #expect(n.reachable && n.nextPosition != SIMD2(15, 15), "goes around the obstacle (next point \(n.nextPosition))")
        o.radius = 40   // covers everything
        w.insert(o, to: obstacle)
        NavigationSystem.update(&w, dt: 0.1)
        #expect(w.get(NavigationAgent.self, for: a)?.reachable == false)
    }
}
