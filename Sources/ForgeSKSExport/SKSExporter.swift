// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import ForgeMath
import ForgeScene
import ForgeSKS
import SpriteKit

/// Forge to `.sks`. Supported subset: scene (size, anchor, background color, scale mode), ordered
/// hierarchy, `transform`, `sprite`, `text`, `camera`, plus emitters, tilemaps and physics. Anything
/// SpriteKit lacks (or that is not mapped yet) goes into the report. The result is a real `SKScene`
/// archived with `NSKeyedArchiver`.
///
/// Axes are the inverse of the importer: `y' = -y`, `rotation' = -rotation`.
@MainActor
public enum SKSExporter {
    public struct Result { public var scene: SKScene; public var report: ConversionReport }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    public static func makeScene(from scene: SceneFile, registry: ComponentRegistry = .standard()) -> Result {
        var report = ConversionReport()
        var settings = JSONObject()
        if case .object(let o)? = scene.extra["scene"] { settings = o }
        func floats(_ v: JSONValue?) -> [CGFloat]? {
            guard case .array(let a)? = v else { return nil }
            let f = a.compactMap { v -> CGFloat? in if case .number(let n) = v, let x = n.double { CGFloat(x) } else { nil } }
            return f.count == a.count ? f : nil
        }
        let size = floats(settings["size"]).flatMap { $0.count == 2 ? CGSize(width: $0[0], height: $0[1]) : nil } ?? CGSize(width: 1024, height: 768)
        let root = SKScene(size: size)
        if let a = floats(settings["anchorPoint"]), a.count == 2 { root.anchorPoint = CGPoint(x: a[0], y: a[1]) }
        if let c = floats(settings["backgroundColor"]), c.count == 4 { root.backgroundColor = SKColor(red: c[0], green: c[1], blue: c[2], alpha: c[3]) }
        if let g = floats(settings["gravity"]), g.count == 2 { root.physicsWorld.gravity = CGVector(dx: g[0] / 150, dy: -g[1] / 150) }
        if case .string(let m)? = settings["scaleMode"], let i = ["fill", "aspectFill", "aspectFit", "resizeFill"].firstIndex(of: m), let mode = SKSceneScaleMode(rawValue: i) { root.scaleMode = mode }
        report.add(.converted, scene.name ?? "$", "SKScene", "node: scene \(Int(size.width))x\(Int(size.height))", isNode: true)

