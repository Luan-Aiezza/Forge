// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene

/// Move, rotate and scale the selection, with snapping. Everything becomes `setField` on `transform`; repeats within 0.8 s
/// (one drag) merge into a single undo step.
extension EditorDocument {
    private func local(_ id: String) -> Transform {
        var t = Transform()
        guard case .object(let f)? = scene.entity(id)?.components["transform"], let d = registry.descriptor(named: "transform") else { return t }
        func vec(_ k: String) -> SIMD2<Float>? {
            guard let raw = f[k], let i = d.fieldIndex(k), case .vec2(let v)? = d.fields[i].parse(raw) else { return nil }
            return v
        }
        if let p = vec("position") { t.position = p }
        if let s = vec("scale") { t.scale = s }
        if let raw = f["rotation"], case .number(let n) = raw, let r = n.float { t.rotation = r }
        return t
    }

    /// World matrix of the entity (an entity without `transform` between two others is transparent, as in `TransformSystem`).
    public func worldMatrix(of id: String) -> Transform2D {
        var chain: [Transform2D] = []
        var cur: String? = id
        var guardCount = 0
        while let c = cur, guardCount < 1024 {
            if scene.entity(c)?.components["transform"] != nil { chain.append(local(c).matrix) }
            cur = scene.entity(c)?.parent
            guardCount += 1
        }
        return chain.reversed().reduce(Transform2D.identity) { $0 * $1 }
    }

    private func parentWorld(of id: String) -> Transform2D {
        guard let p = scene.entity(id)?.parent else { return .identity }
        return worldMatrix(of: p)
    }

    /// Selection roots that have a `transform`.
    private var movable: [String] { selectionRoots.filter { scene.entity($0)?.components["transform"] != nil } }

    private func commit(_ edits: [(String, String, JSONValue)]) throws {
        let cmds = edits.map { EditCommand.setField(entity: $0.0, component: "transform", field: $0.1, value: $0.2) }
        guard !cmds.isEmpty else { return }
        try perform(cmds.count == 1 ? cmds[0] : .batch(cmds))
    }

    /// Moves the selection by `delta` (world space, pixels). With `snap`, the final **world** position is snapped to the grid.
    public func translateSelection(by delta: Vector2, snap: Float? = nil) throws {
        var edits: [(String, String, JSONValue)] = []
        for id in movable {
            let w = worldMatrix(of: id)
            var target = w.origin + delta
            if let s = snap, s > 0 { target = Vector2(FMath.snapped(target.x, step: s), FMath.snapped(target.y, step: s)) }
            let p = parentWorld(of: id).affineInverse.xform(target)
            edits.append((id, "position", .array([.float(p.x), .float(p.y)])))
        }
        try commit(edits)
    }

    /// Moves the selection to absolute world positions (mouse drag: start position + offset).
    public func moveSelection(toWorld positions: [String: Vector2], snap: Float? = nil) throws {
        var edits: [(String, String, JSONValue)] = []
        for id in movable {
            guard var target = positions[id] else { continue }
            if let s = snap, s > 0 { target = Vector2(FMath.snapped(target.x, step: s), FMath.snapped(target.y, step: s)) }
            let p = parentWorld(of: id).affineInverse.xform(target)
            edits.append((id, "position", .array([.float(p.x), .float(p.y)])))
        }
        try commit(edits)
    }

    /// Rotates each selected entity about itself, in radians; `snapDegrees` rounds the final angle.
    public func rotateSelection(by angle: Float, snapDegrees: Float? = nil) throws {
        var edits: [(String, String, JSONValue)] = []
        for id in movable {
            var r = local(id).rotation + angle
            if let s = snapDegrees, s > 0 { r = FMath.degToRad(FMath.snapped(FMath.radToDeg(r), step: s)) }
            edits.append((id, "rotation", .float(r)))
        }
        try commit(edits)
    }

    public func scaleSelection(by factor: Float, snap: Float? = nil) throws {
        guard factor.isFinite, factor != 0 else { return }
        var edits: [(String, String, JSONValue)] = []
        for id in movable {
            var s = local(id).scale * factor
            if let k = snap, k > 0 { s = Vector2(FMath.snapped(s.x, step: k), FMath.snapped(s.y, step: k)) }
            edits.append((id, "scale", .array([.float(s.x), .float(s.y)])))
        }
        try commit(edits)
    }
}
