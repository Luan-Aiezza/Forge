// Copyright © 2026 Luan Aiezza.
// swiftlint:disable file_length

import Testing
import ForgeCore
import ForgeMath
@testable import ForgeScene

@Suite struct UISystemTests {
    private func button(_ w: inout World, at p: SIMD2<Float>, size: SIMD2<Float> = SIMD2(100, 40), toggle: Bool = false) -> Entity {
        var b = UIButton(); b.size = size; b.toggle = toggle
        let e = w.spawn(Transform(position: p), b)
        TransformSystem.propagate(&w)
        return e
    }
    private func ptr(_ x: Float, _ y: Float, down: Bool = false) -> UIPointer { UIPointer(canvas: SIMD2(x, y), world: SIMD2(x, y), down: down) }

    @Test func verticalContainerStacksChildren() throws {
        var w = World()
        var c = UIContainer(); c.layout = .vertical; c.separation = 10; c.padding = 5
        let box = w.spawn(Transform(), c)
        for _ in 0..<3 { w.setParent(button(&w, at: .zero, size: SIMD2(100, 20)), to: box) }
        UISystem.layout(&w)
        let kids = w.children(of: box)
        #expect(try #require(w.get(Transform.self, for: kids[0])).position == SIMD2(55, 15))
        #expect(try #require(w.get(Transform.self, for: kids[2])).position == SIMD2(55, 75))
        #expect(try #require(w.get(UIContainer.self, for: box)).size == SIMD2(110, 90))
    }

    @Test func gridAndNestedContainers() throws {
        var w = World()
        var g = UIContainer(); g.layout = .grid; g.columns = 2; g.separation = 4
        let grid = w.spawn(Transform(), g)
        let sizes: [SIMD2<Float>] = [SIMD2(10, 10), SIMD2(30, 10), SIMD2(10, 20), SIMD2(10, 10)]
        for s in sizes { w.setParent(button(&w, at: .zero, size: s), to: grid) }
        var outer = UIContainer(); outer.layout = .horizontal; outer.separation = 0
        let row = w.spawn(Transform(), outer)
        w.setParent(grid, to: row)
        w.setParent(button(&w, at: .zero, size: SIMD2(5, 5)), to: row)
        UISystem.layout(&w)
        #expect(try #require(w.get(UIContainer.self, for: grid)).size == SIMD2(44, 34))   // (10+4+30) × (10+4+20)
        #expect(try #require(w.get(UIContainer.self, for: row)).size == SIMD2(49, 34), "o contêiner interno conta com o tamanho que calculou")
    }

    @Test func buttonHoverPressAndToggle() throws {
        var w = World()
        let b = button(&w, at: SIMD2(100, 100), toggle: true)
        UISystem.updateButtons(&w, pointer: ptr(0, 0))
        #expect(w.get(UIButton.self, for: b)?.hover == false)
        UISystem.updateButtons(&w, pointer: ptr(120, 110))
        #expect(w.get(UIButton.self, for: b)?.hover == true && w.get(UIButton.self, for: b)?.down == false)
        UISystem.updateButtons(&w, pointer: ptr(120, 110, down: true))
        #expect(w.get(UIButton.self, for: b)?.down == true && w.get(UIButton.self, for: b)?.pressed == false)
        UISystem.updateButtons(&w, pointer: ptr(120, 110))
        var s = try #require(w.get(UIButton.self, for: b))
        #expect(s.pressed && s.isOn)
        UISystem.updateButtons(&w, pointer: ptr(120, 110))
        s = try #require(w.get(UIButton.self, for: b))
        #expect(!s.pressed && s.isOn, "`pressed` dura um passo")
        // soltar fora não clica
        UISystem.updateButtons(&w, pointer: ptr(120, 110, down: true))
        UISystem.updateButtons(&w, pointer: ptr(0, 0))
        #expect(w.get(UIButton.self, for: b)?.pressed == false)
    }

    @Test func topmostButtonWinsAndDisabledIsIgnored() throws {
        var w = World()
        let low = button(&w, at: .zero), high = button(&w, at: .zero)
        var h = try #require(w.get(UIButton.self, for: high)); h.z = 5; w.insert(h, to: high)
        UISystem.updateButtons(&w, pointer: ptr(0, 0))
        #expect(w.get(UIButton.self, for: high)?.hover == true && w.get(UIButton.self, for: low)?.hover == false)
        h.disabled = true; w.insert(h, to: high)
        UISystem.updateButtons(&w, pointer: ptr(0, 0))
        #expect(w.get(UIButton.self, for: low)?.hover == true)
    }

