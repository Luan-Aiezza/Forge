// Copyright © 2026 Luan Aiezza.

// swiftlint:disable file_length

import Foundation
import ForgeCore
import ForgeMath

/// Pointer (mouse/touch) in logical canvas pixels and in world coordinates.
public struct UIPointer: Equatable, Sendable {
    public var canvas: SIMD2<Float>
    public var world: SIMD2<Float>
    public var down: Bool
    /// The button was pressed this step (rising edge).
    public var justPressed: Bool
    /// Second click within 0.35 s and a few pixels of the first (selects the word in text fields).
    public var doubleClick: Bool
    public init(canvas: SIMD2<Float>, world: SIMD2<Float>, down: Bool, justPressed: Bool = false, doubleClick: Bool = false) {
        self.canvas = canvas; self.world = world; self.down = down; self.justPressed = justPressed; self.doubleClick = doubleClick
    }
}

public enum UISystem { // swiftlint:disable:this type_body_length
    /// Size of a UI node (or `nil` if it has none).
    public static func size(of e: Entity, in world: World) -> SIMD2<Float>? {
        if let b = world.get(UIButton.self, for: e) { return b.size }
        if let p = world.get(ProgressBar.self, for: e) { return p.size }
        if let f = world.get(LineEdit.self, for: e) { return f.size }
        if let s = world.get(Slider.self, for: e) { return s.size }
        if let t = world.get(TabContainer.self, for: e) { return t.size }
        if let s = world.get(SplitContainer.self, for: e) { return s.size }
        if let a = world.get(AspectContainer.self, for: e) { return a.size }
        if let n = world.get(GraphNode.self, for: e) { return n.size }
        if let g = world.get(GraphEdit.self, for: e) { return g.size }
        if let f = world.get(Foldable.self, for: e) { return f.folded ? SIMD2(f.size.x, f.headerHeight) : f.size }
        if let c = world.get(ColorPicker.self, for: e) { return c.size }
        if let s = world.get(SpinBox.self, for: e) { return s.size }
        if let n = world.get(NinePatch.self, for: e) { return n.size }
        if let c = world.get(UIContainer.self, for: e), c.size != .zero { return c.size }
        if let s = world.get(Sprite.self, for: e), s.size != .zero { return s.size }
        return nil
    }

