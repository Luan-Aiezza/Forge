// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

extension UISystem {
    /// Scroll bars, virtual joysticks, radio groups, color buttons and foldable groups. Call every step after `updateButtons`.
    public static func updateExtras(_ world: inout World, pointer: UIPointer?) {
        updateScrollBars(&world, pointer: pointer)
        updateJoysticks(&world, pointer: pointer)
        updateButtonGroups(&world)
        updateColorButtons(&world)
        updateFoldableGroups(&world)
    }

    private static func local(_ e: Entity, _ world: World, _ p: UIPointer) -> SIMD2<Float>? {
        guard let g = world.get(GlobalTransform.self, for: e) else { return nil }
        return g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
    }

    private static func updateScrollBars(_ world: inout World, pointer: UIPointer?) {
        var bars: [(Entity, ScrollBar)] = []
        world.forEach(ScrollBar.self) { e, b in bars.append((e, b)) }
        for (e, var b) in bars {
            b.changed = false
            if !isHidden(e, world), let p = pointer, let l = local(e, world, p) {
                let along = (b.vertical ? l.y : l.x) + (b.vertical ? b.size.y : b.size.x) / 2   // distance from the track start
                let across = abs(b.vertical ? l.x : l.y) <= (b.vertical ? b.size.x : b.size.y) / 2
                let thumb = b.thumb()
                let track = b.vertical ? b.size.y : b.size.x
                if p.justPressed, across, along >= 0, along <= track {
                    if along >= thumb.offset, along <= thumb.offset + thumb.length { b.dragging = true; b.grab = along - thumb.offset } else {
                        b.dragging = true; b.grab = thumb.length / 2   // click on the track: the thumb jumps under the pointer
                    }
                }
                if !p.down { b.dragging = false }
                if b.dragging {
                    let free = max(track - thumb.length, 0.0001)
                    let t = min(max((along - b.grab) / free, 0), 1)
                    let value = b.minValue + t * max(b.maxValue - b.minValue - b.page, 0)
                    if value != b.value { b.value = value; b.changed = true }
                }
            } else if pointer == nil { b.dragging = false }
            if b != world.get(ScrollBar.self, for: e) { world.insert(b, to: e) }
        }
    }

    private static func updateJoysticks(_ world: inout World, pointer: UIPointer?) {
        var sticks: [(Entity, VirtualJoystick)] = []
        world.forEach(VirtualJoystick.self) { e, j in sticks.append((e, j)) }
        for (e, var j) in sticks {
            if !isHidden(e, world), let p = pointer, let l = local(e, world, p) {
                if p.justPressed, l.length <= j.radius { j.active = true }
                if !p.down { j.active = false }
                if j.active {
                    var v = l / j.radius
                    if v.length > 1 { v /= v.length }
                    j.value = v.length < j.deadzone ? .zero : v
                } else { j.value = .zero }
            } else { j.active = false; j.value = .zero }
            if j != world.get(VirtualJoystick.self, for: e) { world.insert(j, to: e) }
        }
    }

    private static func updateButtonGroups(_ world: inout World) {
        var buttons: [(Entity, UIButton)] = []
        world.forEach(UIButton.self) { e, b in if !b.group.isEmpty { buttons.append((e, b)) } }
        var winner: [String: Entity] = [:]
        for (e, b) in buttons where b.isOn && b.pressed { winner[b.group] = e }   // the one clicked this step wins
        for (e, var b) in buttons {
            if let w = winner[b.group], w != e, b.isOn { b.isOn = false; world.insert(b, to: e) }
        }
        // several on without a click (loaded that way): keep the first
        var seen: Set<String> = Set(winner.keys)
        for (e, var b) in buttons.sorted(by: { $0.0.index < $1.0.index }) where b.isOn && winner[b.group] == nil {
            if seen.contains(b.group) { b.isOn = false; world.insert(b, to: e) } else { seen.insert(b.group) }
        }
    }

    private static func updateColorButtons(_ world: inout World) {
        var buttons: [(Entity, UIButton)] = []
        world.forEach(UIButton.self) { e, b in if b.style == .colorButton { buttons.append((e, b)) } }
        for (e, var b) in buttons {
            if b.pressed { b.isOpen.toggle() }
            if let picker = world.children(of: e).first(where: { world.get(ColorPicker.self, for: $0) != nil }), let cp = world.get(ColorPicker.self, for: picker) {
                b.swatch = SIMD4(cp.color.x, cp.color.y, cp.color.z, 1)
                var item = world.get(CanvasItem.self, for: picker) ?? CanvasItem()
                if item.visible != b.isOpen { item.visible = b.isOpen; world.insert(item, to: picker) }
                if var t = world.get(Transform.self, for: picker) {
                    let want = SIMD2(0, b.size.y / 2 + cp.size.y / 2 + 4)
                    if t.position != want { t.position = want; world.insert(t, to: picker) }
                }
            }
            if b != world.get(UIButton.self, for: e) { world.insert(b, to: e) }
        }
    }

    private static func updateFoldableGroups(_ world: inout World) {
        var folds: [(Entity, Foldable)] = []
        world.forEach(Foldable.self) { e, f in if !f.group.isEmpty { folds.append((e, f)) } }
        var opened: [String: Entity] = [:]
        for (e, f) in folds where f.changed && !f.folded { opened[f.group] = e }
        for (e, var f) in folds {
            if let o = opened[f.group], o != e, !f.folded { f.folded = true; world.insert(f, to: e) }
        }
    }
}
