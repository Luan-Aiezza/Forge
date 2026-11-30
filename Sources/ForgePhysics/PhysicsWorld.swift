// Copyright © 2026 Luan Aiezza.

import Foundation
import ForgeCore
import ForgeScene

/// Ponte entre o ECS e o `Space` (port do GodotPhysics2D): `Collider` (+ `RigidBody`) viram corpos; depois de cada passo
/// fixo a posição e a rotação dos corpos **dinâmicos** voltam para o `Transform`.
///
/// - Sem `RigidBody`, o `Collider` é um corpo **estático** (chão, parede). `RigidBody.type` escolhe dinâmico, cinemático ou estático.
/// - Cinemático e estático seguem o `Transform` da entidade; mexer no `Transform` de um dinâmico (teleporte) zera a velocidade.
/// - `isTrigger` fica fora do solver (não colide) — consultas de sobreposição ainda não existem.
/// - Massa = `density × área / 10 000` (um quadrado de 100×100 px com densidade 1 pesa 1).
public final class PhysicsWorld {
    private struct Entry {
        var body: CollisionObject
        var signature: Signature
        /// Posição/rotação que escrevemos por último no `Transform`, para detectar teleporte.
        var written: (position: SIMD2<Float>, rotation: Float)?
    }
    private struct Part: Equatable { var shape: CollisionShape; var local: Transform2D; var scale: SIMD2<Float> }
    private struct Signature: Equatable { var collider: Collider; var body: RigidBody?; var scale: SIMD2<Float>; var parts: [Part] = [] }

    public let space = Space()
    private var entries: [Entity: Entry] = [:]

    public init() {}

    /// Gravidade em px/s² (padrão do Godot: 980 para baixo).
    public var gravity: SIMD2<Float> {
        get { space.settings.gravity }
        set { space.settings.gravity = newValue }
    }

    public var bodyCount: Int { entries.count }

    private struct JointEntry { var joint: Joint2D; var signature: [Float]; var bodyIDs: [Int] }
    private var jointEntries: [Entity: JointEntry] = [:]
    public var jointCount: Int { jointEntries.count }

    /// Cria, recria e remove as juntas (`pinJoint`, `springJoint`, `grooveJoint`) conforme os componentes e os corpos existentes.
    private func syncJoints(_ world: World) {
        var seen: Set<Entity> = []
        func body(_ e: Entity?) -> CollisionObject? { e.flatMap { entries[$0]?.body } }
        func record(_ e: Entity, _ sig: [Float], _ bodies: [Entity], make: () -> Joint2D?) {
            seen.insert(e)
            let ids = bodies.compactMap { entries[$0]?.body.id }   // corpo recriado = outro id: a junta precisa ser refeita
            if let old = jointEntries[e] {
                if old.signature == sig && old.bodyIDs == ids { return }
                space.removeJoint(old.joint); jointEntries[e] = nil
            }
            if let j = make() { space.addJoint(j); jointEntries[e] = JointEntry(joint: j, signature: sig, bodyIDs: ids) }
        }
        func num(_ b: Bool) -> Float { b ? 1 : 0 }
        func id(_ e: Entity?) -> Float { e.map { Float($0.index) + 1 } ?? 0 }
        world.forEach(PinJointComponent.self) { e, c in
            guard let g = world.get(GlobalTransform.self, for: e), let a = body(c.bodyA) else { return }
            let bEntity = c.bodyB
            record(e, [id(c.bodyA), id(c.bodyB), c.softness, num(c.angularLimit), c.limitLower, c.limitUpper, num(c.motor), c.motorSpeed, g.matrix.origin.x, g.matrix.origin.y],
                   [c.bodyA, bEntity].compactMap { $0 }) {
                if c.bodyB != nil, body(c.bodyB) == nil { return nil }
                let j = PinJoint(space: space, at: g.matrix.origin, a: a, b: body(c.bodyB))
                j.softness = c.softness; j.angularLimitEnabled = c.angularLimit; j.angularLimitLower = c.limitLower; j.angularLimitUpper = c.limitUpper
                j.motorEnabled = c.motor; j.motorTargetVelocity = c.motorSpeed
                return j
            }
        }
        world.forEach(SpringJointComponent.self) { e, c in
            guard let g = world.get(GlobalTransform.self, for: e), let a = body(c.bodyA), let b = body(c.bodyB) else { return }
            record(e, [id(c.bodyA), id(c.bodyB), c.length, c.restLength, c.stiffness, c.damping, g.matrix.origin.x, g.matrix.origin.y, g.matrix.rotation],
                   [c.bodyA, c.bodyB].compactMap { $0 }) {
                let origin = g.matrix.origin
                let j = DampedSpringJoint(space: space, anchorA: origin, anchorB: origin + g.matrix.basisXform(Vec2(0, c.length)), a: a, b: b)
                if c.restLength > 0 { j.restLength = c.restLength }
                j.stiffness = c.stiffness; j.damping = c.damping
                return j
            }
        }
        world.forEach(GrooveJointComponent.self) { e, c in
            guard let g = world.get(GlobalTransform.self, for: e), let a = body(c.bodyA), let b = body(c.bodyB) else { return }
            record(e, [id(c.bodyA), id(c.bodyB), c.length, c.initialOffset, g.matrix.origin.x, g.matrix.origin.y, g.matrix.rotation],
                   [c.bodyA, c.bodyB].compactMap { $0 }) {
                let origin = g.matrix.origin
                return GrooveJoint(space: space, groove1: origin, groove2: origin + g.matrix.basisXform(Vec2(0, c.length)),
                                   anchorB: origin + g.matrix.basisXform(Vec2(0, c.initialOffset)), a: a, b: b)
            }
        }
        for (e, entry) in jointEntries where !seen.contains(e) { space.removeJoint(entry.joint); jointEntries[e] = nil }
    }