        var nodes: [String: SKNode] = [:]
        var currentCamera: SKCameraNode?
        for e in scene.entities {
            let comps = e.components
            func obj(_ name: String) -> JSONObject? { if case .object(let o)? = comps[name] { o } else { nil } }
            func canon(_ name: String) -> JSONObject? {   // applies registry defaults so omitted fields can be read
                guard let d = registry.descriptor(named: name), let o = obj(name) else { return obj(name) }
                return SceneFile.canonicalFields(o, for: d)
            }
            let tr = obj("transform")
            let node: SKNode
            var status = ConversionReport.Status.converted
            let path = e.id
            if let s = canon("sprite") {
                let tex = AssetRef(json: s["texture"] ?? .null)
                let sprite: SKSpriteNode
                if let t = tex, !t.path.isEmpty {
                    sprite = SKSpriteNode(imageNamed: textureName(t.path))
                } else {
                    sprite = SKSpriteNode(color: .clear, size: .zero)
                }
                if let sz = floats(s["size"]), sz.count == 2, sz[0] > 0 { sprite.size = CGSize(width: sz[0], height: sz[1]) }
                if let off = floats(s["offset"]), off.count == 2, sprite.size.width > 0, sprite.size.height > 0 {
                    sprite.anchorPoint = CGPoint(x: 0.5 - off[0] / sprite.size.width, y: 0.5 + off[1] / sprite.size.height)
                }
                if let t = floats(s["tint"]), t.count == 4 {
                    sprite.alpha = t[3]
                    if t[0] != 1 || t[1] != 1 || t[2] != 1 { sprite.color = SKColor(red: t[0], green: t[1], blue: t[2], alpha: 1); sprite.colorBlendFactor = 1 }
                }
                if case .string(let b)? = s["blend"] {
                    switch b {
                    case "add": sprite.blendMode = .add
                    case "multiply": sprite.blendMode = .multiply
                    case "alpha": break
                    default: report.add(.warning, path, "SKSpriteNode", "blend `\(b)` has no equivalent: using alpha"); status = .warning
                    }
                }
                if case .number(let z)? = s["z"], let zi = z.int64 { sprite.zPosition = CGFloat(zi) }
                if let l = s["layer"], l != .int(0) { report.add(.warning, path, "SKSpriteNode", "render layers do not exist in SpriteKit (use zPosition)"); status = .warning }
                node = sprite
            } else if let t = canon("text") {
                let label = SKLabelNode(text: { if case .string(let x)? = t["text"] { x } else { "" } }())
                if case .number(let sz)? = t["size"], let f = sz.double { label.fontSize = CGFloat(f) }
                if let c = floats(t["color"]), c.count == 4 { label.fontColor = SKColor(red: c[0], green: c[1], blue: c[2], alpha: c[3]) }
                if case .string(let a)? = t["align"] { label.horizontalAlignmentMode = a == "center" ? .center : (a == "right" ? .right : .left) }
                if case .object(let sks)? = e.extra["sks"], case .string(let f)? = sks["fontName"] { label.fontName = f }
                if case .number(let z)? = t["z"], let zi = z.int64 { label.zPosition = CGFloat(zi) }
                node = label
            } else if let t = canon("tilemap"), let map = tilemapNode(t, e, tr, &report) {
                node = map
            } else if let em = canon("particleEmitter") {
                node = emitterNode(em)
            } else if let c = canon("camera") {
                let cam = SKCameraNode()
                if case .number(let z)? = c["zoom"], let zoom = z.double, zoom > 0 { cam.setScale(CGFloat(1 / zoom)) }
                if case .bool(true)? = c["current"] { currentCamera = cam }
                node = cam
            } else {
                node = SKNode()
                if case .object(let sks)? = e.extra["sks"], case .string(let cls)? = sks["class"] {
                    report.add(.warning, path, "SKNode", "the original class `\(cls)` is not recreated: becomes an empty node"); status = .warning
                }
            }
            if let name = e.name { node.name = name }
            if let tr, !(node is SKTileMapNode) {
                if let p = floats(tr["position"]), p.count == 2 { node.position = CGPoint(x: p[0], y: -p[1]) }
                if case .number(let r)? = tr["rotation"], let rv = r.double { node.zRotation = CGFloat(-rv) }
                if let s = floats(tr["scale"]), s.count == 2 { node.xScale = s[0]; node.yScale = s[1] }
            }
            if let c = canon("collider") {
                let body: SKPhysicsBody?
                switch c["shape"] {
                case .string("circle")?:
                    if case .number(let r)? = c["radius"], let rv = r.double { body = SKPhysicsBody(circleOfRadius: CGFloat(rv)) } else { body = nil }
                case .string("box")?:
                    body = floats(c["size"]).flatMap { $0.count == 2 ? SKPhysicsBody(rectangleOf: CGSize(width: $0[0], height: $0[1])) : nil }
                default:
                    body = nil
                    report.add(.warning, path, "SKNode", "collider `\(c["shape"].map { "\($0)" } ?? "?")` has no equivalent: ignored"); status = .warning
                }
                if let body {
                    if let r = canon("rigidBody") {
                        func num(_ k: String) -> CGFloat? { if case .number(let n)? = r[k], let d = n.double { CGFloat(d) } else { nil } }
                        if case .string(let t)? = r["type"] {
                            body.isDynamic = t == "dynamic"
                            if t == "kinematic" {
                                report.add(.warning, path, "SKNode", "kinematic body becomes static in SpriteKit")
                                status = .warning
                            }
                        }
                        if let v = num("density") { body.density = v }
                        if let v = num("friction") { body.friction = v }
                        if let v = num("restitution") { body.restitution = v }
                        if let v = num("linearDamping") { body.linearDamping = v }
                        if let v = num("angularDamping") { body.angularDamping = v }
                        if let v = num("gravityScale") { body.affectedByGravity = v != 0 }
                        if case .bool(let l)? = r["lockRotation"] { body.allowsRotation = !l }
                        if case .bool(let c)? = r["continuousDetection"] { body.usesPreciseCollisionDetection = c }
                    }
                    if case .number(let n)? = c["layers"], let v = n.int64 { body.categoryBitMask = UInt32(truncatingIfNeeded: v) }
                    if case .number(let n)? = c["mask"], let v = n.int64 { body.collisionBitMask = UInt32(truncatingIfNeeded: v) }
                    node.physicsBody = body
                }
            }
            for extra in ["audioSource", "text"] where comps[extra] != nil && !(extra == "text" && node is SKLabelNode) {
                report.add(.warning, path, "SKNode", "component `\(extra)` has no equivalent yet: lost"); status = .warning
            }
            if comps["sprite"] != nil, comps["text"] != nil { report.add(.warning, path, "SKNode", "sprite and text on the same entity: only the sprite was exported"); status = .warning }
            nodes[e.id] = node
            let parent = e.parent.flatMap { nodes[$0] } ?? root
            parent.addChild(node)
            report.add(status, path, String(describing: type(of: node)), "node: \(type(of: node))", isNode: true)
        }
        root.camera = currentCamera
        return Result(scene: root, report: report)
    }