    @Test func canvasLayerButtonsUseCanvasCoordinates() throws {
        var w = World()
        let layer = w.spawn(Transform(), CanvasLayer())
        let b = button(&w, at: SIMD2(50, 50))
        w.setParent(b, to: layer)
        TransformSystem.propagate(&w)
        UISystem.updateButtons(&w, pointer: UIPointer(canvas: SIMD2(50, 50), world: SIMD2(9999, 9999), down: false))
        #expect(w.get(UIButton.self, for: b)?.hover == true)
    }

    @Test func progressRatioClamps() {
        var p = ProgressBar(); p.minValue = 0; p.maxValue = 200; p.value = 50
        #expect(p.ratio == 0.25)
        p.value = 999; #expect(p.ratio == 1)
        p.value = -5; #expect(p.ratio == 0)
    }

    @Test func checkBoxTogglesAndOptionButtonCycles() throws {
        var w = World()
        var c = UIButton(); c.style = .checkBox; c.size = SIMD2(100, 20)
        let box = w.spawn(Transform(), c)
        var o = UIButton(); o.style = .optionButton; o.options = "A\nB\nC"; o.size = SIMD2(100, 20)
        let opt = w.spawn(Transform(position: SIMD2(500, 0)), o)
        TransformSystem.propagate(&w)
        func click(_ x: Float) {
            UISystem.updateButtons(&w, pointer: ptr(x, 0))
            UISystem.updateButtons(&w, pointer: ptr(x, 0, down: true))
            UISystem.updateButtons(&w, pointer: ptr(x, 0))
        }
        click(0); #expect(w.get(UIButton.self, for: box)?.isOn == true)
        click(0); #expect(w.get(UIButton.self, for: box)?.isOn == false)
        for expected in [1, 2, 0] { click(500); #expect(w.get(UIButton.self, for: opt)?.selected == expected) }
        #expect(UISystem.caption(try #require(w.get(UIButton.self, for: opt))) == "A")
    }

    @Test func lineEditFocusTypingBackspaceAndSubmit() throws {
        var w = World()
        var f = LineEdit(); f.size = SIMD2(100, 20); f.maxLength = 5
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        UISystem.updateLineEdits(&w, pointer: nil, typed: "ignorado", backspaces: 0, enters: 0)
        #expect(w.get(LineEdit.self, for: e)?.text == "")
        UISystem.updateLineEdits(&w, pointer: ptr(0, 0, down: true), typed: "", backspaces: 0, enters: 0)
        #expect(w.get(LineEdit.self, for: e)?.focused == true && UISystem.hasFocusedField(w))
        UISystem.updateLineEdits(&w, pointer: nil, typed: "abcdefgh", backspaces: 0, enters: 0)
        #expect(w.get(LineEdit.self, for: e)?.text == "abcde", "maxLength")
        UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 2, enters: 1)
        #expect(w.get(LineEdit.self, for: e)?.text == "abc" && w.get(LineEdit.self, for: e)?.submitted == true)
        UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 0, enters: 0)
        #expect(w.get(LineEdit.self, for: e)?.submitted == false)
        UISystem.updateLineEdits(&w, pointer: ptr(500, 500, down: true), typed: "", backspaces: 0, enters: 0)
        #expect(w.get(LineEdit.self, for: e)?.focused == false, "clicar fora tira o foco")
    }
}

@Suite struct ScrollAndTextEditTests {
    @Test func scrollMovesContentAndClampsToItsSize() throws {
        var w = World()
        var s = ScrollContainer(); s.size = SIMD2(100, 100); s.wheelStep = 10
        let box = w.spawn(Transform(position: SIMD2(200, 200)), s)
        var c = UIContainer(); c.layout = .vertical; c.separation = 0
        let content = w.spawn(Transform(), c)
        w.setParent(content, to: box)
        for _ in 0..<5 { var b = UIButton(); b.size = SIMD2(100, 50); let k = w.spawn(Transform(), b); w.setParent(k, to: content) }
        UISystem.layout(&w); TransformSystem.propagate(&w)   // conteúdo 100 × 250
        let inside = UIPointer(canvas: .zero, world: SIMD2(200, 200), down: false)
        UISystem.updateScroll(&w, pointer: inside, wheel: 0)
        #expect(w.get(Transform.self, for: content)?.position == SIMD2(-50, -50), "topo do conteúdo no topo da caixa")
        UISystem.updateScroll(&w, pointer: inside, wheel: 3)
        #expect(w.get(ScrollContainer.self, for: box)?.scroll.y == 30 && w.get(Transform.self, for: content)?.position.y == -80)
        UISystem.updateScroll(&w, pointer: inside, wheel: 100)
        #expect(w.get(ScrollContainer.self, for: box)?.scroll.y == 150, "limite = 250 − 100")
        UISystem.updateScroll(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(0, 0), down: false), wheel: -100)
        #expect(w.get(ScrollContainer.self, for: box)?.scroll.y == 150, "ponteiro fora não rola")
    }

    @Test func multilineEditKeepsNewlines() throws {
        var w = World()
        var f = LineEdit(); f.multiline = true; f.size = SIMD2(100, 100)
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        let click = UIPointer(canvas: .zero, world: .zero, down: true)
        UISystem.updateLineEdits(&w, pointer: click, typed: "a\nb", backspaces: 0, enters: 1)
        #expect(w.get(LineEdit.self, for: e)?.text == "a\nb\n" && w.get(LineEdit.self, for: e)?.submitted == false)
    }
}