    /// Define a velocidade de um corpo dinâmico e o acorda (escrever `linearVelocity` direto não acorda um corpo dormindo).
    public func setVelocity(of entity: Entity, _ v: SIMD2<Float>) {
        guard let body = entries[entity]?.body else { return }
        body.linearVelocity = v
        body.wake()
    }
    public func body(for entity: Entity) -> CollisionObject? { entries[entity]?.body }
    var bodies: [Entity: CollisionObject] { entries.mapValues(\.body) }

    // MARK: gatilhos

    private struct Trigger { var shapes: [ShapeInstance]; var transform: Transform2D; var mask: UInt32; var inside: Set<Entity> = [] }
    private var triggers: [Entity: Trigger] = [:]

    private struct Character { var body: CharacterBody; var signature: Signature; var written: (position: SIMD2<Float>, rotation: Float)? }
    private var characters: [Entity: Character] = [:]
    public func character(for entity: Entity) -> CharacterBody? { characters[entity]?.body }
    /// Eventos de gatilho do **último** passo.
    public private(set) var events: [TriggerEvent] = []
    /// Contatos entre corpos que começaram/terminaram no último passo (só pares com ao menos um corpo dinâmico).
    public private(set) var contactEvents: [ContactEvent] = []
    private var touching: Set<[Int]> = []

    /// Corpos dentro do gatilho agora.
    public func overlaps(of trigger: Entity) -> Set<Entity> { triggers[trigger]?.inside ?? [] }

    private static func shape(_ c: Collider, scale: SIMD2<Float>) -> Shape2D {
        let s = SIMD2(abs(scale.x), abs(scale.y))
        switch c.shape {
        case .box: return RectangleShape(halfExtents: SIMD2(max(c.size.x * s.x, 0.01), max(c.size.y * s.y, 0.01)) * 0.5)
        case .circle: return CircleShape(radius: max(c.radius * max(s.x, s.y), 0.01))
        case .capsule: return CapsuleShape(radius: max(c.radius * s.x, 0.01), height: max(c.size.y * s.y, c.radius * 2 * s.x))
        case .none, .polygon: return CircleShape(radius: 0.01)   // nunca usadas: `.none` e `.polygon` são montadas em `instances`
        }
    }