    /// `particleEmitter` to `SKEmitterNode` (Y and angles flipped back to SpriteKit's convention).
    static func emitterNode(_ e: JSONObject) -> SKEmitterNode {
        func f(_ k: String) -> CGFloat? { if case .number(let n)? = e[k], let d = n.double { CGFloat(d) } else { nil } }
        func v(_ k: String) -> [CGFloat]? {
            guard case .array(let a)? = e[k] else { return nil }
            let r = a.compactMap { x -> CGFloat? in if case .number(let n) = x, let d = n.double { CGFloat(d) } else { nil } }
            return r.count == a.count ? r : nil
        }
        let n = SKEmitterNode()
        if let x = f("birthRate") { n.particleBirthRate = x }
        if let x = f("lifetime") { n.particleLifetime = x }
        if let x = f("lifetimeRange") { n.particleLifetimeRange = x }
        if let x = f("speed") { n.particleSpeed = x }
        if let x = f("speedRange") { n.particleSpeedRange = x }
        if let x = f("angle") { n.emissionAngle = -x }
        if let x = f("angleRange") { n.emissionAngleRange = x }
        if let a = v("acceleration"), a.count == 2 { n.xAcceleration = a[0]; n.yAcceleration = -a[1] }
        if let r = v("positionRange"), r.count == 2 { n.particlePositionRange = CGVector(dx: r[0], dy: r[1]) }
        if let x = f("startScale") { n.particleScale = x }
        if let x = f("scaleRange") { n.particleScaleRange = x }
        if let x = f("scaleSpeed") { n.particleScaleSpeed = x }
        if let x = f("startRotation") { n.particleRotation = -x }
        if let x = f("rotationSpeed") { n.particleRotationSpeed = -x }
        if let x = f("alphaSpeed") { n.particleAlphaSpeed = x }
        if let c = v("startColor"), c.count == 4 { n.particleColor = SKColor(red: c[0], green: c[1], blue: c[2], alpha: 1); n.particleAlpha = c[3] }
        if case .number(let m)? = e["maxParticles"], let i = m.int64 { n.numParticlesToEmit = Int(i) }
        if case .string(let b)? = e["blend"] { n.particleBlendMode = b == "add" ? .add : (b == "multiply" ? .multiply : .alpha) }
        if let a = AssetRef(json: e["texture"] ?? .null), !a.path.isEmpty { n.particleTexture = SKTexture(imageNamed: textureName(a.path)) }
        return n
    }