@Suite struct ListThemeFocusAndCaretTests {
    private let tree = "Pasta\n  A\n    A1\n  B\nOutra"

    @Test func treeRowsRespectIndentAndCollapse() {
        var l = ItemList(); l.tree = true; l.items = tree
        var rows = UISystem.rows(of: l)
        #expect(rows.map(\.text) == ["Pasta", "A", "A1", "B", "Outra"] && rows.map(\.depth) == [0, 1, 2, 1, 0])
        #expect(rows[0].hasChildren && rows[1].hasChildren && !rows[2].hasChildren)
        l.collapsed = "1"
        rows = UISystem.rows(of: l)
        #expect(rows.map(\.text) == ["Pasta", "A", "B", "Outra"] && rows[1].isCollapsed)
        l.collapsed = "0"
        #expect(UISystem.rows(of: l).map(\.text) == ["Pasta", "Outra"])
        l.collapsed = ""; l.tree = false
        #expect(UISystem.rows(of: l).count == 5 && UISystem.rows(of: l).allSatisfy { $0.depth == 0 })
        l.scrollRow = 3
        #expect(UISystem.rows(of: l).map(\.index) == [3, 4])
    }

    @Test func clickingSelectsFoldsAndScrolls() throws {
        var w = World()
        var l = ItemList(); l.tree = true; l.items = tree; l.size = SIMD2(100, 44); l.rowHeight = 22   // 2 linhas visíveis
        let e = w.spawn(Transform(), l)
        TransformSystem.propagate(&w)
        func at(_ x: Float, _ y: Float, press: Bool = true) -> UIPointer { UIPointer(canvas: .zero, world: SIMD2(x, y), down: press, justPressed: press) }
        UISystem.updateLists(&w, pointer: at(0, -12), wheel: 0)   // 2ª metade superior = linha 0, fora da seta
        #expect(w.get(ItemList.self, for: e)?.selected == 0 && w.get(ItemList.self, for: e)?.activated == true)
        UISystem.updateLists(&w, pointer: at(-45, 10), wheel: 0)    // linha 1 ("A", tem filhos): clique na seta → dobra
        #expect(w.get(ItemList.self, for: e)?.collapsed == "1" && w.get(ItemList.self, for: e)?.selected == 0)
        UISystem.updateLists(&w, pointer: at(0, 10, press: false), wheel: 1)
        #expect(w.get(ItemList.self, for: e)?.scrollRow == 1 && w.get(ItemList.self, for: e)?.hoverRow == 3, "linhas visíveis: A, B (o 1º filho de A está dobrado)")
    }

    @Test func themeOverridesDescendantsOnly() throws {
        var w = World()
        var th = UITheme(); th.normalColor = SIMD4(1, 0, 0, 1); th.fontSize = 30
        let root = w.spawn(Transform(), th)
        let inner = w.spawn(Transform(), UIButton())
        w.setParent(inner, to: root)
        let outer = w.spawn(Transform(), UIButton())
        UISystem.applyThemes(&w)
        #expect(w.get(UIButton.self, for: inner)?.normalColor == SIMD4(1, 0, 0, 1) && w.get(UIButton.self, for: inner)?.fontSize == 30)
        #expect(w.get(UIButton.self, for: outer)?.normalColor == UIButton().normalColor)
    }