    /// Formas filhas (`collisionShape`, filhos diretos ativos) com a transformação relativa ao corpo (sem escala; a escala vai na forma).
    private static func parts(of e: Entity, body g: GlobalTransform, _ world: inout World) -> [Part] {
        let inv = Transform2D(rotation: g.matrix.rotation, origin: g.matrix.origin).affineInverse
        var out: [Part] = []
        for k in world.children(of: e) {
            guard let cs = world.get(CollisionShape.self, for: k), !cs.disabled, let kg = world.get(GlobalTransform.self, for: k) else { continue }
            out.append(Part(shape: cs, local: inv * Transform2D(rotation: kg.matrix.rotation, origin: kg.matrix.origin), scale: kg.matrix.scale))
        }
        return out
    }

    /// Formas do corpo: a própria (se não for `none`) e as filhas.
    private static func instances(_ c: Collider, scale: SIMD2<Float>, parts: [Part]) -> [ShapeInstance] {
        var out: [ShapeInstance] = []
        func add(_ c: Collider, _ scale: SIMD2<Float>, _ local: Transform2D) {
            let at = local * Transform2D(origin: c.offset * scale)
            switch c.shape {
            case .none: break
            case .polygon:
                for tri in polygonTriangles(c.points, scale: scale) { out.append(ShapeInstance(ConvexPolygonShape(points: tri), transform: at)) }
            default: out.append(ShapeInstance(shape(c, scale: scale), transform: at))
            }
        }
        add(c, scale, Transform2D())
        for p in parts { add(p.shape.asCollider, p.scale, p.local) }
        return out
    }

    private static func area(_ c: Collider, scale: SIMD2<Float>) -> Float {
        let s = SIMD2(abs(scale.x), abs(scale.y))
        switch c.shape {
        case .box: return c.size.x * s.x * c.size.y * s.y
        case .circle: let r = c.radius * max(s.x, s.y); return Float.pi * r * r
        case .capsule: let r = c.radius * s.x; return Float.pi * r * r + 2 * r * max(c.size.y * s.y - 2 * r, 0)
        case .none: return 0
        case .polygon:
            guard let pts = PointList(text: c.points)?.points, pts.count >= 3 else { return 0 }
            var a: Float = 0
            for i in pts.indices { let q = pts[(i + 1) % pts.count]; a += pts[i].x * q.y - q.x * pts[i].y }
            return abs(a) / 2 * s.x * s.y
        }
    }

    private func make(_ c: Collider, _ rb: RigidBody?, _ g: GlobalTransform, parts: [Part]) -> CollisionObject {
        let scale = g.matrix.scale
        let mode: BodyMode = switch rb?.type { case .dynamic?: .rigid; case .kinematic?: .kinematic; default: .static }
        let body = space.addBody(mode, at: g.matrix.origin, rotation: g.matrix.rotation, shapes: Self.instances(c, scale: scale, parts: parts))
        body.layer = UInt32(truncatingIfNeeded: c.layers)
        body.mask = UInt32(truncatingIfNeeded: c.mask)
        if let rb {
            let area = Self.area(c, scale: scale) + parts.reduce(0) { $0 + Self.area($1.shape.asCollider, scale: $1.scale) }
            body.mass = max(rb.density * area / 10_000, 0.0001)
            body.friction = rb.friction
            body.bounce = rb.restitution
            body.linearDamp = rb.linearDamping
            body.angularDamp = rb.angularDamping
            body.gravityScale = rb.gravityScale
            body.lockRotation = rb.lockRotation
        }
        return body
    }