    /// Positions the children of `container`s (inside out, for nested containers) and writes `container.size`.
    public static func layout(_ world: inout World) {
        var boxes: [(Entity, Int)] = []
        world.forEach(UIContainer.self) { e, _ in
            var depth = 0, cur = world.parent(of: e)
            while let c = cur, depth < 64 { depth += 1; cur = world.parent(of: c) }
            boxes.append((e, depth))
        }
        for (e, _) in boxes.sorted(by: { $0.1 > $1.1 }) {
            guard var box = world.get(UIContainer.self, for: e) else { continue }
            let kids = world.children(of: e).compactMap { k in size(of: k, in: world).map { (k, $0) } }
            guard !kids.isEmpty else { box.size = SIMD2(repeating: box.padding * 2); world.insert(box, to: e); continue }
            let pad = box.padding, sep = box.separation
            var placed: [(Entity, SIMD2<Float>, SIMD2<Float>)] = []   // child, center, size
            var total = SIMD2<Float>.zero
            switch box.layout {
            case .vertical, .horizontal:
                let v = box.layout == .vertical
                var cursor: Float = 0
                let cross = kids.map { v ? $0.1.x : $0.1.y }.max() ?? 0
                for (k, s) in kids {
                    let main = v ? s.y : s.x
                    let c = v ? SIMD2(pad + cross / 2, pad + cursor + main / 2) : SIMD2(pad + cursor + main / 2, pad + cross / 2)
                    placed.append((k, c, s)); cursor += main + sep
                }
                let mainTotal = max(cursor - sep, 0)
                total = v ? SIMD2(cross, mainTotal) : SIMD2(mainTotal, cross)
            case .center:   // `CenterContainer`: all children centered in the same area (the largest's)
                let w = kids.map(\.1.x).max() ?? 0, h = kids.map(\.1.y).max() ?? 0
                for (k, s) in kids { placed.append((k, SIMD2(pad + w / 2, pad + h / 2), s)) }
                total = SIMD2(w, h)
            case .flow:   // `HFlowContainer`: rows that wrap at `wrapWidth`
                var x: Float = 0, y: Float = 0, rowH: Float = 0, maxX: Float = 0
                for (k, s) in kids {
                    if x > 0, x + s.x > box.wrapWidth { x = 0; y += rowH + sep; rowH = 0 }
                    placed.append((k, SIMD2(pad + x + s.x / 2, pad + y + s.y / 2), s))
                    x += s.x + sep; rowH = max(rowH, s.y); maxX = max(maxX, x - sep)
                }
                total = SIMD2(maxX, y + rowH)
            case .flowVertical:   // `VFlowContainer`: columns that break at `wrapWidth` (used as the height limit)
                var x: Float = 0, y: Float = 0, colW: Float = 0, maxY: Float = 0
                for (k, s) in kids {
                    if y > 0, y + s.y > box.wrapWidth { y = 0; x += colW + sep; colW = 0 }
                    placed.append((k, SIMD2(pad + x + s.x / 2, pad + y + s.y / 2), s))
                    y += s.y + sep; colW = max(colW, s.x); maxY = max(maxY, y - sep)
                }
                total = SIMD2(x + colW, maxY)
            case .grid:
                let cols = max(box.columns, 1)
                let rows = (kids.count + cols - 1) / cols
                var colW = [Float](repeating: 0, count: cols), rowH = [Float](repeating: 0, count: rows)
                for (i, (_, s)) in kids.enumerated() { colW[i % cols] = max(colW[i % cols], s.x); rowH[i / cols] = max(rowH[i / cols], s.y) }
                for (i, (k, s)) in kids.enumerated() {
                    let x = colW[..<(i % cols)].reduce(0, +) + Float(i % cols) * sep
                    let y = rowH[..<(i / cols)].reduce(0, +) + Float(i / cols) * sep
                    placed.append((k, SIMD2(pad + x + colW[i % cols] / 2, pad + y + rowH[i / cols] / 2), s))
                }
                total = SIMD2(colW.reduce(0, +) + sep * Float(cols - 1), rowH.reduce(0, +) + sep * Float(rows - 1))
            }
            for (k, c, _) in placed {
                guard var t = world.get(Transform.self, for: k), t.position != c else { continue }
                t.position = c; world.insert(t, to: k)
            }
            box.size = total + SIMD2(repeating: pad * 2)
            world.insert(box, to: e)
        }
    }

    /// Text a field should show for an `optionButton`/button: the chosen line or `text`.
    public static func caption(_ b: UIButton) -> String {
        guard b.style == .optionButton else { return b.text }
        let lines = b.options.split(separator: "\n", omittingEmptySubsequences: false)
        return lines.isEmpty ? b.text : String(lines[min(max(b.selected, 0), lines.count - 1)])
    }

