// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeJSON

/// `FieldValue` to/from scene-file JSON. The JSON does not carry the type; the registry supplies it.
extension FieldValue {
    public var json: JSONValue {
        switch self {
        case .bool(let b): .bool(b)
        case .int(let i): .int(i)
        case .float(let f): .float(f)
        case .string(let s): .string(s)
        case .vec2(let p): .array([.float(p.x), .float(p.y)])
        case .color(let c): .array([.float(c.x), .float(c.y), .float(c.z), .float(c.w)])
        case .assetRef(let a): a.isNone ? .null : a.json
        case .entityRef(let e): e.map { .array([.int(Int64($0.index)), .int(Int64($0.generation))]) } ?? .null
        }
    }

    /// `nil` if the JSON does not have the shape of the type. An integer is accepted as `float`; `Float` is parsed directly from the text.
    public init?(json: JSONValue, as type: FieldType) {
        func floats(_ n: Int) -> [Float]? {
            guard case .array(let a) = json, a.count == n else { return nil }
            var out: [Float] = []
            for v in a { guard case .number(let x) = v, let f = x.float, f.isFinite else { return nil }; out.append(f) }
            return out
        }
        switch (type, json) {
        case (.bool, .bool(let b)): self = .bool(b)
        case (.int, .number(let n)): guard let i = n.int64 else { return nil }; self = .int(i)
        case (.float, .number(let n)): guard let f = n.float, f.isFinite else { return nil }; self = .float(f)
        case (.string, .string(let s)), (.enumeration, .string(let s)): self = .string(s)
        case (.vec2, _): guard let f = floats(2) else { return nil }; self = .vec2(SIMD2(f[0], f[1]))
        case (.color, _): guard let f = floats(4) else { return nil }; self = .color(SIMD4(f[0], f[1], f[2], f[3]))
        case (.entityRef, .null): self = .entityRef(nil)
        case (.assetRef, .null): self = .assetRef(AssetRef(path: ""))
        case (.assetRef, .object): guard let a = AssetRef(json: json) else { return nil }; self = .assetRef(a)
        default: return nil
        }
    }
}