    /// Sincroniza o mundo com o `Space`, simula `dt` segundos e escreve de volta o resultado dos corpos dinâmicos.
    public func step(_ world: inout World, dt: Double) {
        TransformSystem.propagate(&world)
        var alive: Set<Entity> = []
        var found: [(Entity, Collider, RigidBody?, GlobalTransform)] = []
        world.forEach(Collider.self) { e, c in
            guard !c.isTrigger, let g = world.get(GlobalTransform.self, for: e) else { return }
            found.append((e, c, world.get(RigidBody.self, for: e), g))
        }
        var partsOf: [Entity: [Part]] = [:]
        let colliders = found
        for (e, _, _, g) in colliders { partsOf[e] = Self.parts(of: e, body: g, &world) }
        var characterAlive: Set<Entity> = []
        var pendingCharacters: [(Entity, Collider, CharacterController, GlobalTransform)] = []
        var characterParts: [Entity: [Part]] = [:]
        for (e, c, rb, g) in colliders {
            if rb == nil, let cc = world.get(CharacterController.self, for: e) {   // corpo de personagem: caminho próprio
                characterAlive.insert(e)
                pendingCharacters.append((e, c, cc, g))
                characterParts[e] = partsOf[e] ?? []
                continue
            }
            alive.insert(e)
            let sig = Signature(collider: c, body: rb, scale: g.matrix.scale, parts: partsOf[e] ?? [])
            if let entry = entries[e], entry.signature != sig {   // componente editado: recria o corpo
                space.removeBody(entry.body)
                entries[e] = nil
            }
            if var entry = entries[e] {
                let pos = g.matrix.origin, rot = g.matrix.rotation
                switch entry.body.mode {
                case .static, .kinematic:
                    entry.body.kinematicTarget = nil
                    entry.body.transform = Transform2D(rotation: rot, origin: pos)
                case .rigid:
                    if let w = entry.written, (w.position - pos).lengthSquared > 1e-6 || abs(w.rotation - rot) > 1e-5 {   // teleporte
                        entry.body.transform = Transform2D(rotation: rot, origin: pos)
                        entry.body.linearVelocity = .zero; entry.body.angularVelocity = 0
                        entry.body.wake()
                    }
                }
                entries[e] = entry
            } else {
                entries[e] = Entry(body: make(c, rb, g, parts: partsOf[e] ?? []), signature: sig, written: nil)
            }
        }
        for (e, ch) in characters where !characterAlive.contains(e) { space.removeBody(ch.body.body); characters[e] = nil }
        for (e, entry) in entries where !alive.contains(e) {
            space.removeBody(entry.body)
            entries[e] = nil
        }
        syncJoints(world)
        // personagens por último: enxergam plataformas e corpos já sincronizados neste passo (como `_physics_process` antes do servidor)
        for (e, c, cc, g) in pendingCharacters { syncCharacter(e, c, cc, g, parts: characterParts[e] ?? [], &world, dt: dt) }
        space.step(Float(dt))
        updateContacts()
        updateTriggers(&world)
        updateRayCasts(&world)
        updateShapeCasts(&world)
        // dinâmicos → Transform (do espaço do mundo para o do pai)
        for (e, var entry) in entries where entry.body.mode == .rigid {
            guard var t = world.get(Transform.self, for: e) else { continue }
            let worldPos = entry.body.transform.origin
            let worldRot = atan2(entry.body.transform.c0.y, entry.body.transform.c0.x)
            let parent = world.parent(of: e).flatMap { world.get(GlobalTransform.self, for: $0)?.matrix }
            if let p = parent {
                let inv = p.affineInverse
                t.position = inv.xform(worldPos)
                t.rotation = worldRot - p.rotation
            } else {
                t.position = worldPos
                t.rotation = worldRot
            }
            world.insert(t, to: e)
            entry.written = (worldPos, worldRot)
            entries[e] = entry
        }
        TransformSystem.propagate(&world)
        for (e, var entry) in entries where entry.body.mode == .rigid {
            if let g = world.get(GlobalTransform.self, for: e) { entry.written = (g.matrix.origin, g.matrix.rotation) }
            entries[e] = entry
        }
    }

