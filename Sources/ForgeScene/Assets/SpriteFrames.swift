// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON

/// Recurso `spriteFrames`: quadros (recortes de uma imagem, com duração) e animações nomeadas.
/// Arquivo: `{"kind": "resource", "version": 1, "type": "spriteFrames", "data": {"image", "frames", "animations"}}`.
public struct SpriteFrames: Equatable, Sendable {
    public struct Frame: Equatable, Sendable {
        /// x, y, largura, altura em pixels da imagem.
        public var region: SIMD4<Float>
        public var duration: Float
        public init(region: SIMD4<Float>, duration: Float) { self.region = region; self.duration = duration }
    }
    public enum Direction: String, Sendable { case forward, reverse, pingpong }
    public struct Animation: Equatable, Sendable {
        public var from: Int, to: Int
        public var direction: Direction = .forward
        public var loop = true
        public init(from: Int, to: Int, direction: Direction = .forward, loop: Bool = true) { self.from = from; self.to = to; self.direction = direction; self.loop = loop }
    }

    public var image = ""
    public var frames: [Frame] = []
    public var animations: [(name: String, animation: Animation)] = []
    public init() {}

    public static func == (a: SpriteFrames, b: SpriteFrames) -> Bool {
        a.image == b.image && a.frames == b.frames && a.animations.count == b.animations.count
            && zip(a.animations, b.animations).allSatisfy { $0.name == $1.name && $0.animation == $1.animation }
    }

    public func animation(named n: String) -> Animation? { animations.first { $0.name == n }?.animation }

    /// Índices dos quadros na ordem em que tocam (ida, volta ou ida e volta sem repetir as pontas).
    public func sequence(of a: Animation) -> [Int] {
        guard !frames.isEmpty else { return [] }
        let lo = max(0, min(a.from, a.to)), hi = min(frames.count - 1, max(a.from, a.to))
        guard lo <= hi else { return [] }
        let forward = Array(lo...hi)
        switch a.direction {
        case .forward: return forward
        case .reverse: return forward.reversed()
        case .pingpong: return forward.count > 2 ? forward + forward.dropFirst().dropLast().reversed() : forward
        }
    }

    // MARK: arquivo

    public var json: JSONValue {
        var anims = JSONObject()
        for (name, a) in animations {
            var o = JSONObject([("from", .int(Int64(a.from))), ("to", .int(Int64(a.to)))])
            if a.direction != .forward { o["direction"] = .string(a.direction.rawValue) }
            if !a.loop { o["loop"] = .bool(false) }
            anims[name] = .object(o)
        }
        func frameJSON(_ f: Frame) -> JSONValue {
            let r = f.region
            return .object(JSONObject([("region", .array([.float(r.x), .float(r.y), .float(r.z), .float(r.w)])), ("duration", .float(f.duration))]))
        }
        let data = JSONObject([("image", .string(image)), ("frames", .array(frames.map(frameJSON))), ("animations", .object(anims))])
        return .object(JSONObject([("kind", .string("resource")), ("version", .int(1)), ("type", .string("spriteFrames")), ("data", .object(data))]))
    }

    public func write() -> [UInt8] { JSONWriter.write(json, policy: .hybridCount(["region"], maxScalars: 4)) }

    public static func read(_ bytes: [UInt8]) throws -> SpriteFrames {
        let file = try SceneFile.read(bytes)
        guard file.kind == "resource", case .string("spriteFrames")? = file.extra["type"], case .object(let d)? = file.extra["data"] else {
            throw SceneError(path: "$", message: "não é um recurso spriteFrames")
        }
        var r = SpriteFrames()
        if case .string(let img)? = d["image"] { r.image = img }
        guard case .array(let fs)? = d["frames"], fs.count <= 100_000 else { throw SceneError(path: "$.data.frames", message: "lista de quadros ausente ou grande demais") }
        for (i, f) in fs.enumerated() {
            guard case .object(let fo) = f, case .array(let reg)? = fo["region"], reg.count == 4 else {
                throw SceneError(path: "$.data.frames[\(i)]", message: "falta `region` [x, y, w, h]")
            }
            let n = reg.compactMap { v -> Float? in if case .number(let x) = v { x.float } else { nil } }
            guard n.count == 4, n[2] > 0, n[3] > 0 else { throw SceneError(path: "$.data.frames[\(i)].region", message: "quatro números, largura e altura positivas") }
            var duration: Float = 0.1
            if case .number(let dn)? = fo["duration"], let dv = dn.float, dv >= 0 { duration = dv }
            r.frames.append(Frame(region: SIMD4(n[0], n[1], n[2], n[3]), duration: duration))
        }
        if case .object(let anims)? = d["animations"] {
            for (name, v) in anims.members {
                guard case .object(let o) = v, case .number(let f)? = o["from"], case .number(let t)? = o["to"], let from = f.int64, let to = t.int64,
                      from >= 0, to >= 0, Int(from) < r.frames.count, Int(to) < r.frames.count
                else {
                    throw SceneError(path: "$.data.animations.\(name)", message: "from/to precisam apontar para quadros existentes")
                }
                var a = Animation(from: Int(from), to: Int(to))
                if case .string(let dir)? = o["direction"] {
                    guard let d = Direction(rawValue: dir) else {
                        throw SceneError(path: "$.data.animations.\(name).direction", message: "forward, reverse ou pingpong")
                    }
                    a.direction = d
                }
                if case .bool(let l)? = o["loop"] { a.loop = l }
                r.animations.append((name, a))
            }
        }
        return r
    }
}