    /// Scrolling: `wheel` is the wheel's vertical offset this step (positive = scroll down).
    public static func updateScroll(_ world: inout World, pointer: UIPointer?, wheel: Float) {
        var boxes: [(Entity, ScrollContainer)] = []
        world.forEach(ScrollContainer.self) { e, s in boxes.append((e, s)) }
        for (e, var s) in boxes {
            if isHidden(e, world) { continue }
            guard let content = world.children(of: e).first else { continue }
            if wheel != 0, let p = pointer, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                if abs(local.x) <= s.size.x / 2, abs(local.y) <= s.size.y / 2 { s.scroll.y += wheel * s.wheelStep }
            }
            let contentSize = size(of: content, in: world) ?? .zero
            s.scroll = SIMD2(min(max(s.scroll.x, 0), max(contentSize.x - s.size.x, 0)), min(max(s.scroll.y, 0), max(contentSize.y - s.size.y, 0)))
            if var t = world.get(Transform.self, for: content) {
                let want = -s.size / 2 - s.scroll   // the content's top-left corner lands on the box's
                if t.position != want { t.position = want; world.insert(t, to: content) }
            }
            if s != world.get(ScrollContainer.self, for: e) { world.insert(s, to: e) }
        }
    }

    /// A visible row of an `itemList`: item index, indentation, whether it has children and whether it is folded.
    public struct Row: Equatable {
        public var index: Int; public var depth: Int; public var text: String; public var hasChildren: Bool; public var isCollapsed: Bool
        /// The item's cells (`|`) and icon (`@path`); `text` is the first cell.
        public var cells: [String] = []; public var icon: String?
    }

    /// Visible rows (respecting folds when `tree`), excluding those above `scrollRow`.
    public static func rows(of l: ItemList) -> [Row] {
        let lines = l.items.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        func depth(_ s: String) -> Int {
            var n = 0
            for ch in s { if ch == "\t" { n += 2 } else if ch == " " { n += 1 } else { break } }
            return n / 2
        }
        let collapsed = Set(l.collapsed.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
        var out: [Row] = []
        var hideBelow: Int?
        for (i, line) in lines.enumerated() {
            let d = l.tree ? depth(line) : 0
            if let h = hideBelow { if d > h { continue } else { hideBelow = nil } }
            let has = l.tree && i + 1 < lines.count && depth(lines[i + 1]) > d
            let isCollapsed = has && collapsed.contains(i)
            if isCollapsed { hideBelow = d }
            var body = line.trimmingCharacters(in: .whitespaces)
            var icon: String?
            if body.hasPrefix("@") {
                let end = body.firstIndex(of: " ") ?? body.endIndex
                icon = String(body[body.index(after: body.startIndex)..<end])
                body = end == body.endIndex ? "" : String(body[body.index(after: end)...])
            }
            let cells = l.columns > 1 ? body.split(separator: "|", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) } : [body]
            out.append(Row(index: i, depth: d, text: cells.first ?? "", hasChildren: has, isCollapsed: isCollapsed, cells: cells, icon: icon))
        }
        return Array(out.dropFirst(min(max(l.scrollRow, 0), max(out.count - 1, 0))))
    }

    /// Clicks, hover and scrolling of lists/trees. `wheel`: wheel offset this step (positive = down).
    public static func updateLists(_ world: inout World, pointer: UIPointer?, wheel: Float) {
        var lists: [(Entity, ItemList)] = []
        world.forEach(ItemList.self) { e, l in lists.append((e, l)) }
        for (e, var l) in lists {
            if isHidden(e, world) { continue }
            l.activated = false
            l.hoverRow = -1
            if let p = pointer, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                if abs(local.x) <= l.size.x / 2, abs(local.y) <= l.size.y / 2 {
                    let visible = Int(l.size.y / l.rowHeight)
                    if wheel != 0 {
                        let total = rows(of: { var c = l; c.scrollRow = 0; return c }()).count
                        l.scrollRow = min(max(l.scrollRow + Int(wheel.rounded(.awayFromZero)), 0), max(total - visible, 0))
                    }
                    let all = rows(of: l)
                    let r = Int((local.y + l.size.y / 2) / l.rowHeight)
                    if r >= 0, r < min(visible, all.count) {
                        l.hoverRow = all[r].index
                        if p.justPressed {
                            let arrowEnd = -l.size.x / 2 + Float(all[r].depth) * 16 + 16
                            if all[r].hasChildren && local.x < arrowEnd {
                                var set = Set(l.collapsed.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) })
                                if set.contains(all[r].index) { set.remove(all[r].index) } else { set.insert(all[r].index) }
                                l.collapsed = set.sorted().map(String.init).joined(separator: ",")
                            } else {
                                l.selected = all[r].index
                                l.activated = true
                            }
                        }
                    }
                }
            }
            if l != world.get(ItemList.self, for: e) { world.insert(l, to: e) }
        }
    }

    /// Applies the nearest ancestor's `uiTheme` to each control (overwrites colors and font).
    public static func applyThemes(_ world: inout World) {
        var themed: [(Entity, UITheme)] = []
        world.forEach(UITheme.self) { e, t in themed.append((e, t)) }
        guard !themed.isEmpty else { return }
        func theme(for e: Entity) -> UITheme? {
            var cur = world.parent(of: e), n = 0
            while let c = cur, n < 256 { if let t = world.get(UITheme.self, for: c) { return t }; cur = world.parent(of: c); n += 1 }
            return nil
        }
        for (e, _) in themed {
            var stack = world.children(of: e)
            var visited = 0
            while let k = stack.popLast(), visited < 100_000 {
                visited += 1
                stack.append(contentsOf: world.children(of: k))
                guard let t = theme(for: k) else { continue }
                if var b = world.get(UIButton.self, for: k) {
                    let old = b
                    b.normalColor = t.normalColor; b.hoverColor = t.hoverColor; b.pressedColor = t.pressedColor; b.textColor = t.textColor
                    b.font = t.font; b.fontSize = t.fontSize
                    if b != old { world.insert(b, to: k) }
                }
                if var p = world.get(ProgressBar.self, for: k) {
                    let old = p; p.fillColor = t.accentColor; p.backColor = t.backColor
                    if p != old { world.insert(p, to: k) }
                }
                if var f = world.get(LineEdit.self, for: k) {
                    let old = f; f.backColor = t.backColor; f.textColor = t.textColor; f.font = t.font; f.fontSize = t.fontSize
                    if f != old { world.insert(f, to: k) }
                }
                if var l = world.get(ItemList.self, for: k) {
                    let old = l; l.backColor = t.backColor; l.selectColor = t.accentColor; l.hoverColor = t.hoverColor; l.textColor = t.textColor
                    l.font = t.font; l.fontSize = t.fontSize
                    if l != old { world.insert(l, to: k) }
                }
            }
        }
    }

    /// Keyboard focus among buttons: `step` = +1 (Tab) / −1 (Shift+Tab) / 0; `activate` (Enter/Space) triggers the focused one like a click.
    /// Order is entity creation order. Call **after** `updateButtons`.
    public static func updateFocus(_ world: inout World, step: Int, activate: Bool, direction: SIMD2<Int> = .zero) {
        var order: [(Entity, UIButton)] = []
        world.forEach(UIButton.self) { e, b in if !b.disabled, !isHidden(e, world) { order.append((e, b)) } }
        order.sort { $0.0.index < $1.0.index }
        guard !order.isEmpty else { return }
        var current = order.firstIndex { $0.1.focused }
        if step != 0 {
            current = current.map { ($0 + step + order.count) % order.count } ?? (step > 0 ? 0 : order.count - 1)
        } else if direction != .zero, let from = current, let origin = world.get(GlobalTransform.self, for: order[from].0)?.matrix.origin {
            // arrow: the nearest button in the half-plane of the direction (lateral deviation counts double); with no candidate, focus stays
            let dir = SIMD2<Float>(Float(direction.x), Float(direction.y))
            var best: (Int, Float)?
            for (i, item) in order.enumerated() where i != from {
                guard let c = world.get(GlobalTransform.self, for: item.0)?.matrix.origin else { continue }
                let d = c - origin
                let along = d.x * dir.x + d.y * dir.y
                let across = abs(d.x * dir.y - d.y * dir.x)
                guard along > 0.001 else { continue }
                let score = along + 2 * across
                if best == nil || score < best!.1 { best = (i, score) }
            }
            if let b = best { current = b.0 }
        }
        for (i, (e, var b)) in order.enumerated() {
            let wants = i == current
            var changed = false
            if b.focused != wants { b.focused = wants; changed = true }
            if wants && activate && !b.disabled {
                b.pressed = true
                if b.toggle || b.style == .checkBox { b.isOn.toggle() }
                if b.style == .optionButton {
                    let n = b.options.split(separator: "\n", omittingEmptySubsequences: false).count
                    if n > 0 { b.selected = (min(max(b.selected, 0), n - 1) + 1) % n }
                }
                changed = true
            }
            if changed { world.insert(b, to: e) }
        }
    }

    private static func snapped(_ v: Float, _ lo: Float, _ hi: Float, _ step: Float) -> Float {
        let s = step > 0 ? lo + ((v - lo) / step).rounded() * step : v
        return min(max(s, lo), hi)
    }

    /// Sliders (drag) and SpinBoxes (arrows). `pointer.justPressed` starts the drag/click; release ends it.
    public static func updateRanges(_ world: inout World, pointer: UIPointer?) {
        var sliders: [(Entity, Slider)] = []
        world.forEach(Slider.self) { e, s in sliders.append((e, s)) }
        for (e, var s) in sliders {
            if isHidden(e, world) { continue }
            s.changed = false
            if let p = pointer, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                if p.justPressed, abs(local.x) <= s.size.x / 2, abs(local.y) <= s.size.y / 2 { s.dragging = true }
                if !p.down { s.dragging = false }
                if s.dragging {
                    let t = s.vertical ? 0.5 - local.y / s.size.y : local.x / s.size.x + 0.5   // vertical: bottom = minimum
                    let v = snapped(s.minValue + min(max(t, 0), 1) * (s.maxValue - s.minValue), s.minValue, s.maxValue, s.step)
                    if v != s.value { s.value = v; s.changed = true }
                }
            } else if pointer == nil { s.dragging = false }
            if s != world.get(Slider.self, for: e) { world.insert(s, to: e) }
        }
        var boxes: [(Entity, SpinBox)] = []
        world.forEach(SpinBox.self) { e, b in boxes.append((e, b)) }
        for (e, var b) in boxes {
            if isHidden(e, world) { continue }
            b.changed = false
            if let p = pointer, p.justPressed, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                let arrows = b.size.x / 2 - min(b.size.y, 24)   // arrow strip on the right
                if abs(local.y) <= b.size.y / 2, local.x >= arrows, local.x <= b.size.x / 2 {
                    let v = snapped(b.value + (local.y < 0 ? b.step : -b.step), b.minValue, b.maxValue, 0)
                    if v != b.value { b.value = v; b.changed = true }
                }
            }
            if b != world.get(SpinBox.self, for: e) { world.insert(b, to: e) }
        }
    }

    /// `aspectContainer` (first child scaled to fit) and `foldable` (clicking the title folds/unfolds and hides the children).
    public static func updateAspectAndFoldables(_ world: inout World, pointer: UIPointer?) {
        var aspects: [(Entity, AspectContainer)] = []
        world.forEach(AspectContainer.self) { e, a in aspects.append((e, a)) }
        for (e, a) in aspects {
            guard let child = world.children(of: e).first, let cs = size(of: child, in: world), cs.x > 0, cs.y > 0, var t = world.get(Transform.self, for: child) else { continue }
            var target = SIMD2(a.size.x, a.size.x / a.ratio)
            if target.y > a.size.y { target = SIMD2(a.size.y * a.ratio, a.size.y) }
            let scale = SIMD2(target.x / cs.x, target.y / cs.y)
            if t.scale != scale || t.position != .zero { t.scale = scale; t.position = .zero; world.insert(t, to: child) }
        }
        var folds: [(Entity, Foldable)] = []
        world.forEach(Foldable.self) { e, f in folds.append((e, f)) }
        for (e, var f) in folds {
            f.changed = false
            if !isHidden(e, world), let p = pointer, p.justPressed, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                let top = -(f.folded ? f.headerHeight : f.size.y) / 2
                if abs(local.x) <= f.size.x / 2, local.y >= top, local.y <= top + f.headerHeight { f.folded.toggle(); f.changed = true }
            }
            for k in world.children(of: e) {
                var v = world.get(CanvasItem.self, for: k) ?? CanvasItem()
                if v.visible == f.folded { v.visible = !f.folded; world.insert(v, to: k) }
            }
            if f != world.get(Foldable.self, for: e) { world.insert(f, to: e) }
        }
    }

    /// Splitters: dragging the bar changes `ratio`; the first two children are positioned in the parts.
    public static func updateSplits(_ world: inout World, pointer: UIPointer?) {
        var splits: [(Entity, SplitContainer)] = []
        world.forEach(SplitContainer.self) { e, s in splits.append((e, s)) }
        for (e, var s) in splits {
            if isHidden(e, world) { continue }
            let axis = s.vertical ? 1 : 0
            let total = s.size[axis] - s.dividerWidth
            if let p = pointer, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                let pos = local + s.size / 2   // origin at the box's top-left corner
                if p.justPressed, pos.x >= 0, pos.y >= 0, pos.x <= s.size.x, pos.y <= s.size.y {
                    let start = total * s.ratio
                    s.dragging = pos[axis] >= start - 2 && pos[axis] <= start + s.dividerWidth + 2
                }
                if !p.down { s.dragging = false }
                if s.dragging, total > 0 { s.ratio = min(max((pos[axis] - s.dividerWidth / 2) / total, 0), 1) }
            } else if pointer == nil { s.dragging = false }
            let firstLen = total * s.ratio, secondLen = total - firstLen
            let kids = world.children(of: e).prefix(2)
            for (i, k) in kids.enumerated() {
                let along = i == 0 ? firstLen / 2 : firstLen + s.dividerWidth + secondLen / 2
                let across = s.size[1 - axis] / 2
                let center = s.vertical ? SIMD2(across, along) : SIMD2(along, across)
                if var t = world.get(Transform.self, for: k), t.position != center - s.size / 2 {
                    t.position = center - s.size / 2   // relative to the entity's center
                    world.insert(t, to: k)
                }
            }
            if s != world.get(SplitContainer.self, for: e) { world.insert(s, to: e) }
        }
    }

    /// `canvasItem.visible = false` on the entity or any ancestor.
    public static func isHidden(_ e: Entity, _ world: World) -> Bool {
        var cur: Entity? = e, n = 0
        while let c = cur, n < 256 {
            if let v = world.get(CanvasItem.self, for: c), !v.visible { return true }
            cur = world.parent(of: c); n += 1
        }
        return false
    }

    /// All hidden entities (with descendants).
    public static func hiddenSet(_ world: World) -> Set<Entity> {
        var roots: [Entity] = []
        world.forEach(CanvasItem.self) { e, v in if !v.visible { roots.append(e) } }
        guard !roots.isEmpty else { return [] }
        var w = world
        var out = Set<Entity>(), stack = roots
        while let e = stack.popLast(), out.count < 1_000_000 { if out.insert(e).inserted { stack.append(contentsOf: w.children(of: e)) } }
        return out
    }

    /// Tabs and color pickers. `tabContainer` pages (direct children) are visible only on the current tab (`canvasItem`).
    public static func updateTabsAndColors(_ world: inout World, pointer: UIPointer?) {
        var tabs: [(Entity, TabContainer)] = []
        world.forEach(TabContainer.self) { e, t in tabs.append((e, t)) }
        for (e, var t) in tabs {
            t.changed = false
            let names = t.tabs.split(separator: "\n", omittingEmptySubsequences: false)
            if let p = pointer, p.justPressed, !names.isEmpty, let g = world.get(GlobalTransform.self, for: e), !isHidden(e, world) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                let top = -t.size.y / 2
                if local.y >= top, local.y <= top + t.tabHeight, abs(local.x) <= t.size.x / 2 {
                    let i = min(max(Int((local.x + t.size.x / 2) / (t.size.x / Float(names.count))), 0), names.count - 1)
                    if i != t.current { t.current = i; t.changed = true }
                }
            }
            t.current = min(max(t.current, 0), max(names.count - 1, 0))
            for (i, page) in world.children(of: e).enumerated() {
                let want = i == t.current
                var v = world.get(CanvasItem.self, for: page) ?? CanvasItem()
                if v.visible != want {
                    v.visible = want
                    world.insert(v, to: page)
                }
            }
            if t != world.get(TabContainer.self, for: e) { world.insert(t, to: e) }
        }
        var pickers: [(Entity, ColorPicker)] = []
        world.forEach(ColorPicker.self) { e, c in pickers.append((e, c)) }
        for (e, var c) in pickers {
            c.changed = false
            if let p = pointer, let g = world.get(GlobalTransform.self, for: e), !isHidden(e, world) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                if p.justPressed, abs(local.x) <= c.size.x / 2 {
                    c.dragging = (0..<4).first { let r = c.barRect($0); return local.y >= r.y && local.y < r.y + r.height } ?? -1
                }
                if !p.down { c.dragging = -1 }
                if c.dragging >= 0 {
                    let v = min(max(local.x / c.size.x + 0.5, 0), 1)
                    var next = c.color
                    next[c.dragging] = v
                    if next != c.color { c.color = next; c.changed = true }
                }
            } else if pointer == nil { c.dragging = -1 }
            if c != world.get(ColorPicker.self, for: e) { world.insert(c, to: e) }
        }
    }

    public static func hasFocusedField(_ world: World) -> Bool {
        var any = false
        world.forEach(LineEdit.self) { _, f in if f.focused && f.editable { any = true } }
        return any
    }

    /// Effective caret position (0…n).
    public static func caretIndex(_ f: LineEdit) -> Int { f.caret < 0 ? f.text.count : min(f.caret, f.text.count) }
    /// Selection (start, end) in characters, or `nil`.
    public static func selection(_ f: LineEdit) -> (Int, Int)? {
        guard f.anchor >= 0 else { return nil }
        let a = min(f.anchor, f.text.count), c = caretIndex(f)
        return a == c ? nil : (min(a, c), max(a, c))
    }

    /// Text field editing. `typed`: text typed this step; `backspaces`/`enters`/`deletes`: key presses; `moves`: arrows
    /// (−1 left, +1 right); `extend` (Shift) extends the selection; `home`/`end` move to the extremes; `selectAll` selects everything.
    /// A click inside the field focuses it and puts the caret at the end. Typing or deleting with a selection replaces it.
    /// `caretAt(field, x)` converts the pointer x (in pixels, from the left edge of the text) into a character index — the renderer measures the
    /// text; without it a click puts the caret at the end. `copy`/`cut` request the selected text, returned for the caller to put on the
    /// clipboard (`cut` also deletes it); paste = include the text in `typed`.
    @discardableResult
    public static func updateLineEdits( // swiftlint:disable:this cyclomatic_complexity
        _ world: inout World, pointer: UIPointer?, typed: String, backspaces: Int, enters: Int,
        moves: Int = 0, extend: Bool = false, home: Bool = false, end: Bool = false, selectAll: Bool = false, deletes: Int = 0,
        copy: Bool = false, cut: Bool = false, caretAt: ((LineEdit, Float) -> Int)? = nil
    ) -> String? {
        var copied: String?
        var fields: [(Entity, LineEdit)] = []
        world.forEach(LineEdit.self) { e, f in fields.append((e, f)) }
        for (e, var f) in fields {
            if isHidden(e, world) { continue }
            f.submitted = false
            if let p = pointer, p.down, let g = world.get(GlobalTransform.self, for: e) {
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                let inside = f.editable && abs(local.x) <= f.size.x / 2 && abs(local.y) <= f.size.y / 2
                if inside && !f.focused { f.caret = -1; f.anchor = -1 }
                let index = caretAt.map { min(max($0(f, local.x - (-f.size.x / 2 + 6)), 0), f.text.count) }
                if p.justPressed && inside {   // starts mouse selection
                    f.selecting = true
                    if let i = index { f.caret = i >= f.text.count ? -1 : i; f.anchor = i }
                    if p.doubleClick, let i = index {   // double click: the word under the cursor
                        let chars = Array(f.text)
                        func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber || c == "_" }
                        var lo = min(i, chars.count), hi = lo
                        if lo < chars.count, !isWord(chars[lo]), lo > 0, isWord(chars[lo - 1]) { lo -= 1; hi = lo }
                        if lo < chars.count, isWord(chars[lo]) {
                            while lo > 0, isWord(chars[lo - 1]) { lo -= 1 }
                            hi = lo
                            while hi < chars.count, isWord(chars[hi]) { hi += 1 }
                        }
                        f.anchor = lo; f.caret = hi >= chars.count ? -1 : hi
                    }
                } else if f.selecting, let i = index {   // drag: the caret follows the pointer (even outside the field)
                    f.caret = i >= f.text.count ? -1 : i
                }
                if p.justPressed || !f.selecting { f.focused = inside }
            }
            if let p = pointer, !p.down, f.selecting {
                f.selecting = false
                if f.anchor >= 0, f.anchor == caretIndex(f) { f.anchor = -1 }
            }
            if f.focused && f.editable {
                var chars = Array(f.text)
                var c = caretIndex(f)
                // navigation
                var target = c
                if moves != 0 { target = min(max(c + moves, 0), chars.count) }
                if home { target = 0 }
                if end { target = chars.count }
                if target != c || selectAll {
                    if selectAll { f.anchor = 0; c = chars.count } else {
                        if extend { if f.anchor < 0 { f.anchor = c } } else if let sel = selection(f), moves != 0, !home, !end {
                            target = moves < 0 ? sel.0 : sel.1   // without Shift, the arrow collapses the selection to its edge
                            f.anchor = -1
                        } else { f.anchor = -1 }
                        c = target
                    }
                    f.caret = c
                }
                if copy || cut, let sel = selection(f) {
                    copied = String(chars[sel.0..<sel.1])
                }
                // editing
                func removeSelection() -> Bool {
                    guard let sel = selection(f) else { return false }
                    chars.removeSubrange(sel.0..<sel.1); c = sel.0; f.anchor = -1
                    return true
                }
                for ch in typed where f.multiline || (ch != "\n" && ch != "\r") {
                    _ = removeSelection()
                    guard f.maxLength == 0 || chars.count < f.maxLength else { continue }
                    chars.insert(ch, at: c); c += 1
                }
                for _ in 0..<max(backspaces, 0) where !removeSelection() && c > 0 { chars.remove(at: c - 1); c -= 1 }
                for _ in 0..<max(deletes, 0) where !removeSelection() && c < chars.count { chars.remove(at: c) }
                if cut { _ = removeSelection() }
                if enters > 0 {
                    if f.multiline {
                        _ = removeSelection()
                        if f.maxLength == 0 || chars.count < f.maxLength { chars.insert("\n", at: c); c += 1 }
                    } else { f.submitted = true }
                }
                if typed.isEmpty && backspaces == 0 && deletes == 0 && enters == 0 && !cut { c = min(caretIndex(f), chars.count) }
                f.text = String(chars)
                f.caret = c >= chars.count ? -1 : c
                if f.caret == -1 && f.anchor >= chars.count { f.anchor = -1 }
            }
            if f != world.get(LineEdit.self, for: e) { world.insert(f, to: e) }
        }
        return copied
    }

    /// Button interaction. `pointer`: current pointer (or `nil` without mouse/touch). Call every fixed step, after layout and
    /// `TransformSystem.propagate`. Buttons under a `canvasLayer` are tested in canvas pixels; the rest in world coordinates.
    public static func updateButtons(_ world: inout World, pointer: UIPointer?) {
        var buttons: [(Entity, UIButton)] = []
        world.forEach(UIButton.self) { e, b in if !isHidden(e, world) { buttons.append((e, b)) } }
        var menuChosen: Set<Entity> = []
        // `menuButton`: opens/closes and chooses on the click's rising edge (the open list captures the click)
        if let p = pointer, p.justPressed {
            for (e, var b) in buttons where b.style == .menuButton && !b.disabled {
                guard let g = world.get(GlobalTransform.self, for: e) else { continue }
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                let onButton = abs(local.x) <= b.size.x / 2 && abs(local.y) <= b.size.y / 2
                let rows = b.options.split(separator: "\n", omittingEmptySubsequences: false).count
                var open = b.isOpen
                var chosen: Int?
                if b.isOpen, abs(local.x) <= b.size.x / 2, local.y > b.size.y / 2, local.y < b.size.y / 2 + Float(rows) * b.size.y {
                    chosen = Int((local.y - b.size.y / 2) / b.size.y); open = false
                } else if onButton { open.toggle() } else { open = false }
                if open != b.isOpen || chosen != nil {
                    b.isOpen = open
                    if let c = chosen { b.selected = c; b.pressed = true; menuChosen.insert(e) }
                    world.insert(b, to: e)
                }
            }
            buttons = []
            world.forEach(UIButton.self) { e, b in if !isHidden(e, world) { buttons.append((e, b)) } }
        }
        // topmost wins: the highest layer/z gets the click (one button at a time)
        var hovered: Entity?
        if let p = pointer {
            for (e, b) in buttons where !b.disabled {
                guard let g = world.get(GlobalTransform.self, for: e) else { continue }
                let local = g.matrix.affineInverse.xform(isInCanvas(e, world) ? p.canvas : p.world)
                guard abs(local.x) <= b.size.x / 2, abs(local.y) <= b.size.y / 2 else { continue }
                if let h = hovered, let hb = world.get(UIButton.self, for: h), (hb.layer, hb.z) > (b.layer, b.z) { continue }
                hovered = e
            }
        }
        for (e, var b) in buttons {
            let isHover = e == hovered && !b.disabled
            let wasDown = b.down
            b.hover = isHover
            let pointerDown = pointer?.down ?? false
            b.down = isHover && pointerDown
            b.pressed = b.style == .menuButton ? menuChosen.contains(e) : wasDown && isHover && !pointerDown   // released over the button after pressing it
            if b.pressed {
                if b.toggle || b.style == .checkBox { b.isOn.toggle() }
                if b.style == .optionButton {
                    let n = b.options.split(separator: "\n", omittingEmptySubsequences: false).count
                    if n > 0 { b.selected = (min(max(b.selected, 0), n - 1) + 1) % n }
                }
            }
            if b.disabled { b.hover = false; b.down = false; b.pressed = false }
            if b != world.get(UIButton.self, for: e) { world.insert(b, to: e) }
        }
    }

    static func isInCanvas(_ e: Entity, _ world: World) -> Bool {
        var cur: Entity? = e, n = 0
        while let c = cur, n < 256 { if world.get(CanvasLayer.self, for: c) != nil { return true }; cur = world.parent(of: c); n += 1 }
        return false
    }
}