    @Test func tabMovesFocusAndEnterActivates() throws {
        var w = World()
        let a = w.spawn(Transform(), UIButton()), b = w.spawn(Transform(), UIButton())
        var off = UIButton(); off.disabled = true
        _ = w.spawn(Transform(), off)
        UISystem.updateFocus(&w, step: 1, activate: false)
        #expect(w.get(UIButton.self, for: a)?.focused == true)
        UISystem.updateFocus(&w, step: 1, activate: false)
        #expect(w.get(UIButton.self, for: b)?.focused == true && w.get(UIButton.self, for: a)?.focused == false)
        UISystem.updateFocus(&w, step: 1, activate: false)
        #expect(w.get(UIButton.self, for: a)?.focused == true, "dá a volta e pula o desabilitado")
        UISystem.updateFocus(&w, step: -1, activate: true)
        #expect(w.get(UIButton.self, for: b)?.pressed == true)
    }

    @Test func caretMovesInsertsSelectsAndReplaces() throws {
        var w = World()
        var f = LineEdit(); f.size = SIMD2(100, 20); f.text = "abcd"
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        let click = UIPointer(canvas: .zero, world: .zero, down: true, justPressed: true)
        func edit(_ typed: String = "", back: Int = 0, moves: Int = 0, extend: Bool = false, home: Bool = false, end: Bool = false, all: Bool = false, del: Int = 0) {
            UISystem.updateLineEdits(&w, pointer: nil, typed: typed, backspaces: back, enters: 0, moves: moves, extend: extend, home: home, end: end, selectAll: all, deletes: del)
        }
        UISystem.updateLineEdits(&w, pointer: click, typed: "", backspaces: 0, enters: 0)
        edit(moves: -1); edit(moves: -1)                       // abc|d → ab|cd
        edit("X")                                              // abX|cd
        #expect(w.get(LineEdit.self, for: e)?.text == "abXcd" && UISystem.caretIndex(w.get(LineEdit.self, for: e)!) == 3)
        edit(back: 1)
        #expect(w.get(LineEdit.self, for: e)?.text == "abcd")
        edit(del: 1)
        #expect(w.get(LineEdit.self, for: e)?.text == "abd")
        edit(home: true); edit(moves: 1, extend: true); edit(moves: 1, extend: true)   // seleciona "ab"
        #expect(UISystem.selection(w.get(LineEdit.self, for: e)!)! == (0, 2))
        edit("Z")
        #expect(w.get(LineEdit.self, for: e)?.text == "Zd", "digitar substitui a seleção")
        edit(all: true); edit(back: 1)
        #expect(w.get(LineEdit.self, for: e)?.text == "", "apagar com tudo selecionado")
    }
}

@Suite struct RangeControlTests {
    private func ptr(_ x: Float, _ y: Float, down: Bool, pressed: Bool = false) -> UIPointer { UIPointer(canvas: .zero, world: SIMD2(x, y), down: down, justPressed: pressed) }

    @Test func sliderDragsSnapsAndReleases() throws {
        var w = World()
        var s = Slider(); s.size = SIMD2(100, 20); s.minValue = 0; s.maxValue = 100; s.step = 10
        let e = w.spawn(Transform(), s)
        TransformSystem.propagate(&w)
        UISystem.updateRanges(&w, pointer: ptr(-50, 0, down: false))
        #expect(w.get(Slider.self, for: e)?.value == 0 && w.get(Slider.self, for: e)?.dragging == false)
        UISystem.updateRanges(&w, pointer: ptr(23, 0, down: true, pressed: true))
        #expect(w.get(Slider.self, for: e)?.value == 70 && w.get(Slider.self, for: e)?.dragging == true && w.get(Slider.self, for: e)?.changed == true)
        UISystem.updateRanges(&w, pointer: ptr(500, 300, down: true))   // arrasta para fora: trava no máximo, continua arrastando
        #expect(w.get(Slider.self, for: e)?.value == 100)
        UISystem.updateRanges(&w, pointer: ptr(-500, 0, down: true))
        #expect(w.get(Slider.self, for: e)?.value == 0)
        UISystem.updateRanges(&w, pointer: ptr(0, 0, down: false))
        UISystem.updateRanges(&w, pointer: ptr(40, 0, down: true))   // sem `justPressed` não começa a arrastar
        #expect(w.get(Slider.self, for: e)?.dragging == false && w.get(Slider.self, for: e)?.value == 0)
    }

    @Test func verticalSliderHasItsMinimumAtTheBottom() throws {
        var w = World()
        var s = Slider(); s.vertical = true; s.size = SIMD2(20, 100); s.step = 0
        let e = w.spawn(Transform(), s)
        TransformSystem.propagate(&w)
        UISystem.updateRanges(&w, pointer: ptr(0, -50, down: true, pressed: true))
        #expect(w.get(Slider.self, for: e)?.value == 100)
        UISystem.updateRanges(&w, pointer: ptr(0, 50, down: true))
        #expect(w.get(Slider.self, for: e)?.value == 0)
    }

