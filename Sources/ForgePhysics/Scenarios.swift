// Copyright © 2026 Luan Aiezza.

import Foundation

/// One per-frame sample of a scenario: the format `godot_oracle.gd` also writes.
public struct FrameSample: Equatable {
    public var position: Vec2
    public var velocity: Vec2
    public var onFloor: Bool, onWall: Bool, onCeiling: Bool
    public var floorNormal: Vec2
}

public enum ScenarioError: Error { case invalid(String) }

/// Runs the scenarios in `Tests/ForgePhysicsTests/Oracle/scenarios.json` on Forge. Godot runs the same ones with `godot_oracle.gd`,
/// and the comparison (`PhysicsSpike compare`) measures the frame-by-frame difference.
public enum ScenarioRunner {
    public static func load(_ data: Data) throws -> [String: Any] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw ScenarioError.invalid("root") }
        return root
    }

    private static func vec(_ v: Any?) -> Vec2 {
        let a = (v as? [Any])?.compactMap { ($0 as? NSNumber)?.floatValue } ?? []
        return a.count == 2 ? Vec2(a[0], a[1]) : .zero
    }

    private static func shape(_ d: [String: Any]) throws -> Shape2D {
        switch d["type"] as? String {
        case "rect": return RectangleShape(halfExtents: vec(d["half"]))
        case "circle": return CircleShape(radius: (d["radius"] as? NSNumber)?.floatValue ?? 0)
        case "capsule":
            return CapsuleShape(radius: (d["radius"] as? NSNumber)?.floatValue ?? 0, height: (d["height"] as? NSNumber)?.floatValue ?? 0)
        default: throw ScenarioError.invalid("shape \(d["type"] ?? "?")")
        }
    }

    public static func run(root: [String: Any]) throws -> [String: [FrameSample]] {
        let ticks = (root["physics_ticks_per_second"] as? NSNumber)?.floatValue ?? 60
        let gravity = (root["gravity"] as? NSNumber)?.floatValue ?? 980
        let dt = 1 / ticks
        var out: [String: [FrameSample]] = [:]
        for case let scenario as [String: Any] in (root["scenarios"] as? [Any]) ?? [] {
            guard let name = scenario["name"] as? String, let frames = (scenario["frames"] as? NSNumber)?.intValue else { continue }
            let space = Space()
            var moving: [(CollisionObject, Vec2)] = []
            for case let b as [String: Any] in (scenario["bodies"] as? [Any]) ?? [] {
                var inst = ShapeInstance(try shape(b["shape"] as? [String: Any] ?? [:]))
                if (b["one_way"] as? Bool) == true {
                    inst.oneWay = true
                    inst.oneWayMargin = (b["one_way_margin"] as? NSNumber)?.floatValue ?? 1
                }
                let degrees = (b["rotation_degrees"] as? NSNumber)?.floatValue ?? 0
                let isMoving = (b["kind"] as? String) == "moving"
                let body = space.addBody(isMoving ? .kinematic : .static, at: vec(b["position"]), rotation: degrees * Float(Double.pi / 180), shapes: [inst])
                if isMoving {
                    let v = vec(b["velocity"])
                    body.linearVelocity = v
                    moving.append((body, v))
                }
            }
            let c = scenario["character"] as? [String: Any] ?? [:]
            let player = CharacterBody(space: space, at: vec(c["position"]), shapes: [ShapeInstance(try shape(c["shape"] as? [String: Any] ?? [:]))])
            if let p = c["params"] as? [String: Any] {
                if let v = p["floor_constant_speed"] as? Bool { player.floorConstantSpeed = v }
                if let v = p["floor_stop_on_slope"] as? Bool { player.floorStopOnSlope = v }
                if let v = p["floor_block_on_wall"] as? Bool { player.floorBlockOnWall = v }
                if let v = p["slide_on_ceiling"] as? Bool { player.slideOnCeiling = v }
                if let v = (p["floor_snap_length"] as? NSNumber)?.floatValue { player.floorSnapLength = v }
                if let v = (p["max_slides"] as? NSNumber)?.intValue { player.maxSlides = v }
            }
            let inputs = (scenario["inputs"] as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
            var vx: Float = 0
            var samples: [FrameSample] = []
            for frame in 0..<frames {
                for input in inputs where (input["frame"] as? NSNumber)?.intValue == frame {
                    if let v = (input["vx"] as? NSNumber)?.floatValue { vx = v }
                    if let j = (input["jump"] as? NSNumber)?.floatValue { player.velocity.y = j }
                }
                player.velocity.x = vx
                player.velocity.y += gravity * dt
                player.moveAndSlide(delta: dt)
                for (platform, v) in moving { platform.transform.origin += v * dt }
                samples.append(FrameSample(
                    position: player.position, velocity: player.velocity, onFloor: player.onFloor, onWall: player.onWall,
                    onCeiling: player.onCeiling, floorNormal: player.floorNormal))
            }
            out[name] = samples
        }
        return out
    }

    public static func json(_ results: [String: [FrameSample]]) -> Data {
        let obj = results.mapValues { samples in
            samples.map { s -> [String: Any] in
                ["position": [s.position.x, s.position.y], "velocity": [s.velocity.x, s.velocity.y],
                 "on_floor": s.onFloor, "on_wall": s.onWall, "on_ceiling": s.onCeiling,
                 "floor_normal": [s.floorNormal.x, s.floorNormal.y]]
            }
        }
        return (try? JSONSerialization.data(withJSONObject: ["frames": obj], options: [.sortedKeys, .prettyPrinted])) ?? Data()
    }

    public struct Comparison {
        public var scenario: String
        public var maxPositionError: Float
        public var maxVelocityError: Float
        public var firstFlagMismatch: Int?
        public var frames: Int
    }

    /// Compares two runs recorded by `json(_:)`: max position/velocity error and the first frame where
    /// `on_floor`/`on_wall`/`on_ceiling` differ.
    public static func compare(_ a: Data, _ b: Data) throws -> [Comparison] {
        func parse(_ d: Data) throws -> [String: [[String: Any]]] {
            guard let r = try JSONSerialization.jsonObject(with: d) as? [String: Any],
                  let f = r["frames"] as? [String: [[String: Any]]] else { throw ScenarioError.invalid("format") }
            return f
        }
        let fa = try parse(a), fb = try parse(b)
        var out: [Comparison] = []
        for name in fa.keys.sorted() {
            guard let x = fa[name], let y = fb[name] else { continue }
            var cmp = Comparison(scenario: name, maxPositionError: 0, maxVelocityError: 0, firstFlagMismatch: nil, frames: min(x.count, y.count))
            for i in 0..<cmp.frames {
                cmp.maxPositionError = max(cmp.maxPositionError, (vec(x[i]["position"]) - vec(y[i]["position"])).length)
                cmp.maxVelocityError = max(cmp.maxVelocityError, (vec(x[i]["velocity"]) - vec(y[i]["velocity"])).length)
                for key in ["on_floor", "on_wall", "on_ceiling"] where (x[i][key] as? Bool) != (y[i][key] as? Bool) {
                    if cmp.firstFlagMismatch == nil { cmp.firstFlagMismatch = i }
                }
            }
            out.append(cmp)
        }
        return out
    }
}
