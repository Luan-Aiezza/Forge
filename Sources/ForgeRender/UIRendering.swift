// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath
import ForgeScene

extension SceneRenderer {
    // Emits boxes (tinted white texture), textures and text for UI widgets; nil if the entity is not UI.
    // swiftlint:disable:next function_body_length cyclomatic_complexity
    func emitUI(_ world: World, _ e: Entity, _ m: Transform2D, white: inout Int?, stats: inout Stats) -> [(SpriteInstance, SpriteState, Int32, Int16)]? {
        let button = world.get(UIButton.self, for: e), bar = world.get(ProgressBar.self, for: e), field = world.get(LineEdit.self, for: e)
        let list = world.get(ItemList.self, for: e)
        let rich = world.get(RichText.self, for: e), box = world.get(UIContainer.self, for: e), split = world.get(SplitContainer.self, for: e)
        let tabs = world.get(TabContainer.self, for: e), picker = world.get(ColorPicker.self, for: e)
        let slider = world.get(Slider.self, for: e), spin = world.get(SpinBox.self, for: e), patch = world.get(NinePatch.self, for: e)
        let widgets = button != nil || bar != nil || field != nil || list != nil || slider != nil || spin != nil || patch != nil
        let bar2 = world.get(ScrollBar.self, for: e), refRect = world.get(ReferenceRect.self, for: e), joystick = world.get(VirtualJoystick.self, for: e)
        let fold = world.get(Foldable.self, for: e), graph = world.get(GraphEdit.self, for: e), graphNode = world.get(GraphNode.self, for: e)
        let containers = tabs != nil || picker != nil || rich != nil || (box?.background.w ?? 0) > 0 || split != nil || fold != nil || graph != nil || graphNode != nil
            || bar2 != nil || refRect != nil || joystick != nil
        guard widgets || containers else { return nil }
        if white == nil { white = sprites.makeTexture(width: 1, height: 1, rgba: [255, 255, 255, 255]) }
        let tex = white!
        func quad(_ rect: SIMD4<Float>, _ color: SIMD4<Float>, layer: Int, z: Int, texture: Int? = nil) -> (SpriteInstance, SpriteState, Int32, Int16) {
            var inst = SpriteInstance()
            inst.worldX = m.x; inst.worldY = m.y; inst.worldOrigin = m.origin
            inst.dstRect = rect; inst.srcRect = SIMD4(0, 0, 1, 1); inst.modulation = color
            return (inst, SpriteState(texture: texture ?? tex, blend: .mix, filter: .nearest), Int32(clamping: layer), Int16(clamping: z))
        }
        var out: [(SpriteInstance, SpriteState, Int32, Int16)] = []
        func label( // swiftlint:disable:this function_parameter_count
            _ s: String, font: AssetRef, size: Float, color: SIMD4<Float>, align: TextAlign, at p: SIMD2<Float>, layer: Int, z: Int, italic: Bool = false) {
            var t = Text()
            t.text = s; t.font = font; t.size = size; t.color = color; t.align = align; t.layer = layer; t.z = z
            let slant = italic ? Transform2D(x: SIMD2(1, 0), y: SIMD2(-0.2, 1), origin: SIMD2(0.2 * size, 0)) : Transform2D()   // skew around the baseline
            text.emit(t, m * Transform2D().translated(p) * slant, sprites: sprites) { inst, state in out.append((inst, state, Int32(clamping: layer), Int16(clamping: z))) }
        }
        if let b = button {
            let color = b.disabled ? b.disabledColor : (b.down || (b.toggle && b.isOn) ? b.pressedColor : (b.hover ? b.hoverColor : b.normalColor))
            let half = b.size / 2
            switch b.style {
            case .checkBox:
                let box = min(b.size.y, 20)
                out.append(quad(SIMD4(-half.x, -box / 2, box, box), color, layer: b.layer, z: b.z))
                if b.isOn { out.append(quad(SIMD4(-half.x + box * 0.25, -box / 4, box * 0.5, box * 0.5), b.textColor, layer: b.layer, z: b.z + 1)) }
                label(b.text, font: b.font, size: b.fontSize, color: b.textColor, align: .left, at: SIMD2(-half.x + box + 6, -b.fontSize / 2), layer: b.layer, z: b.z + 1)
            case .textureButton:
                let id = b.texture.isNone ? tex : textureID(b.texture, &stats)
                let tint: SIMD4<Float> = b.disabled ? b.disabledColor : (b.down ? SIMD4(0.7, 0.7, 0.7, 1) : (b.hover ? SIMD4(1.15, 1.15, 1.15, 1) : .one))
                out.append(quad(SIMD4(-half.x, -half.y, b.size.x, b.size.y), b.texture.isNone ? color : tint, layer: b.layer, z: b.z, texture: id))
                if !b.text.isEmpty { label(b.text, font: b.font, size: b.fontSize, color: b.textColor, align: .center, at: SIMD2(0, -b.fontSize / 2), layer: b.layer, z: b.z + 1) }
            case .colorButton:   // box with a color swatch on the left and the caption after it
                out.append(quad(SIMD4(-half.x, -half.y, b.size.x, b.size.y), color, layer: b.layer, z: b.z))
                let sw = b.size.y - 8
                out.append(quad(SIMD4(-half.x + 4, -sw / 2, sw, sw), b.swatch, layer: b.layer, z: b.z + 1))
                label(b.text, font: b.font, size: b.fontSize, color: b.textColor, align: .left, at: SIMD2(-half.x + sw + 12, -b.fontSize / 2), layer: b.layer, z: b.z + 1)
            case .link:   // text only, underlined; lighter on hover, darker when pressed
                let tint: SIMD4<Float> = b.disabled ? b.disabledColor : (b.down ? b.textColor * SIMD4(0.7, 0.7, 0.7, 1) : (b.hover ? SIMD4(1, 1, 1, 1) : b.textColor * SIMD4(0.85, 0.85, 1, 1)))
                label(b.text, font: b.font, size: b.fontSize, color: tint, align: .center, at: SIMD2(0, -b.fontSize / 2), layer: b.layer, z: b.z + 1)
                var t = Text(); t.text = b.text; t.font = b.font; t.size = b.fontSize
                let w = Float(text.layout(t).width)
                out.append(quad(SIMD4(-w / 2, b.fontSize / 2 + 1, w, 1), tint, layer: b.layer, z: b.z + 1))
            case .button, .optionButton, .menuButton:
                out.append(quad(SIMD4(-half.x, -half.y, b.size.x, b.size.y), color, layer: b.layer, z: b.z))
                if b.style == .menuButton, b.isOpen {   // open list below the button, above everything else on the same layer
                    for (i, line) in b.options.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                        let y = half.y + Float(i) * b.size.y
                        out.append(quad(SIMD4(-half.x, y, b.size.x, b.size.y), i == b.selected ? b.pressedColor : b.normalColor, layer: b.layer, z: b.z + 50))
                        label(String(line), font: b.font, size: b.fontSize, color: b.textColor, align: .left, at: SIMD2(-half.x + 8, y + (b.size.y - b.fontSize) / 2), layer: b.layer, z: b.z + 51)
                    }
                }
                let caption = b.style == .menuButton ? b.text + "  ▾" : UISystem.caption(b) + (b.style == .optionButton ? "  ▾" : "")
                label(caption, font: b.font, size: b.fontSize, color: b.textColor, align: .center, at: SIMD2(0, -b.fontSize / 2), layer: b.layer, z: b.z + 1)
            }
        }
        if let b = button, b.focused, !b.disabled {   // keyboard focus ring
            let h = b.size / 2, w: Float = 2, c = SIMD4<Float>(1, 0.85, 0.3, 1)
            for r in [SIMD4(-h.x - w, -h.y - w, b.size.x + 2 * w, w), SIMD4(-h.x - w, h.y, b.size.x + 2 * w, w),
                      SIMD4(-h.x - w, -h.y, w, b.size.y), SIMD4(h.x, -h.y, w, b.size.y)] { out.append(quad(r, c, layer: b.layer, z: b.z + 2)) }
        }
        if let l = list {
            let half = l.size / 2
            out.append(quad(SIMD4(-half.x, -half.y, l.size.x, l.size.y), l.backColor, layer: l.layer, z: l.z))
            let visible = Int(l.size.y / l.rowHeight)
            for (r, row) in UISystem.rows(of: l).prefix(visible).enumerated() {
                let y = -half.y + Float(r) * l.rowHeight
                if row.index == l.selected || row.index == l.hoverRow {
                    out.append(quad(SIMD4(-half.x, y, l.size.x, l.rowHeight), row.index == l.selected ? l.selectColor : l.hoverColor, layer: l.layer, z: l.z + 1))
                }
                let x = -half.x + Float(row.depth) * 16
                let ty = y + (l.rowHeight - l.fontSize) / 2
                if row.hasChildren { label(row.isCollapsed ? "▸" : "▾", font: l.font, size: l.fontSize, color: l.textColor, align: .left, at: SIMD2(x + 2, ty), layer: l.layer, z: l.z + 2) }
                var textX = x + (l.tree ? 18 : 6)
                if let icon = row.icon {
                    let id = textureID(AssetRef(path: icon), &stats)
                    out.append(quad(SIMD4(textX, y + (l.rowHeight - 16) / 2, 16, 16), .one, layer: l.layer, z: l.z + 2, texture: id))
                    textX += 20
                }
                let colWidth = (half.x - textX) / Float(max(l.columns, 1))   // column width after indent/icon
                for (c, cell) in row.cells.prefix(max(l.columns, 1)).enumerated() {
                    label(cell, font: l.font, size: l.fontSize, color: l.textColor, align: .left, at: SIMD2(textX + Float(c) * colWidth, ty), layer: l.layer, z: l.z + 2)
                }
            }
        }
        if let c = box, c.background.w > 0 {   // PanelContainer background (its origin is the top-left corner)
            out.append(quad(SIMD4(0, 0, c.size.x, c.size.y), c.background, layer: 0, z: -1))
        }
        if let s = bar2 {
            let h = s.size / 2, thumb = s.thumb()
            out.append(quad(SIMD4(-h.x, -h.y, s.size.x, s.size.y), s.trackColor, layer: s.layer, z: s.z))
            out.append(quad(s.vertical ? SIMD4(-h.x, -h.y + thumb.offset, s.size.x, thumb.length) : SIMD4(-h.x + thumb.offset, -h.y, thumb.length, s.size.y),
                            s.thumbColor, layer: s.layer, z: s.z + 1))
        }
        if let r = refRect {
            let h = r.size / 2, w = r.width
            for rect in [SIMD4(-h.x, -h.y, r.size.x, w), SIMD4(-h.x, h.y - w, r.size.x, w), SIMD4(-h.x, -h.y, w, r.size.y), SIMD4(h.x - w, -h.y, w, r.size.y)] {
                out.append(quad(rect, r.color, layer: r.layer, z: r.z))
            }
        }
        if let j = joystick {   // round shapes are approximated by squares rotated 45 degrees plus the axis-aligned one (an octagon)
            func disc(_ radius: Float, _ color: SIMD4<Float>, _ z: Int, _ center: SIMD2<Float>) {
                for angle in [Float(0), .pi / 4] {
                    var item = quad(SIMD4(-radius * 0.9239, -radius * 0.9239, radius * 1.8478, radius * 1.8478), color, layer: j.layer, z: z)
                    let r = Transform2D(rotation: angle, scale: .one, skew: 0, position: center)
                    let g = m * r
                    item.0.worldX = g.x; item.0.worldY = g.y; item.0.worldOrigin = g.origin
                    out.append(item)
                }
            }
            disc(j.radius, j.baseColor, j.z, .zero)
            disc(j.radius * 0.4, j.stickColor, j.z + 1, j.value * (j.radius * 0.6))
        }
        if let g = graph {
            let h = g.size / 2
            out.append(quad(SIMD4(-h.x, -h.y, g.size.x, g.size.y), g.backColor, layer: g.layer, z: g.z))
            var x = -h.x + g.gridSize
            while x < h.x { out.append(quad(SIMD4(x, -h.y, 1, g.size.y), g.gridColor, layer: g.layer, z: g.z)); x += g.gridSize }
            var y = -h.y + g.gridSize
            while y < h.y { out.append(quad(SIMD4(-h.x, y, g.size.x, 1), g.gridColor, layer: g.layer, z: g.z)); y += g.gridSize }
            var scratch = world   // `children(of:)` is mutating (it caches); a copy is cheap (copy-on-write)
            let nodes = scratch.children(of: e).filter { world.get(GraphNode.self, for: $0) != nil }
            func portPosition(_ index: Int, _ port: Int, output: Bool) -> SIMD2<Float>? {
                guard index >= 0, index < nodes.count, let n = world.get(GraphNode.self, for: nodes[index]), let t = world.get(Transform.self, for: nodes[index]) else { return nil }
                return t.position + n.port(port, output: output)
            }
            // wires are cubic curves that leave the output to the right and enter the input from the left
            func wire(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ color: SIMD4<Float>) {
                let reach = max(abs(b.x - a.x) * 0.5, 40)
                let c1 = a + SIMD2(reach, 0), c2 = b - SIMD2(reach, 0)
                var pts: [SIMD2<Float>] = []
                for i in 0...20 {
                    let t = Float(i) / 20, u = 1 - t
                    pts.append(a * (u * u * u) + c1 * (3 * u * u * t) + c2 * (3 * u * t * t) + b * (t * t * t))
                }
                var line = Line2D(); line.points = PointList(pts).text; line.width = 2.5; line.color = color; line.layer = g.layer; line.z = g.z
                for inst in shapeBuilder.line(line, matrix: m) { out.append((inst, SpriteState(texture: tex, blend: .mix, filter: .nearest), Int32(clamping: g.layer), Int16(clamping: g.z))) }
            }
            for w in g.wires {
                if let a = portPosition(w.from, w.fromPort, output: true), let b = portPosition(w.to, w.toPort, output: false) { wire(a, b, g.wireColor) }
            }
            if !g.linkFrom.isEmpty {
                let parts = g.linkFrom.split(separator: ":").compactMap { Int($0) }
                if parts.count == 2, let a = portPosition(parts[0], parts[1], output: true) { wire(a, g.linkEnd, g.wireColor * SIMD4(1, 1, 1, 0.6)) }
            }
        }
        if let n = graphNode {
            let h = n.size / 2
            out.append(quad(SIMD4(-h.x, -h.y, n.size.x, n.size.y), n.bodyColor, layer: n.layer, z: n.z))
            out.append(quad(SIMD4(-h.x, -h.y, n.size.x, n.titleHeight), n.titleColor, layer: n.layer, z: n.z + 1))
            label(n.title, font: n.font, size: n.fontSize, color: n.textColor, align: .left, at: SIMD2(-h.x + 8, -h.y + (n.titleHeight - n.fontSize) / 2), layer: n.layer, z: n.z + 2)
            for i in 0..<n.inputs { let c = n.port(i, output: false); out.append(quad(SIMD4(c.x - 5, c.y - 5, 10, 10), SIMD4(0.45, 0.8, 1, 1), layer: n.layer, z: n.z + 2)) }
            for i in 0..<n.outputs { let c = n.port(i, output: true); out.append(quad(SIMD4(c.x - 5, c.y - 5, 10, 10), SIMD4(1, 0.7, 0.3, 1), layer: n.layer, z: n.z + 2)) }
        }
        if let f = fold {
            let h = f.folded ? f.headerHeight : f.size.y, top = -h / 2
            if !f.folded { out.append(quad(SIMD4(-f.size.x / 2, top, f.size.x, h), f.backColor, layer: f.layer, z: f.z)) }
            out.append(quad(SIMD4(-f.size.x / 2, top, f.size.x, f.headerHeight), f.headerColor, layer: f.layer, z: f.z + 1))
            label((f.folded ? "▸ " : "▾ ") + f.title, font: f.font, size: f.fontSize, color: f.textColor, align: .left,
                  at: SIMD2(-f.size.x / 2 + 8, top + (f.headerHeight - f.fontSize) / 2), layer: f.layer, z: f.z + 2)
        }
        if let s = split {
            let axis = s.vertical ? 1 : 0
            let total = s.size[axis] - s.dividerWidth, start = total * s.ratio
            let r = s.vertical ? SIMD4(-s.size.x / 2, -s.size.y / 2 + start, s.size.x, s.dividerWidth) : SIMD4(-s.size.x / 2 + start, -s.size.y / 2, s.dividerWidth, s.size.y)
            out.append(quad(r, s.dividerColor, layer: s.layer, z: s.z))
        }
        if let t = tabs {
            let h = t.size / 2
            out.append(quad(SIMD4(-h.x, -h.y, t.size.x, t.size.y), t.backColor, layer: t.layer, z: t.z))
            let names = t.tabs.split(separator: "\n", omittingEmptySubsequences: false)
            let w = t.size.x / Float(max(names.count, 1))
            for (i, name) in names.enumerated() {
                let x = -h.x + Float(i) * w
                out.append(quad(SIMD4(x + 1, -h.y, w - 2, t.tabHeight), i == t.current ? t.currentColor : t.tabColor, layer: t.layer, z: t.z + 1))
                label(String(name), font: t.font, size: t.fontSize, color: t.textColor, align: .center, at: SIMD2(x + w / 2, -h.y + (t.tabHeight - t.fontSize) / 2), layer: t.layer, z: t.z + 2)
            }
        }
        if let c = picker {
            let h = c.size / 2
            out.append(quad(SIMD4(-h.x, -h.y, c.size.x, c.size.y * 0.4 - 2), SIMD4(c.color.x, c.color.y, c.color.z, 1), layer: c.layer, z: c.z))
            let tints: [SIMD4<Float>] = [SIMD4(1, 0.2, 0.2, 1), SIMD4(0.2, 1, 0.2, 1), SIMD4(0.3, 0.4, 1, 1), SIMD4(0.8, 0.8, 0.8, 1)]
            for i in 0..<4 {
                let r = c.barRect(i)
                out.append(quad(SIMD4(-h.x, r.y + 2, c.size.x, r.height - 4), SIMD4(0.12, 0.12, 0.14, 1), layer: c.layer, z: c.z))
                out.append(quad(SIMD4(-h.x, r.y + 2, c.size.x * c.color[i], r.height - 4), tints[i], layer: c.layer, z: c.z + 1))
            }
        }
        if let s = slider {
            let h = s.size / 2, r = s.ratio
            let thick: Float = 6, handle: Float = min(s.size.x, s.size.y) * (s.vertical ? 0.8 : 0.8)
            if s.vertical {
                out.append(quad(SIMD4(-thick / 2, -h.y, thick, s.size.y), s.trackColor, layer: s.layer, z: s.z))
                out.append(quad(SIMD4(-thick / 2, h.y - s.size.y * r, thick, s.size.y * r), s.fillColor, layer: s.layer, z: s.z + 1))
                out.append(quad(SIMD4(-handle / 2, h.y - s.size.y * r - handle / 2, handle, handle), s.handleColor, layer: s.layer, z: s.z + 2))
            } else {
                out.append(quad(SIMD4(-h.x, -thick / 2, s.size.x, thick), s.trackColor, layer: s.layer, z: s.z))
                out.append(quad(SIMD4(-h.x, -thick / 2, s.size.x * r, thick), s.fillColor, layer: s.layer, z: s.z + 1))
                out.append(quad(SIMD4(-h.x + s.size.x * r - handle / 2, -handle / 2, handle, handle), s.handleColor, layer: s.layer, z: s.z + 2))
            }
        }
        if let b = spin {
            let h = b.size / 2, aw = min(b.size.y, 24)
            out.append(quad(SIMD4(-h.x, -h.y, b.size.x, b.size.y), b.backColor, layer: b.layer, z: b.z))
            out.append(quad(SIMD4(h.x - aw, -h.y, aw, h.y - 1), b.arrowColor, layer: b.layer, z: b.z + 1))
            out.append(quad(SIMD4(h.x - aw, 1, aw, h.y - 1), b.arrowColor, layer: b.layer, z: b.z + 1))
            label("▴", font: b.font, size: b.fontSize * 0.7, color: b.textColor, align: .center, at: SIMD2(h.x - aw / 2, -h.y / 2 - b.fontSize * 0.35), layer: b.layer, z: b.z + 2)
            label("▾", font: b.font, size: b.fontSize * 0.7, color: b.textColor, align: .center, at: SIMD2(h.x - aw / 2, h.y / 2 - b.fontSize * 0.35), layer: b.layer, z: b.z + 2)
            let shown = b.value == b.value.rounded() ? String(Int(b.value)) : String(b.value)
            label(shown, font: b.font, size: b.fontSize, color: b.textColor, align: .left, at: SIMD2(-h.x + 6, -b.fontSize / 2), layer: b.layer, z: b.z + 2)
        }
        if let n = patch {
            let id = n.texture.isNone ? tex : textureID(n.texture, &stats)
            let ts = sprites.textureSize(id)
            let m = SIMD4(min(n.margins.x, n.size.x / 2), min(n.margins.y, n.size.y / 2), min(n.margins.z, n.size.x / 2), min(n.margins.w, n.size.y / 2))
            let xs: [Float] = [-n.size.x / 2, -n.size.x / 2 + m.x, n.size.x / 2 - m.z, n.size.x / 2]
            let ys: [Float] = [-n.size.y / 2, -n.size.y / 2 + m.y, n.size.y / 2 - m.w, n.size.y / 2]
            let us: [Float] = [0, n.margins.x / ts.x, 1 - n.margins.z / ts.x, 1]
            let vs: [Float] = [0, n.margins.y / ts.y, 1 - n.margins.w / ts.y, 1]
            for j in 0..<3 {
                for i in 0..<3 where xs[i + 1] > xs[i] && ys[j + 1] > ys[j] {
                    var item = quad(SIMD4(xs[i], ys[j], xs[i + 1] - xs[i], ys[j + 1] - ys[j]), n.tint, layer: n.layer, z: n.z, texture: id)
                    item.0.srcRect = SIMD4(us[i], vs[j], us[i + 1] - us[i], vs[j + 1] - vs[j])
                    out.append(item)
                }
            }
        }
        if let r = rich {   // BBCode: each run is measured and placed in sequence; `newLine` returns to the start of the next line
            var x: Float = 0, line: Float = 0
            let lineHeight = r.size * 1.25
            func measure(_ s: String) -> Float {
                var t = Text(); t.text = s; t.font = r.font; t.size = r.size
                return Float(text.layout(t).width)
            }
            // with `maxWidth`, each run is split into words (with trailing space) and wraps when a word does not fit
            var runs: [TextRun] = []
            for run in BBCode.parse(r.text) {
                if r.maxWidth <= 0 { runs.append(run); continue }
                var first = true
                var word = ""
                func push(_ s: String) { var piece = run; piece.text = s; piece.newLine = first && run.newLine; first = false; runs.append(piece) }
                for ch in run.text { word.append(ch); if ch == " " { push(word); word = "" } }
                if !word.isEmpty { push(word) }
            }
            for run in runs {
                if run.newLine { x = 0; line += 1 }
                let w = measure(run.text)
                if r.maxWidth > 0, x > 0, x + measure(run.text.trimmingCharacters(in: .whitespaces)) > r.maxWidth { x = 0; line += 1 }
                let color = run.color ?? r.color
                label(run.text, font: r.font, size: r.size, color: color, align: .left, at: SIMD2(x, line * lineHeight), layer: r.layer, z: r.z, italic: run.italic)
                if run.bold { label(run.text, font: r.font, size: r.size, color: color, align: .left, at: SIMD2(x + 0.7, line * lineHeight), layer: r.layer, z: r.z, italic: run.italic) }
                if run.underline { out.append(quad(SIMD4(x, line * lineHeight + r.size * 1.05, w, 1), color, layer: r.layer, z: r.z)) }
                x += w
            }
        }
        if let p = bar, !p.progress.isNone {   // TextureProgressBar
            let h = p.size / 2
            if !p.under.isNone { out.append(quad(SIMD4(-h.x, -h.y, p.size.x, p.size.y), .one, layer: p.layer, z: p.z, texture: textureID(p.under, &stats))) }
            let r = p.ratio
            if r > 0 {
                var item: (SpriteInstance, SpriteState, Int32, Int16)
                let id = textureID(p.progress, &stats)
                switch p.fillMode {
                case .leftToRight: item = quad(SIMD4(-h.x, -h.y, p.size.x * r, p.size.y), .one, layer: p.layer, z: p.z + 1, texture: id); item.0.srcRect = SIMD4(0, 0, r, 1)
                case .rightToLeft: item = quad(SIMD4(h.x - p.size.x * r, -h.y, p.size.x * r, p.size.y), .one, layer: p.layer, z: p.z + 1, texture: id); item.0.srcRect = SIMD4(1 - r, 0, r, 1)
                case .topToBottom: item = quad(SIMD4(-h.x, -h.y, p.size.x, p.size.y * r), .one, layer: p.layer, z: p.z + 1, texture: id); item.0.srcRect = SIMD4(0, 0, 1, r)
                case .bottomToTop: item = quad(SIMD4(-h.x, h.y - p.size.y * r, p.size.x, p.size.y * r), .one, layer: p.layer, z: p.z + 1, texture: id); item.0.srcRect = SIMD4(0, 1 - r, 1, r)
                }
                out.append(item)
            }
        } else if let p = bar {
            out.append(quad(SIMD4(-p.size.x / 2, -p.size.y / 2, p.size.x, p.size.y), p.backColor, layer: p.layer, z: p.z))
            if p.ratio > 0 {
                out.append(quad(SIMD4(-p.size.x / 2, -p.size.y / 2, p.size.x * p.ratio, p.size.y), p.fillColor, layer: p.layer, z: p.z + 1))
            }
        }
        if let f = field {
            let half = f.size / 2
            out.append(quad(SIMD4(-half.x, -half.y, f.size.x, f.size.y), f.focused ? f.focusColor : f.backColor, layer: f.layer, z: f.z))
            let empty = f.text.isEmpty && !f.focused
            let color = empty ? f.textColor * SIMD4(1, 1, 1, 0.5) : f.textColor
            if f.multiline || !f.focused {
                var shown = empty ? f.placeholder : f.text
                if f.focused { shown.insert("|", at: shown.index(shown.startIndex, offsetBy: UISystem.caretIndex(f))) }
                label(shown, font: f.font, size: f.fontSize, color: color, align: .left, at: SIMD2(-half.x + 6, f.multiline ? -half.y + 4 : -f.fontSize / 2), layer: f.layer, z: f.z + 1)
            } else {   // single focused line: cursor and selection at the measured text position
                func width(upTo n: Int) -> Float {
                    var t = Text(); t.text = String(f.text.prefix(n)); t.font = f.font; t.size = f.fontSize
                    return n == 0 ? 0 : Float(text.layout(t).width)
                }
                let x0 = -half.x + 6
                if let sel = UISystem.selection(f) {
                    out.append(quad(SIMD4(x0 + width(upTo: sel.0), -f.fontSize / 2 - 1, width(upTo: sel.1) - width(upTo: sel.0), f.fontSize + 2),
                                    SIMD4(0.25, 0.45, 0.85, 0.8), layer: f.layer, z: f.z + 1))
                }
                out.append(quad(SIMD4(x0 + width(upTo: UISystem.caretIndex(f)), -f.fontSize / 2 - 1, 1.5, f.fontSize + 2), f.textColor, layer: f.layer, z: f.z + 3))
                label(f.text, font: f.font, size: f.fontSize, color: color, align: .left, at: SIMD2(x0, -f.fontSize / 2), layer: f.layer, z: f.z + 2)
            }
        }
        return out
    }

    /// Index of the character whose left edge is closest to `x` pixels from the start of the field text (for mouse clicks).
    func caretIndex(for f: LineEdit, x: Float) -> Int {
        var best = 0, bestDistance = Float.infinity
        for i in 0...f.text.count {
            var t = Text(); t.text = String(f.text.prefix(i)); t.font = f.font; t.size = f.fontSize
            let w = i == 0 ? 0 : Float(text.layout(t).width)
            let d = abs(w - x)
            if d < bestDistance { best = i; bestDistance = d }
        }
        return best
    }
}