    @Test func spinBoxArrowsStepAndClamp() throws {
        var w = World()
        var b = SpinBox(); b.size = SIMD2(100, 28); b.minValue = 0; b.maxValue = 2; b.step = 1
        let e = w.spawn(Transform(), b)
        TransformSystem.propagate(&w)
        func click(_ x: Float, _ y: Float) { UISystem.updateRanges(&w, pointer: ptr(x, y, down: true, pressed: true)) }
        click(45, -7); click(45, -7); click(45, -7)
        #expect(w.get(SpinBox.self, for: e)?.value == 2, "para no máximo")
        click(45, 7)
        #expect(w.get(SpinBox.self, for: e)?.value == 1)
        click(-20, -7)
        #expect(w.get(SpinBox.self, for: e)?.value == 1, "fora da faixa das setas não muda")
    }
}

@Suite struct ArrowFocusTests {
    @Test func arrowsMoveFocusToTheNearestButtonInThatDirection() throws {
        var w = World()
        func btn(_ x: Float, _ y: Float) -> Entity { w.spawn(Transform(position: SIMD2(x, y)), UIButton()) }
        let center = btn(0, 0), right = btn(100, 5), far = btn(300, 0), below = btn(0, 80)
        TransformSystem.propagate(&w)
        UISystem.updateFocus(&w, step: 1, activate: false)   // foca o primeiro
        #expect(w.get(UIButton.self, for: center)?.focused == true)
        UISystem.updateFocus(&w, step: 0, activate: false, direction: SIMD2(1, 0))
        #expect(w.get(UIButton.self, for: right)?.focused == true)
        UISystem.updateFocus(&w, step: 0, activate: false, direction: SIMD2(1, 0))
        #expect(w.get(UIButton.self, for: far)?.focused == true)
        UISystem.updateFocus(&w, step: 0, activate: false, direction: SIMD2(1, 0))
        #expect(w.get(UIButton.self, for: far)?.focused == true, "sem candidato à direita o foco fica")
        UISystem.updateFocus(&w, step: 0, activate: false, direction: SIMD2(-1, 0))
        UISystem.updateFocus(&w, step: 0, activate: false, direction: SIMD2(-1, 0))
        UISystem.updateFocus(&w, step: 0, activate: false, direction: SIMD2(0, 1))
        #expect(w.get(UIButton.self, for: below)?.focused == true)
    }
}

@Suite struct TabsMenuColorAndVisibilityTests {
    private func click(_ x: Float, _ y: Float) -> UIPointer { UIPointer(canvas: .zero, world: SIMD2(x, y), down: true, justPressed: true) }

    @Test func tabContainerShowsOnlyTheCurrentPage() throws {
        var w = World()
        var t = TabContainer(); t.tabs = "A\nB\nC"; t.size = SIMD2(300, 200); t.tabHeight = 30
        let tabs = w.spawn(Transform(), t)
        let pages = (0..<3).map { _ in w.spawn(Transform()) }
        for p in pages { w.setParent(p, to: tabs) }
        TransformSystem.propagate(&w)
        UISystem.updateTabsAndColors(&w, pointer: nil)
        #expect(!UISystem.isHidden(pages[0], w) && UISystem.isHidden(pages[1], w) && UISystem.isHidden(pages[2], w))
        UISystem.updateTabsAndColors(&w, pointer: click(80, -90))   // 3º terço da barra (topo = −100…−70)
        #expect(w.get(TabContainer.self, for: tabs)?.current == 2 && w.get(TabContainer.self, for: tabs)?.changed == true)
        #expect(UISystem.isHidden(pages[0], w) && !UISystem.isHidden(pages[2], w))
        UISystem.updateTabsAndColors(&w, pointer: click(0, 50))   // clique no corpo não troca
        #expect(w.get(TabContainer.self, for: tabs)?.current == 2)
    }

    @Test func hiddenParentHidesChildrenAndBlocksClicks() throws {
        var w = World()
        var v = CanvasItem(); v.visible = false
        let parent = w.spawn(Transform(), v)
        let b = w.spawn(Transform(), UIButton())
        w.setParent(b, to: parent)
        TransformSystem.propagate(&w)
        #expect(UISystem.hiddenSet(w) == [parent, b])
        UISystem.updateButtons(&w, pointer: UIPointer(canvas: .zero, world: .zero, down: false))
        #expect(w.get(UIButton.self, for: b)?.hover == false, "botão escondido não reage")
    }

