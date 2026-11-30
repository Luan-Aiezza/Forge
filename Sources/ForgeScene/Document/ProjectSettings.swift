// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath

/// `forge.project.json`: `{"kind": "project", "version": 1, "name": …, "settings": {…}}`.
/// Missing values use defaults; invalid values are errors with a path (nothing is silently guessed).
public struct ProjectSettings: Equatable, Sendable {
    public var name = "Forge"
    public var mainScene: AssetRef?
    public var physicsTicksPerSecond = 60
    public var maxPhysicsStepsPerFrame = 8
    public var timeScale: Double = 1
    /// Gravity in px/s² (Godot default: 980 downward).
    public var gravity = SIMD2<Float>(0, 980)
    public var stretch = StretchPolicy()
    /// Render layer names (index = layer number).
    public var renderLayerNames: [String] = []
    /// Background color (sRGB, straight alpha).
    public var clearColor = SIMD4<Float>(0, 0, 0, 1)

    public init() {}

    public static let filename = "forge.project.json"

    public static func read(_ bytes: [UInt8]) throws -> ProjectSettings {
        let file = try SceneFile.read(bytes)
        guard file.kind == "project" else { throw SceneError(path: "$.kind", message: "expected \"project\", got \"\(file.kind)\"") }
        var p = ProjectSettings()
        if let n = file.name { p.name = n }
        guard case .object(let s)? = file.extra["settings"] else { return p }
        func err(_ path: String, _ m: String) -> SceneError { SceneError(path: "$.settings.\(path)", message: m) }
        func number(_ key: String) throws -> Double? {
            guard let v = s[key] else { return nil }
            guard case .number(let n) = v, let d = n.double, d.isFinite else { throw err(key, "must be a number") }
            return d
        }
        if let m = s["mainScene"] { guard let a = AssetRef(json: m) else { throw err("mainScene", "expected { \"path\": … }") }; p.mainScene = a }
        if let t = try number("physicsTicksPerSecond") {
            guard t >= 1, t <= 1000, t == t.rounded() else { throw err("physicsTicksPerSecond", "integer from 1 to 1000") }
            p.physicsTicksPerSecond = Int(t)
        }
        if let m = try number("maxPhysicsStepsPerFrame") {
            guard m >= 1, m <= 100, m == m.rounded() else { throw err("maxPhysicsStepsPerFrame", "integer from 1 to 100") }
            p.maxPhysicsStepsPerFrame = Int(m)
        }
        if let t = try number("timeScale") { guard t >= 0, t <= 100 else { throw err("timeScale", "from 0 to 100") }; p.timeScale = t }
        if let g = s["gravity"] {
            guard let v = FieldValue(json: g, as: .vec2), case .vec2(let vec) = v, abs(vec.x) <= 1e6, abs(vec.y) <= 1e6 else { throw err("gravity", "[x, y] in px/s²") }
            p.gravity = vec
        }
        if case .object(let st)? = s["stretch"] { p.stretch = try Self.readStretch(st) }
        if case .array(let names)? = s["renderLayers"] {
            guard names.count <= 32 else { throw err("renderLayers", "at most 32 layers") }
            p.renderLayerNames = try names.enumerated().map { i, v in
                guard case .string(let n) = v, !n.isEmpty else { throw err("renderLayers[\(i)]", "non-empty name") }
                return n
            }
        }
        if let c = s["clearColor"] { guard let v = FieldValue(json: c, as: .color), case .color(let col) = v else { throw err("clearColor", "[r, g, b, a]") }; p.clearColor = col }
        return p
    }

    private static func readStretch(_ st: JSONObject) throws -> StretchPolicy {
        func err(_ path: String, _ m: String) -> SceneError { SceneError(path: "$.settings.stretch.\(path)", message: m) }
        var r = StretchPolicy()
        if case .string(let m)? = st["mode"] {
            guard let mode = StretchPolicy.Mode(rawValue: m) else { throw err("mode", "disabled, canvasItems or viewport") }
            r.mode = mode
        }
        if case .string(let a)? = st["aspect"] {
            guard let asp = StretchPolicy.Aspect(rawValue: a) else { throw err("aspect", "ignore, keep, keepWidth, keepHeight or expand") }
            r.aspect = asp
        }
        if case .string(let k)? = st["scale"] {
            guard let sc = StretchPolicy.Scale(rawValue: k) else { throw err("scale", "fractional or integer") }
            r.scale = sc
        }
        if let size = st["baseSize"] {
            guard let v = FieldValue(json: size, as: .vec2), case .vec2(let b) = v, b.x > 0, b.y > 0, b.x <= 16384, b.y <= 16384 else {
                throw err("baseSize", "positive [width, height]")
            }
            r.baseSize = b
        }
        if case .number(let f)? = st["scaleFactor"] {
            guard let d = f.float, d > 0, d <= 16 else { throw err("scaleFactor", "from 0 to 16") }
            r.scaleFactor = d
        }
        return r
    }

    public static func read(contentsOf url: URL) throws -> ProjectSettings { try read(Array(try Data(contentsOf: url))) }

    /// Searches upward from `directory` for `forge.project.json` (like Git finds `.git`).
    public static func find(from directory: URL) -> URL? {
        var dir = directory.standardizedFileURL
        for _ in 0..<64 {
            let candidate = dir.appendingPathComponent(filename)
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            let parent = dir.deletingLastPathComponent()
            if parent == dir { return nil }
            dir = parent
        }
        return nil
    }
}