    /// `Collider.isTrigger`: não colide, mas avisa quem entra e sai (camadas: `mask` do gatilho × `layers` dos corpos).
    private func updateTriggers(_ world: inout World) {
        events.removeAll(keepingCapacity: true)
        var seen: Set<Entity> = []
        var areas: [(Entity, Collider, GlobalTransform)] = []
        world.forEach(Collider.self) { e, c in
            if c.isTrigger, let g = world.get(GlobalTransform.self, for: e) { areas.append((e, c, g)) }
        }
        for (e, c, g) in areas {
            seen.insert(e)
            var t = triggers[e] ?? Trigger(shapes: [], transform: Transform2D(), mask: 0)
            t.shapes = Self.instances(c, scale: g.matrix.scale, parts: Self.parts(of: e, body: g, &world))
            t.transform = Transform2D(rotation: g.matrix.rotation, origin: g.matrix.origin)
            t.mask = UInt32(truncatingIfNeeded: c.mask)
            var hit: Set<Entity> = []
            for s in t.shapes { hit.formUnion(overlapShape(s.shape, t.transform * s.transform, mask: t.mask)) }
            let now = hit.filter { $0 != e }
            for other in now.subtracting(t.inside).sorted(by: { $0.index < $1.index }) { events.append(TriggerEvent(kind: .entered, trigger: e, other: other)) }
            for other in t.inside.subtracting(now).sorted(by: { $0.index < $1.index }) { events.append(TriggerEvent(kind: .exited, trigger: e, other: other)) }
            t.inside = now
            triggers[e] = t
        }
        for (e, t) in triggers where !seen.contains(e) {
            for other in t.inside.sorted(by: { $0.index < $1.index }) { events.append(TriggerEvent(kind: .exited, trigger: e, other: other)) }
            triggers[e] = nil
        }
    }

    /// `CharacterController` + `Collider`: aplica a configuração, roda `moveAndSlide` e escreve posição, velocidade e resultados.
    private func syncCharacter(_ e: Entity, _ c: Collider, _ cc: CharacterController, _ g: GlobalTransform, parts: [Part], _ world: inout World, dt: Double) {
        let sig = Signature(collider: c, body: nil, scale: g.matrix.scale, parts: parts)
        if let old = characters[e], old.signature != sig { space.removeBody(old.body.body); characters[e] = nil }
        let pos = g.matrix.origin, rot = g.matrix.rotation
        if characters[e] == nil {
            let cb = CharacterBody(space: space, at: pos, shapes: Self.instances(c, scale: g.matrix.scale, parts: parts))
            cb.body.layer = UInt32(truncatingIfNeeded: c.layers)
            cb.body.mask = UInt32(truncatingIfNeeded: c.mask)
            characters[e] = Character(body: cb, signature: sig, written: nil)
        }
        guard var ch = characters[e] else { return }
        let cb = ch.body
        // teleporte: o Transform foi mexido de fora desde que escrevemos
        if let w = ch.written, (w.position - pos).lengthSquared > 1e-6 || abs(w.rotation - rot) > 1e-5 {
            cb.body.transform = Transform2D(rotation: rot, origin: pos)
        } else if ch.written == nil {
            cb.body.transform = Transform2D(rotation: rot, origin: pos)
        }
        cb.velocity = cc.velocity
        cb.motionMode = cc.motionMode == .grounded ? .grounded : .floating
        cb.upDirection = cc.upDirection.normalized
        cb.floorMaxAngle = cc.floorMaxAngle
        cb.floorSnapLength = cc.floorSnapLength
        cb.floorStopOnSlope = cc.floorStopOnSlope
        cb.floorBlockOnWall = cc.floorBlockOnWall
        cb.floorConstantSpeed = cc.floorConstantSpeed
        cb.slideOnCeiling = cc.slideOnCeiling
        cb.maxSlides = cc.maxSlides
        cb.platformOnLeave = switch cc.platformOnLeave {
        case .addVelocity: .addVelocity
        case .addUpwardVelocity: .addUpwardVelocity
        case .doNothing: .doNothing
        }
        cb.wallMinSlideAngle = cc.wallMinSlideAngle
        space.settings.lastStep = Float(dt)
        cb.moveAndSlide(delta: Float(dt))
        // resultado → componentes
        var out = cc
        out.velocity = cb.velocity
        out.onFloor = cb.onFloor; out.onWall = cb.onWall; out.onCeiling = cb.onCeiling; out.floorNormal = cb.floorNormal
        world.insert(out, to: e)
        if var t = world.get(Transform.self, for: e) {
            let wp = cb.position
            if let p = world.parent(of: e).flatMap({ world.get(GlobalTransform.self, for: $0)?.matrix }) {
                t.position = p.affineInverse.xform(wp)
            } else {
                t.position = wp
            }
            world.insert(t, to: e)
        }
        TransformSystem.propagate(&world)
        if let ng = world.get(GlobalTransform.self, for: e) { ch.written = (ng.matrix.origin, ng.matrix.rotation) }
        characters[e] = ch
    }

