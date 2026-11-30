// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgePhysics

// Usage: `PhysicsSpike scenarios <scenarios.json> <output.json>` and `PhysicsSpike compare <reference.json> <forge.json>`.
let args = CommandLine.arguments
func read(_ path: String) -> Data {
    guard let d = FileManager.default.contents(atPath: path) else { print("could not find \(path)"); exit(2) }
    return d
}

switch args.dropFirst().first {
case "scenarios" where args.count >= 4:
    do {
        let results = try ScenarioRunner.run(root: try ScenarioRunner.load(read(args[2])))
        try ScenarioRunner.json(results).write(to: URL(fileURLWithPath: args[3]))
        print("\(results.count) scenarios written to \(args[3])")
    } catch { print("error: \(error)"); exit(1) }
case "compare" where args.count >= 4:
    do {
        let rows = try ScenarioRunner.compare(read(args[2]), read(args[3]))
        print("scenario".padding(toLength: 44, withPad: " ", startingAt: 0) + "frames  pos error (px)  vel error (px/s)  1st diverging flag")
        for r in rows {
            print(r.scenario.padding(toLength: 44, withPad: " ", startingAt: 0)
                  + String(format: "%6d  %13.4f  %15.3f  %@", r.frames, r.maxPositionError, r.maxVelocityError, r.firstFlagMismatch.map(String.init) ?? "-"))
        }
    } catch { print("error: \(error)"); exit(1) }
case "bench":
    func time(_ block: () -> Void) -> Double {
        var best = Double.infinity
        for _ in 0..<3 { let t = DispatchTime.now().uptimeNanoseconds; block(); best = min(best, Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6) }
        return best
    }
    let dt: Float = 1.0 / 60
    for obstacles in [10, 100, 1000, 5000] {
        let space = Space()
        space.addBody(.static, at: Vec2(0, 100), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(1e6, 20)))])
        for i in 0..<obstacles { space.addBody(.static, at: Vec2(Float(i) * 50 + 5000, 0), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(10, 10)))]) }
        let p = CharacterBody(space: space, at: Vec2(0, 59.95), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(10, 20)))])
        let frames = 600
        let ms = time { for _ in 0..<frames { p.velocity.x = 200; p.velocity.y += 980 * dt; p.moveAndSlide(delta: dt); p.position.x = fmodf(p.position.x, 1000) } }
        print(String(format: "moveAndSlide with %5d static bodies: %.1f µs per call", obstacles + 1, ms / Double(frames) * 1000))
    }
    for count in [20, 100, 300] {
        let space = Space()
        space.addBody(.static, at: Vec2(0, 100), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(1e5, 20)))])
        let rows = Int(Double(count).squareRoot().rounded(.up))
        var made = 0
        for r in 0..<rows { for c in 0..<(rows - r) where made < count {
            let b = space.addBody(.rigid, at: Vec2(Float(c) * 41 + Float(r) * 20.5, 60 - Float(r) * 41), shapes: [ShapeInstance(RectangleShape(halfExtents: Vec2(20, 20)))])
            b.mass = 1; made += 1
        } }
        for _ in 0..<60 { space.step(dt) }
        let ms = time { for _ in 0..<60 { space.step(dt) } }
        print(String(format: "pyramid of %3d boxes: %.2f ms per step (60 steps)", made, ms / 60))
    }
default:
    print("usage: PhysicsSpike scenarios <scenarios.json> <output.json> | PhysicsSpike compare <reference.json> <forge.json>")
}