    @Test func menuButtonOpensChoosesAndCloses() throws {
        var w = World()
        var m = UIButton(); m.style = .menuButton; m.options = "Novo\nAbrir\nSair"; m.size = SIMD2(100, 20)
        let e = w.spawn(Transform(), m)
        TransformSystem.propagate(&w)
        UISystem.updateButtons(&w, pointer: click(0, 0))
        #expect(w.get(UIButton.self, for: e)?.isOpen == true)
        UISystem.updateButtons(&w, pointer: click(0, 10 + 20 + 5))   // 2ª linha da lista (abaixo do botão)
        let s = try #require(w.get(UIButton.self, for: e))
        #expect(s.selected == 1 && s.pressed && !s.isOpen)
        UISystem.updateButtons(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(500, 500), down: false))
        #expect(w.get(UIButton.self, for: e)?.pressed == false)
        UISystem.updateButtons(&w, pointer: click(0, 0)); UISystem.updateButtons(&w, pointer: click(300, 300))
        #expect(w.get(UIButton.self, for: e)?.isOpen == false, "clicar fora fecha")
    }

    @Test func colorPickerBarsEditChannels() throws {
        var w = World()
        var c = ColorPicker(); c.size = SIMD2(100, 100); c.color = SIMD4(0, 0, 0, 1)
        let e = w.spawn(Transform(), c)
        TransformSystem.propagate(&w)
        let first = c.barRect(0), third = c.barRect(2)
        UISystem.updateTabsAndColors(&w, pointer: click(25, first.y + first.height / 2))   // R = 0,75
        #expect(w.get(ColorPicker.self, for: e)?.color == SIMD4(0.75, 0, 0, 1))
        UISystem.updateTabsAndColors(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(-50, third.y), down: true))   // continua no canal R
        #expect(w.get(ColorPicker.self, for: e)?.color.x == 0)
        UISystem.updateTabsAndColors(&w, pointer: UIPointer(canvas: .zero, world: .zero, down: false))
        UISystem.updateTabsAndColors(&w, pointer: click(50, third.y + 1))   // B = 1
        #expect(w.get(ColorPicker.self, for: e)?.color.z == 1)
    }
}

@Suite struct TreeColumnsAndIconsTests {
    @Test func rowsParseCellsAndIcons() {
        var l = ItemList(); l.tree = true; l.columns = 3
        l.items = "@pasta.png Projeto | 3 itens | hoje\n  @doc.png Nota|1 KB|ontem\n  Sem ícone"
        let rows = UISystem.rows(of: l)
        #expect(rows[0].icon == "pasta.png" && rows[0].cells == ["Projeto", "3 itens", "hoje"] && rows[0].text == "Projeto")
        #expect(rows[1].icon == "doc.png" && rows[1].cells == ["Nota", "1 KB", "ontem"] && rows[1].depth == 1)
        #expect(rows[2].icon == nil && rows[2].cells == ["Sem ícone"])
        l.columns = 1
        #expect(UISystem.rows(of: l)[0].cells == ["Projeto | 3 itens | hoje"], "com uma coluna o `|` é texto comum")
    }
}

@Suite struct SplitContainerTests {
    @Test func childrenFillThePartsAndDraggingMovesTheDivider() throws {
        var w = World()
        var s = SplitContainer(); s.size = SIMD2(300, 200); s.dividerWidth = 6; s.ratio = 0.5
        let split = w.spawn(Transform(), s)
        let a = w.spawn(Transform()), b = w.spawn(Transform())
        w.setParent(a, to: split); w.setParent(b, to: split)
        TransformSystem.propagate(&w)
        UISystem.updateSplits(&w, pointer: nil)
        #expect(w.get(Transform.self, for: a)?.position == SIMD2<Float>(-76.5, 0), "centro da metade esquerda")
        #expect(w.get(Transform.self, for: b)?.position == SIMD2<Float>(76.5, 0), "centro da metade direita")
        // pega a barra (em x = 147…153 da caixa = −3…3 em relação ao centro) e arrasta para 1/3
        UISystem.updateSplits(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(0, 10), down: true, justPressed: true))
        #expect(w.get(SplitContainer.self, for: split)?.dragging == true)
        UISystem.updateSplits(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(-50, 10), down: true))
        let r = try #require(w.get(SplitContainer.self, for: split)).ratio
        #expect(abs(r - (100 - 3) / 294) < 0.01, "ratio = (x − metade da barra) / espaço livre (\(r))")
        UISystem.updateSplits(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(-50, 10), down: false))
        UISystem.updateSplits(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(100, 10), down: true))   // sem `justPressed`: não arrasta
        #expect(abs(try #require(w.get(SplitContainer.self, for: split)).ratio - r) < 0.001)
        // clique fora da barra não a pega
        UISystem.updateSplits(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(100, 10), down: true, justPressed: true))
        #expect(w.get(SplitContainer.self, for: split)?.dragging == false)
    }
}