    private func updateContacts() {
        contactEvents.removeAll(keepingCapacity: true)
        let owner = Dictionary(uniqueKeysWithValues: entries.map { ($0.value.body.id, $0.key) })
        var now: Set<[Int]> = []
        var impulses: [[Int]: Float] = [:]
        for p in space.touchingPairs() where owner[p.a] != nil && owner[p.b] != nil {
            now.insert([p.a, p.b]); impulses[[p.a, p.b]] = p.impulse
        }
        func entities(_ k: [Int]) -> (Entity, Entity)? {
            guard let x = owner[k[0]], let y = owner[k[1]] else { return nil }
            return x.index <= y.index ? (x, y) : (y, x)
        }
        for k in now.subtracting(touching).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            if let (x, y) = entities(k) { contactEvents.append(ContactEvent(kind: .began, a: x, b: y, impulse: impulses[k] ?? 0)) }
        }
        for k in touching.subtracting(now).sorted(by: { $0.lexicographicallyPrecedes($1) }) {
            if let (x, y) = entities(k) { contactEvents.append(ContactEvent(kind: .ended, a: x, b: y, impulse: 0)) }   // `nil` se um dos dois sumiu
        }
        touching = now
    }

    /// `rayCast`: dispara de `transform` até `target` e escreve o resultado no componente (só quando muda).
    private func updateRayCasts(_ world: inout World) {
        var work: [(Entity, RayCast, GlobalTransform)] = []
        world.forEach(RayCast.self) { e, r in work.append((e, r, world.get(GlobalTransform.self, for: e) ?? GlobalTransform())) }
        for (e, var r, g) in work {
            let from = g.matrix.origin, to = g.matrix.xform(r.target)
            // o próprio corpo da entidade não conta (o raio costuma sair de dentro dele); desligado = sem resultado
            let hit = r.enabled ? raycast(from: from, to: to, mask: UInt32(truncatingIfNeeded: r.mask), excluding: [e]) : nil
            let before = r
            r.isColliding = hit != nil
            r.collider = hit?.entity
            r.point = hit?.point ?? .zero
            r.normal = hit?.normal ?? .zero
            if r != before { world.insert(r, to: e) }
        }
    }

    /// `shapeCast`: amostra o trajeto da forma e, no primeiro contato, refina por bissecção.
    private func updateShapeCasts(_ world: inout World) {
        var work: [(Entity, ShapeCast, GlobalTransform)] = []
        world.forEach(ShapeCast.self) { e, c in if let g = world.get(GlobalTransform.self, for: e) { work.append((e, c, g)) } }
        for (e, var c, g) in work {
            let before = c
            c.isColliding = false; c.collider = nil; c.point = .zero; c.fraction = 1
            if c.enabled, c.shape != .none, c.shape != .polygon {
                var col = Collider(); col.shape = c.shape; col.size = c.size; col.radius = c.radius
                let shape = Self.shape(col, scale: g.matrix.scale)
                let from = g.matrix.origin, to = g.matrix.xform(c.target)
                let mask = UInt32(truncatingIfNeeded: c.mask)
                func hits(_ t: Float) -> [Entity] {
                    overlapShape(shape, Transform2D(rotation: g.matrix.rotation, origin: from + (to - from) * t), mask: mask).filter { $0 != e }
                }
                let length = (to - from).length
                let steps = min(max(Int((length / max(min(col.size.x, col.size.y, col.radius * 2, 16), 1)).rounded(.up)), 1), 64)
                for k in 0...steps {
                    let t = Float(k) / Float(steps)
                    guard let first = hits(t).first else { continue }
                    var lo = k == 0 ? 0 : Float(k - 1) / Float(steps), hi = t
                    if k > 0 { for _ in 0..<6 { let mid = (lo + hi) / 2; if hits(mid).isEmpty { lo = mid } else { hi = mid } } }
                    c.isColliding = true; c.collider = hits(hi).first ?? first
                    c.fraction = hi; c.point = from + (to - from) * hi
                    break
                }
            }
            if c != before { world.insert(c, to: e) }
        }
    }
}
