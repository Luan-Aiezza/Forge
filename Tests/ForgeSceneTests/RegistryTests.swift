// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeJSON
import Testing
@testable import ForgeScene

enum RBlend: String, FieldEnum { case alpha, add, multiply }

@Component("sprite", version: 2, aliases: ["image"])
struct RSprite: Equatable {
    var position: SIMD2<Float> = .zero
    @Prop(animatable: true) var tint: SIMD4<Float> = .one
    @Prop(min: 0, max: 1, step: 0.01, animatable: true) var opacity: Float = 1
    @Prop(animatable: true, angle: true) var rotation: Float = 0
    @Prop(assetKind: "texture") var texture: String = ""
    var blend: RBlend = .alpha
    var visible = true
    var layer: Int = 0
    var target: Entity?
    @Prop(usage: .readOnly) var frameCount: Int = 0
    var computed: Int { layer * 2 }          // não é campo
    static let shared = 0
    var changes = 0
    mutating func didMutate(field: String) { changes += 1 }
}

@Component("health")
struct Health { var points: Float = 100 }

private func makeRegistry() throws -> ComponentRegistry {
    var r = ComponentRegistry()
    try r.register(RSprite.self)
    try r.register(Health.self)
    return r
}

@Suite struct RegistryTests {
    @Test func descriptorHasFieldsInDeclarationOrderWithDefaults() throws {
        let d = try #require(try makeRegistry().descriptor(named: "sprite"))
        #expect(d.version == 2 && d.aliases == ["image"])
        #expect(d.fields.map(\.name) == ["position", "tint", "opacity", "rotation", "texture", "blend", "visible",
                                         "layer", "target", "frameCount", "changes"])
        #expect(d.fields[2].defaultValue == .float(1))
        #expect(d.fields[2].options.max == 1 && d.fields[2].options.animatable)
        #expect(d.fields[5].type == .enumeration && d.fields[5].enumCases == ["alpha", "add", "multiply"])
        #expect(d.fields[8].type == .entityRef)
        #expect(d.fields[9].options.usage == .readOnly)
    }

    @Test func getAndSetByPathIncludingSubfieldsAndAlias() throws {
        let r = try makeRegistry()
        var w = World()
        let e = w.spawn(RSprite(), Health())
        try r.set(FieldPath("sprite.opacity")!, of: e, in: &w, to: .float(0.25))
        try r.set(FieldPath("sprite.tint.a")!, of: e, in: &w, to: .float(0.5))
        try r.set(FieldPath("image.position.y")!, of: e, in: &w, to: .int(7))   // alias + inteiro vira float
        try r.set(FieldPath("sprite.blend")!, of: e, in: &w, to: .string("add"))
        let s = try #require(w.get(RSprite.self, for: e))
        #expect(s.opacity == 0.25 && s.tint == SIMD4(1, 1, 1, 0.5) && s.position == SIMD2(0, 7) && s.blend == .add)
        #expect(try r.get(FieldPath("sprite.tint.a")!, of: e, in: w) == .float(0.5))
        #expect(try r.get(FieldPath("sprite.position")!, of: e, in: w) == .vec2(SIMD2(0, 7)))
    }

    @Test func errorsAreTypedAndLeaveTheWorldUntouched() throws {
        let r = try makeRegistry()
        var w = World()
        let e = w.spawn(RSprite())
        let before = w.get(RSprite.self, for: e)
        func fails(_ p: String, _ v: FieldValue, _ err: RegistryError) {
            #expect(throws: err) { try r.set(FieldPath(p)!, of: e, in: &w, to: v) }
        }
        fails("nope.x", .float(1), .unknownComponent("nope"))
        fails("sprite.nope", .float(1), .unknownField(component: "sprite", field: "nope"))
        fails("sprite.tint.z", .float(1), .unknownSubfield(FieldPath("sprite.tint.z")!))
        fails("sprite.opacity", .string("x"), .typeMismatch(path: FieldPath("sprite.opacity")!, expected: .float, got: .string))
        fails("sprite.blend", .string("xor"), .typeMismatch(path: FieldPath("sprite.blend")!, expected: .enumeration, got: .string))
        fails("sprite.frameCount", .int(3), .readOnly(FieldPath("sprite.frameCount")!))
        fails("health.points", .float(1), .missingComponent(entity: e, component: "health"))
        #expect(w.get(RSprite.self, for: e) == before)
    }

    @Test func didMutateRunsOncePerSet() throws {
        let r = try makeRegistry()
        var w = World()
        let e = w.spawn(RSprite())
        try r.set(FieldPath("sprite.layer")!, of: e, in: &w, to: .int(3))
        try r.set(FieldPath("sprite.tint.r")!, of: e, in: &w, to: .float(0))
        #expect(w.get(RSprite.self, for: e)?.changes == 2)
    }

    @Test func addRemoveAndDuplicateNames() throws {
        var r = try makeRegistry()
        var w = World()
        let e = w.spawn()
        try r.add("health", to: e, in: &w)
        #expect(try r.has("health", e, in: w))
        #expect(try r.remove("health", from: e, in: &w))
        #expect(throws: RegistryError.duplicateName("image")) { try r.register(Health2.self) }
    }

    @Test func fieldPathParsing() {
        #expect(FieldPath("a.b")?.description == "a.b")
        #expect(FieldPath("a.b.c")?.sub == "c")
        for bad in ["", "a", "a..b", "a.b.c.d", ".a", "a."] { #expect(FieldPath(bad) == nil, "\(bad)") }
    }

    @Test func schemaIsDeterministicAndDescribesEverything() throws {
        let r1 = try makeRegistry()
        var r2 = ComponentRegistry()
        try r2.register(Health.self); try r2.register(RSprite.self)   // ordem de registro diferente
        let a = String(decoding: JSONWriter.write(r1.exportSchema()), as: UTF8.self)
        let b = String(decoding: JSONWriter.write(r2.exportSchema()), as: UTF8.self)
        #expect(a == b)
        #expect(a.contains("\"assetKind\": \"texture\"") && a.contains("\"cases\"") && a.contains("\"usage\": \"readOnly\""))
        // ida e volta pelo parser
        #expect(try JSONParser.parse(Array(a.utf8)) == r1.exportSchema())
    }

    @Test func setThroughRegistryIsFastEnoughForAnimation() throws {
        let r = try makeRegistry()
        var w = World()
        let es = (0..<10_000).map { _ in w.spawn(RSprite()) }
        let path = FieldPath("sprite.tint.a")!
        let t0 = ContinuousClock.now
        for e in es { try r.set(path, of: e, in: &w, to: .float(0.5)) }
        let ms = (ContinuousClock.now - t0) / .milliseconds(1)
        print("S8: 10 mil sets por FieldPath = \(ms) ms")
        #expect(ms < 500)   // debug + testes em paralelo; medição de referência no SPIKES.md
    }
}

@Component("health2", aliases: ["image"])
struct Health2 { var x: Float = 0 }

@Suite struct Gate1Tests {
    /// Gate 1: `export-schema` reproduz o registro.
    @Test func exportedSchemaReproducesTheRegistry() throws {
        let r = ComponentRegistry.standard()
        let schema = try JSONParser.parse(JSONWriter.write(r.exportSchema()))
        guard case .object(let root) = schema, case .array(let comps)? = root["components"] else { Issue.record("schema"); return }
        #expect(comps.count == r.descriptors.count)
        for c in comps {
            guard case .object(let co) = c, case .string(let name)? = co["name"], case .array(let fields)? = co["fields"],
                  let d = r.descriptor(named: name) else {
                Issue.record("componente")
                continue
            }
            #expect(fields.count == d.fields.count)
            for (f, df) in zip(fields, d.fields) {
                guard case .object(let fo) = f else { continue }
                #expect(fo["name"] == .string(df.name) && fo["type"] == .string(df.type.rawValue))
                #expect(FieldValue(json: fo["default"] ?? .null, as: df.type) == df.defaultValue, "\(name).\(df.name)")
            }
        }
    }
}