@Suite struct MouseSelectionAndClipboardTests {
    private func setup(text: String = "abcdef") -> (World, Entity) {
        var w = World()
        var f = LineEdit(); f.size = SIMD2(200, 20); f.text = text
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        return (w, e)
    }
    // 10 px por caractere; o texto começa 6 px depois da borda esquerda (x = −94)
    private let measure: (LineEdit, Float) -> Int = { _, x in Int((x / 10).rounded()) }
    private func at(_ x: Float, down: Bool = true, pressed: Bool = false) -> UIPointer { UIPointer(canvas: .zero, world: SIMD2(x, 0), down: down, justPressed: pressed) }

    @Test func clickPlacesTheCaretAndDraggingSelects() throws {
        var (w, e) = setup()
        UISystem.updateLineEdits(&w, pointer: at(-94 + 20, pressed: true), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        var f = try #require(w.get(LineEdit.self, for: e))
        #expect(f.focused && f.caret == 2 && UISystem.selection(f) == nil)
        UISystem.updateLineEdits(&w, pointer: at(-94 + 41), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        f = try #require(w.get(LineEdit.self, for: e))
        #expect(UISystem.selection(f)! == (2, 4) && f.selecting)
        UISystem.updateLineEdits(&w, pointer: at(900), typed: "", backspaces: 0, enters: 0, caretAt: measure)   // arrastar para fora mantém o foco
        f = try #require(w.get(LineEdit.self, for: e))
        #expect(f.focused && UISystem.selection(f)! == (2, 6))
        UISystem.updateLineEdits(&w, pointer: at(900, down: false), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        #expect(w.get(LineEdit.self, for: e)?.selecting == false && w.get(LineEdit.self, for: e)?.focused == true)
        UISystem.updateLineEdits(&w, pointer: nil, typed: "Z", backspaces: 0, enters: 0)
        #expect(w.get(LineEdit.self, for: e)?.text == "abZ", "digitar substitui a seleção feita com o mouse")
    }

    @Test func clickWithoutDraggingLeavesNoSelectionAndOutsideClickUnfocuses() throws {
        var (w, e) = setup()
        UISystem.updateLineEdits(&w, pointer: at(-94 + 30, pressed: true), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        UISystem.updateLineEdits(&w, pointer: at(-94 + 30, down: false), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        #expect(w.get(LineEdit.self, for: e)?.anchor == -1)
        UISystem.updateLineEdits(&w, pointer: at(900, pressed: true), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        #expect(w.get(LineEdit.self, for: e)?.focused == false)
    }

    @Test func copyAndCutReturnTheSelectionAndPasteIsJustTypedText() throws {
        var (w, e) = setup(text: "hello world")
        UISystem.updateLineEdits(&w, pointer: at(0, pressed: true), typed: "", backspaces: 0, enters: 0)   // foca (cursor no fim)
        UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 0, enters: 0, home: true)
        for _ in 0..<5 { UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 0, enters: 0, moves: 1, extend: true) }
        let copied = UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 0, enters: 0, copy: true)
        #expect(copied == "hello" && w.get(LineEdit.self, for: e)?.text == "hello world", "copiar não apaga")
        let cut = UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 0, enters: 0, cut: true)
        #expect(cut == "hello" && w.get(LineEdit.self, for: e)?.text == " world")
        UISystem.updateLineEdits(&w, pointer: nil, typed: "hello", backspaces: 0, enters: 0)   // colar = texto digitado
        #expect(w.get(LineEdit.self, for: e)?.text == "hello world")
        #expect(UISystem.updateLineEdits(&w, pointer: nil, typed: "", backspaces: 0, enters: 0, copy: true) == nil, "sem seleção não copia")
    }
}

@Suite struct AspectFoldableAndAnimationTreeTests {
    @Test func aspectContainerFitsTheFirstChildKeepingTheRatio() throws {
        var w = World()
        var a = AspectContainer(); a.size = SIMD2(400, 300); a.ratio = 2   // 2:1 em 400×300 → 400×200
        let box = w.spawn(Transform(), a)
        var b = UIButton(); b.size = SIMD2(100, 50)
        let child = w.spawn(Transform(position: SIMD2(9, 9)), b)
        w.setParent(child, to: box)
        UISystem.updateAspectAndFoldables(&w, pointer: nil)
        #expect(w.get(Transform.self, for: child)?.scale == SIMD2<Float>(4, 4) && w.get(Transform.self, for: child)?.position == .zero)
        a.ratio = 0.5   // 1:2 → 150×300
        w.insert(a, to: box)
        UISystem.updateAspectAndFoldables(&w, pointer: nil)
        #expect(w.get(Transform.self, for: child)?.scale == SIMD2<Float>(1.5, 6))
    }

    @Test func foldableTogglesAndHidesItsChildren() throws {
        var w = World()
        var f = Foldable(); f.size = SIMD2(200, 100); f.headerHeight = 20
        let fold = w.spawn(Transform(), f)
        let kid = w.spawn(Transform(), UIButton()); w.setParent(kid, to: fold)
        TransformSystem.propagate(&w)
        UISystem.updateAspectAndFoldables(&w, pointer: nil)
        #expect(!UISystem.isHidden(kid, w))
        UISystem.updateAspectAndFoldables(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(0, 0), down: true, justPressed: true))   // corpo: nada
        #expect(w.get(Foldable.self, for: fold)?.folded == false)
        UISystem.updateAspectAndFoldables(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(0, -42), down: true, justPressed: true))   // título (−50…−30)
        #expect(w.get(Foldable.self, for: fold)?.folded == true && UISystem.isHidden(kid, w))
        UISystem.updateAspectAndFoldables(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(0, -8), down: true, justPressed: true))   // dobrado: o título sobe (−10…10)
        #expect(w.get(Foldable.self, for: fold)?.folded == false && !UISystem.isHidden(kid, w))
    }

    @Test func animationTreeTravelsAlongTransitionsAndAutoAdvances() throws {
        var w = World()
        var p = AnimationPlayer(); p.finished = true
        let player = w.spawn(Transform(), p)
        var t = AnimationTree(); t.player = player
        t.states = "idle=idle_anim\nrun=run_anim\nattack=attack_anim"
        t.transitions = "idle>run\nrun>idle\nrun>attack\nattack>idle:auto"
        let tree = w.spawn(Transform(), t)
        AnimationTreeSystem.update(&w)
        #expect(w.get(AnimationTree.self, for: tree)?.current == "idle" && w.get(AnimationPlayer.self, for: player)?.animation == "idle_anim")
        #expect(w.get(AnimationPlayer.self, for: player)?.playing == true && w.get(AnimationPlayer.self, for: player)?.finished == false)
        var cur = try #require(w.get(AnimationTree.self, for: tree)); cur.travel = "attack"; w.insert(cur, to: tree)
        AnimationTreeSystem.update(&w)   // idle → run (1º passo do caminho idle>run>attack)
        #expect(w.get(AnimationTree.self, for: tree)?.current == "run" && w.get(AnimationTree.self, for: tree)?.travel == "attack")
        AnimationTreeSystem.update(&w)
        #expect(w.get(AnimationTree.self, for: tree)?.current == "attack" && w.get(AnimationTree.self, for: tree)?.travel == "")
        #expect(w.get(AnimationPlayer.self, for: player)?.animation == "attack_anim")
        var pl = try #require(w.get(AnimationPlayer.self, for: player)); pl.finished = true; w.insert(pl, to: player)
        AnimationTreeSystem.update(&w)   // `:auto` volta para idle
        #expect(w.get(AnimationTree.self, for: tree)?.current == "idle")
        cur = try #require(w.get(AnimationTree.self, for: tree)); cur.travel = "inexistente"; w.insert(cur, to: tree)
        AnimationTreeSystem.update(&w)
        #expect(w.get(AnimationTree.self, for: tree)?.current == "idle" && w.get(AnimationTree.self, for: tree)?.travel == "")
    }

    @Test func doubleClickSelectsTheWord() throws {
        var w = World()
        var f = LineEdit(); f.size = SIMD2(300, 20); f.text = "foo barbaz qux"
        let e = w.spawn(Transform(), f)
        TransformSystem.propagate(&w)
        let measure: (LineEdit, Float) -> Int = { _, x in Int((x / 10).rounded()) }
        // clique em x = 6 + 85 → caractere 8..9 (dentro de "barbaz", índices 4…10)
        let x: Float = -150 + 6 + 85
        UISystem.updateLineEdits(&w, pointer: UIPointer(canvas: .zero, world: SIMD2(x, 0), down: true, justPressed: true, doubleClick: true), typed: "", backspaces: 0, enters: 0, caretAt: measure)
        let r = try #require(w.get(LineEdit.self, for: e))
        #expect(UISystem.selection(r)! == (4, 10), "seleciona \"barbaz\"")
    }
}
