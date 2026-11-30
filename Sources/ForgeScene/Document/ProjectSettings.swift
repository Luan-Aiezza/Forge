// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath

/// `forge.project.json` (3.3): `{"kind": "project", "version": 1, "name": …, "settings": {…}}` (ADR 0003).
/// Valores ausentes usam o padrão; valores inválidos são erros com caminho (nada é adivinhado em silêncio).
public struct ProjectSettings: Equatable, Sendable {
    public var name = "Forge"
    public var mainScene: AssetRef?
    public var physicsTicksPerSecond = 60
    public var maxPhysicsStepsPerFrame = 8
    public var timeScale: Double = 1
    /// Gravidade em px/s² (padrão do Godot: 980 para baixo).
    public var gravity = SIMD2<Float>(0, 980)
    public var stretch = StretchPolicy()
    /// Nomes das camadas de render (índice = número da camada).
    public var renderLayerNames: [String] = []
    /// Cor de fundo (sRGB, alfa reto).
    public var clearColor = SIMD4<Float>(0, 0, 0, 1)

    public init() {}

    public static let filename = "forge.project.json"

    public static func read(_ bytes: [UInt8]) throws -> ProjectSettings {
        let file = try SceneFile.read(bytes)
        guard file.kind == "project" else { throw SceneError(path: "$.kind", message: "esperado \"project\", veio \"\(file.kind)\"") }
        var p = ProjectSettings()
        if let n = file.name { p.name = n }
        guard case .object(let s)? = file.extra["settings"] else { return p }
        func err(_ path: String, _ m: String) -> SceneError { SceneError(path: "$.settings.\(path)", message: m) }
        func number(_ key: String) throws -> Double? {
            guard let v = s[key] else { return nil }
            guard case .number(let n) = v, let d = n.double, d.isFinite else { throw err(key, "precisa ser número") }
            return d
        }
        if let m = s["mainScene"] { guard let a = AssetRef(json: m) else { throw err("mainScene", "esperado { \"path\": … }") }; p.mainScene = a }
        if let t = try number("physicsTicksPerSecond") {
            guard t >= 1, t <= 1000, t == t.rounded() else { throw err("physicsTicksPerSecond", "inteiro de 1 a 1000") }
            p.physicsTicksPerSecond = Int(t)
        }
        if let m = try number("maxPhysicsStepsPerFrame") {
            guard m >= 1, m <= 100, m == m.rounded() else { throw err("maxPhysicsStepsPerFrame", "inteiro de 1 a 100") }
            p.maxPhysicsStepsPerFrame = Int(m)
        }
        if let t = try number("timeScale") { guard t >= 0, t <= 100 else { throw err("timeScale", "de 0 a 100") }; p.timeScale = t }
        if let g = s["gravity"] {
            guard let v = FieldValue(json: g, as: .vec2), case .vec2(let vec) = v, abs(vec.x) <= 1e6, abs(vec.y) <= 1e6 else { throw err("gravity", "[x, y] em px/s²") }
            p.gravity = vec
        }
        if case .object(let st)? = s["stretch"] { p.stretch = try Self.readStretch(st) }
        if case .array(let names)? = s["renderLayers"] {
            guard names.count <= 32 else { throw err("renderLayers", "no máximo 32 camadas") }
            p.renderLayerNames = try names.enumerated().map { i, v in
                guard case .string(let n) = v, !n.isEmpty else { throw err("renderLayers[\(i)]", "nome não vazio") }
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
            guard let mode = StretchPolicy.Mode(rawValue: m) else { throw err("mode", "disabled, canvasItems ou viewport") }
            r.mode = mode
        }
        if case .string(let a)? = st["aspect"] {
            guard let asp = StretchPolicy.Aspect(rawValue: a) else { throw err("aspect", "ignore, keep, keepWidth, keepHeight ou expand") }
            r.aspect = asp
        }
        if case .string(let k)? = st["scale"] {
            guard let sc = StretchPolicy.Scale(rawValue: k) else { throw err("scale", "fractional ou integer") }
            r.scale = sc
        }
        if let size = st["baseSize"] {
            guard let v = FieldValue(json: size, as: .vec2), case .vec2(let b) = v, b.x > 0, b.y > 0, b.x <= 16384, b.y <= 16384 else {
                throw err("baseSize", "[largura, altura] positivos")
            }
            r.baseSize = b
        }
        if case .number(let f)? = st["scaleFactor"] {
            guard let d = f.float, d > 0, d <= 16 else { throw err("scaleFactor", "de 0 a 16") }
            r.scaleFactor = d
        }
        return r
    }

    public static func read(contentsOf url: URL) throws -> ProjectSettings { try read(Array(try Data(contentsOf: url))) }

    /// Procura `forge.project.json` subindo a partir de `directory` (como o Git acha `.git`).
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