    /// `tilemap` to `SKTileMapNode` with one group per used tile. Images come from `extra.sks.tiles` (if it
    /// came from a `.sks`) or `tile<i>`. The anchor is (0, 0): the node sits at the grid's bottom-left corner.
    static func tilemapNode(_ t: JSONObject, _ e: EntityRecord, _ tr: JSONObject?, _ report: inout ConversionReport) -> SKTileMapNode? {
        guard case .string(let csv)? = t["data"], let grid = TilemapGrid(csv: csv), grid.width > 0, grid.height > 0 else { return nil }
        func vec(_ v: JSONValue?) -> [Float]? {
            guard case .array(let a)? = v else { return nil }
            let f = a.compactMap { if case .number(let n) = $0 { n.float } else { nil } }
            return f.count == a.count ? f : nil
        }
        let ts = vec(t["tileSize"]).flatMap { $0.count == 2 ? CGSize(width: Double($0[0]), height: Double($0[1])) : nil } ?? CGSize(width: 16, height: 16)
        var names: [String] = []
        if case .object(let sks)? = e.extra["sks"], case .array(let list)? = sks["tiles"] { names = list.compactMap { if case .string(let s) = $0 { s } else { nil } } }
        var groups: [Int: SKTileGroup] = [:]
        var all: [SKTileGroup] = []
        for row in grid.rows { for c in row where !c.isEmpty && groups[c.tile] == nil {
            let name = c.tile < names.count ? names[c.tile] : "tile\(c.tile)"
            let g = SKTileGroup(tileDefinition: SKTileDefinition(texture: SKTexture(imageNamed: name), size: ts))
            g.name = name
            groups[c.tile] = g; all.append(g)
        } }
        let set = SKTileSet(tileGroups: all)
        let node = SKTileMapNode(tileSet: set, columns: grid.width, rows: grid.height, tileSize: ts)
        node.anchorPoint = .zero
        for y in 0..<grid.height { for x in 0..<grid.width {
            let c = grid[x, y]
            if !c.isEmpty, let g = groups[c.tile] { node.setTileGroup(g, forColumn: x, row: grid.height - 1 - y) }
        } }
        if grid.rows.contains(where: { $0.contains { $0.flipH || $0.flipV || $0.transpose } }) {
            report.add(.warning, e.id, "SKTileMapNode", "cell flips/transposition are not exported")
        }
        // The Forge transform is the top-left corner; the SpriteKit node sits at the bottom-left (+height, Y down).
        let top = vec(tr?["position"]) ?? [0, 0]
        var rotation: Float = 0
        if case .number(let r)? = tr?["rotation"], let v = r.float { rotation = v }
        let sc = vec(tr?["scale"]) ?? [1, 1]
        let m = Transform2D(rotation: rotation, scale: Vector2(sc[0], sc[1]), skew: 0, position: Vector2(top[0], top[1]))
        let bottomLeft = m.xform(Vector2(0, Float(Double(grid.height) * ts.height)))
        node.position = CGPoint(x: Double(bottomLeft.x), y: Double(-bottomLeft.y))
        if case .number(let z)? = t["z"], let zi = z.int64 { node.zPosition = CGFloat(zi) }
        report.add(.warning, e.id, "SKTileMapNode", "the tile images (`\(names.isEmpty ? "tile<i>" : names.joined(separator: ", "))`) must exist in the Xcode project's asset catalog")
        return node
    }

    public static func export(_ scene: SceneFile, to url: URL, registry: ComponentRegistry = .standard()) throws -> ConversionReport {
        let r = makeScene(from: scene, registry: registry)
        let data = try NSKeyedArchiver.archivedData(withRootObject: r.scene, requiringSecureCoding: false)
        try data.write(to: url, options: .atomic)
        return r.report
    }

    /// "hero.png" → "hero"; "atlas.atlas/sub" → "sub".
    static func textureName(_ path: String) -> String {
        var p = path
        if let r = p.range(of: ".atlas/") { p = String(p[r.upperBound...]) }
        if let dot = p.lastIndex(of: "."), ["png", "jpg", "jpeg"].contains(p[p.index(after: dot)...].lowercased()) { p = String(p[..<dot]) }
        return p
    }
}
