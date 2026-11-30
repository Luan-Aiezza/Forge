// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON

/// Recurso `animationLibrary` (`AnimationPlayer` do Godot): animações com trilhas que mudam **qualquer campo** de qualquer
/// componente por `FieldPath` (`sprite.tint.a`, `transform.position`…), com quadros-chave no tempo.
///
/// ```json
/// {"kind": "resource", "version": 1, "type": "animationLibrary", "data": {"animations": {
///   "pulsar": {"length": 1, "loop": true, "tracks": [
///     {"target": "", "path": "transform.scale", "interpolation": "linear",
///      "keys": [{"t": 0, "value": [1, 1]}, {"t": 0.5, "value": [1.2, 1.2]}, {"t": 1, "value": [1, 1]}]}]}}}}
/// ```
///
/// `target`: `""` = a própria entidade do player; `"Filho/Neto"` = nomes de filhos a partir dela; `"@id"` = id da entidade na cena.
public struct AnimationLibrary: Equatable, Sendable {
    public enum Interpolation: String, Sendable { case linear, nearest }

    public struct Key: Equatable, Sendable {
        public var time: Float
        public var value: JSONValue
    }
    public struct Track: Equatable, Sendable {
        public var target: String
        public var path: String
        public var interpolation: Interpolation
        public var keys: [Key]
    }
    public struct Animation: Equatable, Sendable {
        public var length: Float
        public var loop: Bool
        public var tracks: [Track]
    }

    public static let maxLength: Float = 3600
    public static let maxTracks = 256
    public static let maxKeys = 100_000

    public var animations: [(name: String, animation: Animation)] = []
    public init() {}

    public static func == (a: AnimationLibrary, b: AnimationLibrary) -> Bool {
        a.animations.count == b.animations.count && zip(a.animations, b.animations).allSatisfy { $0.name == $1.name && $0.animation == $1.animation }
    }

    public func animation(named n: String) -> Animation? { animations.first { $0.name == n }?.animation }

    public static func read(_ bytes: [UInt8]) throws -> AnimationLibrary {
        let file = try SceneFile.read(bytes)
        guard file.kind == "resource", case .string("animationLibrary")? = file.extra["type"], case .object(let d)? = file.extra["data"],
              case .object(let anims)? = d["animations"] else { throw SceneError(path: "$", message: "não é um recurso animationLibrary") }
        var lib = AnimationLibrary()
        var totalKeys = 0
        for (name, v) in anims.members {
            let here = "$.data.animations.\(name)"
            guard case .object(let a) = v, case .number(let ln)? = a["length"], let length = ln.float, length > 0, length <= maxLength else {
                throw SceneError(path: here + ".length", message: "`length` em segundos, de 0 a \(Int(maxLength))")
            }
            var loop = false
            if case .bool(let l)? = a["loop"] { loop = l }
            var tracks: [Track] = []
            if case .array(let ts)? = a["tracks"] {
                guard ts.count <= maxTracks else { throw SceneError(path: here + ".tracks", message: "no máximo \(maxTracks) trilhas") }
                for (i, tv) in ts.enumerated() {
                    let tp = "\(here).tracks[\(i)]"
                    guard case .object(let t) = tv, case .string(let path)? = t["path"],
                          FieldPath(path) != nil else { throw SceneError(path: tp + ".path", message: "`path` como componente.campo[.sub]") }
                    var target = ""
                    if case .string(let s)? = t["target"] { target = s }
                    var interp = Interpolation.linear
                    if case .string(let s)? = t["interpolation"] {
                        guard let m = Interpolation(rawValue: s) else { throw SceneError(path: tp + ".interpolation", message: "linear ou nearest") }
                        interp = m
                    }
                    guard case .array(let ks)? = t["keys"], !ks.isEmpty else { throw SceneError(path: tp + ".keys", message: "pelo menos um quadro-chave") }
                    totalKeys += ks.count
                    guard totalKeys <= maxKeys else { throw SceneError(path: tp + ".keys", message: "quadros-chave demais") }
                    var keys: [Key] = []
                    for (j, kv) in ks.enumerated() {
                        guard case .object(let k) = kv, case .number(let tn)? = k["t"], let time = tn.float, time >= 0, time <= length, let value = k["value"] else {
                            throw SceneError(path: "\(tp).keys[\(j)]", message: "`t` entre 0 e `length`, e `value`")
                        }
                        keys.append(Key(time: time, value: value))
                    }
                    tracks.append(Track(target: target, path: path, interpolation: interp, keys: sortedKeys(keys)))
                }
            }
            lib.animations.append((name, Animation(length: length, loop: loop, tracks: tracks)))
        }
        return lib
    }

    public var json: JSONValue {
        var anims = JSONObject()
        for (name, a) in animations {
            let tracks = a.tracks.map { t in
                JSONValue.object(JSONObject([("target", .string(t.target)), ("path", .string(t.path)), ("interpolation", .string(t.interpolation.rawValue)),
                                             ("keys", .array(t.keys.map { .object(JSONObject([("t", .float($0.time)), ("value", $0.value)])) }))]))
            }
            anims[name] = .object(JSONObject([("length", .float(a.length)), ("loop", .bool(a.loop)), ("tracks", .array(tracks))]))
        }
        return .object(JSONObject([("kind", .string("resource")), ("version", .int(1)), ("type", .string("animationLibrary")), ("data", .object(JSONObject([("animations", .object(anims))])))]))
    }

    public func write() -> [UInt8] { JSONWriter.write(json) }
}

/// Ordena por tempo, mantendo a ordem original entre chaves de mesmo tempo.
private func sortedKeys(_ keys: [AnimationLibrary.Key]) -> [AnimationLibrary.Key] {
    keys.enumerated().sorted { ($0.element.time, $0.offset) < ($1.element.time, $1.offset) }.map(\.element)
}
