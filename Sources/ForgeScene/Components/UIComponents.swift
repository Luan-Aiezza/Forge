// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// Look/behavior of `button`: plain button, `CheckBox` (toggles by itself), `TextureButton` (draws `texture` instead of the box),
/// `OptionButton` (each click advances `selected` through the lines of `options`) and `MenuButton` (opens a list of `options` below; choosing
/// a line sets `selected` and raises `pressed` for one step).
public enum ButtonStyle: String, FieldEnum { case button, checkBox, textureButton, optionButton, menuButton, link, colorButton }

public enum ContainerLayout: String, FieldEnum { case vertical, horizontal, grid, center, flow, flowVertical }

/// Button (`Button`): box of `size` pixels **centered** on the entity with `text`. `hover`/`down` are outputs; `pressed` is `true`
/// for one step when released over the button (read the component). With `toggle`, `isOn` flips on each click.
@Component("button")
public struct UIButton: Equatable {
    @Prop(multiline: true) public var text: String = "Button"
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(120, 40)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    public var style: ButtonStyle = .button
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    /// `optionButton`: one option per line.
    @Prop(multiline: true) public var options: String = ""
    public var selected: Int = 0
    public var disabled = false
    public var toggle = false
    public var normalColor: SIMD4<Float> = SIMD4(0.25, 0.27, 0.33, 1)
    public var hoverColor: SIMD4<Float> = SIMD4(0.33, 0.36, 0.44, 1)
    public var pressedColor: SIMD4<Float> = SIMD4(0.16, 0.18, 0.23, 1)
    public var disabledColor: SIMD4<Float> = SIMD4(0.2, 0.2, 0.2, 0.6)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var hover = false
    @Prop(usage: .readOnly) public var down = false
    @Prop(usage: .readOnly) public var pressed = false
    /// Keyboard focus (Tab/Shift+Tab moves, Enter/Space activates).
    @Prop(usage: .readOnly) public var focused = false
    /// `menuButton`: the list is open.
    @Prop(usage: .readOnly) public var isOpen = false
    public var isOn = false
    /// `ButtonGroup`: toggle buttons that share a non-empty `group` behave like radio buttons (turning one on turns the others off).
    public var group: String = ""
    /// `colorButton` (`ColorPickerButton`): the swatch color; if the button has a `colorPicker` child, it is shown while `isOpen` and its
    /// color is mirrored here.
    public var swatch: SIMD4<Float> = SIMD4(1, 1, 1, 1)
    public init() {}
}

public enum ProgressFill: String, FieldEnum { case leftToRight, rightToLeft, topToBottom, bottomToTop }

/// Progress bar (`ProgressBar`): `value` between `minValue` and `maxValue`, filled left to right.
@Component("progressBar")
public struct ProgressBar: Equatable {
    @Prop(animatable: true) public var value: Float = 50
    public var minValue: Float = 0
    public var maxValue: Float = 100
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(160, 16)
    public var fillColor: SIMD4<Float> = SIMD4(0.3, 0.8, 0.4, 1)
    public var backColor: SIMD4<Float> = SIMD4(0.12, 0.12, 0.14, 1)
    /// `TextureProgressBar`: with `progress`, textures replace the colors — `under` is the (optional) background and `progress` is shown cropped
    /// according to `value`, in the direction of `fillMode`.
    @Prop(assetKind: "texture") public var under: AssetRef = AssetRef(path: "")
    @Prop(assetKind: "texture") public var progress: AssetRef = AssetRef(path: "")
    public var fillMode: ProgressFill = .leftToRight
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}

    /// 0…1.
    public var ratio: Float { maxValue > minValue ? min(max((value - minValue) / (maxValue - minValue), 0), 1) : 0 }
}

/// Layout container (`VBoxContainer`/`HBoxContainer`/`GridContainer`/`MarginContainer`): positions the **direct children** that have a
/// size (`button`, `progressBar`, `sprite`, another `container`; `text` does not count) in a column, row or grid. The container's origin is the
/// top-left corner; each child is **centered** in its cell. `padding` is the inner margin.
@Component("container")
public struct UIContainer: Equatable {
    public var layout: ContainerLayout = .vertical
    @Prop(min: 0) public var separation: Float = 8
    @Prop(min: 1) public var columns: Int = 2
    @Prop(min: 0) public var padding: Float = 0
    /// `PanelContainer`: background color behind the children (alpha 0 = no background).
    public var background: SIMD4<Float> = .zero
    /// `flow` (`HFlowContainer`): width at which the row wraps; `flowVertical` (`VFlowContainer`): height at which the column wraps.
    @Prop(min: 1) public var wrapWidth: Float = 300
    /// Resulting size (output).
    @Prop(usage: .readOnly) public var size: SIMD2<Float> = .zero
    public init() {}
}

/// Single-line text field (`LineEdit`): clicking it focuses it; typed text goes at the end; Backspace deletes; Enter raises `submitted`
/// (one step). Caret and selection are driven by `UISystem.updateLineEdits`.
@Component("lineEdit")
public struct LineEdit: Equatable {
    @Prop(multiline: false) public var text: String = ""
    public var placeholder: String = ""
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(200, 32)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 0) public var maxLength: Int = 0
    public var editable = true
    /// `TextEdit`: Enter inserts a line break instead of raising `submitted`.
    public var multiline = false
    /// Caret position in characters (−1 = at the end) and selection anchor (−1 = no selection; selection = between `anchor` and `caret`).
    public var caret: Int = -1
    public var anchor: Int = -1
    /// Selecting with the mouse (drag in progress).
    @Prop(usage: .readOnly) public var selecting = false
    public var backColor: SIMD4<Float> = SIMD4(0.1, 0.11, 0.14, 1)
    public var focusColor: SIMD4<Float> = SIMD4(0.16, 0.2, 0.3, 1)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var focused = false
    @Prop(usage: .readOnly) public var submitted = false
    public init() {}
}

/// Scrollable area (`ScrollContainer`): shows `size` pixels (centered on the entity) of the **first child** (the content, usually a
/// `container` with its origin at the top-left corner), clipping what overflows the box. The mouse wheel with the pointer over it
/// changes `scroll`; the system positions the content at `−scroll` and clamps `scroll` to the content size.
@Component("scrollContainer")
public struct ScrollContainer: Equatable {
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(200, 200)
    @Prop(animatable: true) public var scroll: SIMD2<Float> = .zero
    @Prop(min: 0) public var wheelStep: Float = 24
    public init() {}
}

/// List (`ItemList`) and tree (`Tree`): one line of `items` per item. With `tree`, indentation is the number of space pairs (or tabs) at the
/// start of the line; an item with children has an arrow and folds/unfolds when it is clicked (`collapsed`: comma-separated indices).
/// An item may start with `@path.png ` to show a 16 px icon before the text. Clicking a
/// line selects it (`selected`, −1 = none) and raises `activated` for one step. The mouse wheel scrolls `scrollRow`.
@Component("itemList")
public struct ItemList: Equatable {
    @Prop(multiline: true) public var items: String = "Item 1\nItem 2\nItem 3"
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(200, 120)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 8) public var rowHeight: Float = 22
    public var tree = false
    /// Columns: each item's cells are separated by `|`; columns split the width (after indentation) into equal parts.
    @Prop(min: 1) public var columns: Int = 1
    public var selected: Int = -1
    public var collapsed: String = ""
    @Prop(min: 0) public var scrollRow: Int = 0
    public var backColor: SIMD4<Float> = SIMD4(0.1, 0.11, 0.14, 1)
    public var selectColor: SIMD4<Float> = SIMD4(0.25, 0.4, 0.7, 1)
    public var hoverColor: SIMD4<Float> = SIMD4(0.18, 0.2, 0.26, 1)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var hoverRow = -1
    @Prop(usage: .readOnly) public var activated = false
    public init() {}
}

/// Theme (`Theme`): applies to **all descendants** of the entity with `button`, `progressBar`, `lineEdit` and `itemList`; their
/// color/font fields are overwritten every step.
@Component("uiTheme")
public struct UITheme: Equatable {
    public var normalColor: SIMD4<Float> = SIMD4(0.25, 0.27, 0.33, 1)
    public var hoverColor: SIMD4<Float> = SIMD4(0.33, 0.36, 0.44, 1)
    public var pressedColor: SIMD4<Float> = SIMD4(0.16, 0.18, 0.23, 1)
    public var textColor: SIMD4<Float> = .one
    public var backColor: SIMD4<Float> = SIMD4(0.1, 0.11, 0.14, 1)
    public var accentColor: SIMD4<Float> = SIMD4(0.3, 0.8, 0.4, 1)
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    public init() {}
}

/// Slider (`HSlider`/`VSlider`): dragging with the pointer changes `value` (rounded to `step`). `size` is the track box.
@Component("slider")
public struct Slider: Equatable {
    @Prop(animatable: true) public var value: Float = 0
    public var minValue: Float = 0
    public var maxValue: Float = 100
    /// 0 = continuous.
    @Prop(min: 0) public var step: Float = 1
    public var vertical = false
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(160, 20)
    public var trackColor: SIMD4<Float> = SIMD4(0.12, 0.12, 0.14, 1)
    public var fillColor: SIMD4<Float> = SIMD4(0.3, 0.6, 0.9, 1)
    public var handleColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var dragging = false
    @Prop(usage: .readOnly) public var changed = false
    public init() {}

    /// 0…1.
    public var ratio: Float { maxValue > minValue ? min(max((value - minValue) / (maxValue - minValue), 0), 1) : 0 }
}

/// Number field with arrows (`SpinBox`): clicking the top half of the right strip adds `step`, the bottom half subtracts; `value` stays between
/// `minValue` and `maxValue`.
@Component("spinBox")
public struct SpinBox: Equatable {
    @Prop(animatable: true) public var value: Float = 0
    public var minValue: Float = 0
    public var maxValue: Float = 100
    @Prop(min: 0) public var step: Float = 1
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(100, 28)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    public var backColor: SIMD4<Float> = SIMD4(0.1, 0.11, 0.14, 1)
    public var arrowColor: SIMD4<Float> = SIMD4(0.25, 0.27, 0.33, 1)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var changed = false
    public init() {}
}

/// Nine-patch rectangle (`NinePatchRect`): stretches the center and sides of `texture` while keeping the corners of `margins`
/// (left, top, right, bottom, in texture pixels) — panels and buttons that scale without distorting the border.
@Component("ninePatch")
public struct NinePatch: Equatable {
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(128, 64)
    public var margins: SIMD4<Float> = SIMD4(8, 8, 8, 8)
    @Prop(animatable: true) public var tint: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Properties of any drawable item (`CanvasItem`): `visible = false` hides the entity **and its descendants** (and disables clicks
/// on them).
@Component("canvasItem")
public struct CanvasItem: Equatable {
    public var visible = true
    /// Color multiplied into the drawing of the entity and its descendants (`CanvasItem.modulate`); accumulates through the hierarchy.
    @Prop(animatable: true) public var modulate: SIMD4<Float> = .one
    public init() {}
}

/// Tabs (`TabContainer`): `tabs` (one name per line) and the **pages** are the direct children, in the same order; only the `current` one is
/// visible. The tab bar occupies the top of the `size` box (centered on the entity); clicking a tab selects it.
@Component("tabContainer")
public struct TabContainer: Equatable {
    @Prop(multiline: true) public var tabs: String = "Aba 1\nAba 2"
    public var current: Int = 0
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(300, 200)
    @Prop(min: 8) public var tabHeight: Float = 28
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    public var backColor: SIMD4<Float> = SIMD4(0.1, 0.11, 0.14, 1)
    public var tabColor: SIMD4<Float> = SIMD4(0.18, 0.2, 0.26, 1)
    public var currentColor: SIMD4<Float> = SIMD4(0.3, 0.4, 0.65, 1)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var changed = false
    public init() {}
}

/// Color picker (`ColorPicker`): swatch and four bars (R, G, B, A); dragging on a bar changes that channel of `color`.
@Component("colorPicker")
public struct ColorPicker: Equatable {
    @Prop(animatable: true) public var color: SIMD4<Float> = SIMD4(1, 0.5, 0.2, 1)
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(160, 120)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var changed = false
    /// Channel being dragged (0…3) or −1.
    @Prop(usage: .readOnly) public var dragging = -1
    public init() {}

    /// Geometry shared by drawing and clicking: the swatch takes 40% of the height and the 4 bars split the rest.
    public func barRect(_ i: Int) -> (y: Float, height: Float) {
        let top = -size.y / 2 + size.y * 0.4
        let h = (size.y * 0.6) / 4
        return (top + Float(i) * h, h)
    }
}

/// Formatted text (`RichTextLabel`) with BBCode: `[color=#ff8800]…[/color]` (hex or `red`, `green`, `blue`, `yellow`, `white`, `gray`, `orange`,
/// `cyan`, `magenta`), `[u]…[/u]` (underline), `[b]` (synthesized bold: the glyph is drawn twice, offset by 0.7 px), `[i]` (italic synthesized by slanting),
/// `[br]` and line breaks. Wraps by words with `maxWidth`.
@Component("richText")
public struct RichText: Equatable {
    @Prop(multiline: true) public var text: String = "Text with [color=#ffcc00]color[/color] and [u]underline[/u]"
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 1, step: 1) public var size: Float = 16
    public var color: SIMD4<Float> = .one
    /// Width (px) at which the text wraps between words; 0 = no automatic wrapping.
    @Prop(min: 0) public var maxWidth: Float = 0
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// 2D bone (`Bone2D`): a transform node with `length` (pixels along the local X axis) — a joint for hand-made skeletons (the
/// bone's rotation moves its children). Does not deform polygons by itself.
@Component("bone2d")
public struct Bone2D: Equatable {
    @Prop(min: 0) public var length: Float = 32
    public init() {}
}

/// Skeleton root (`Skeleton2D`): groups child `bone2d`s; `restPose` stores the rest rotations (one per bone, in pre-order,
/// space-separated) to return to the original pose with `SkeletonSystem.resetPose`.
@Component("skeleton2d")
public struct Skeleton2D: Equatable {
    public var restPose: String = ""
    public init() {}
}

/// Draggable splitter (`HSplitContainer`/`VSplitContainer`): the **first two children** fill the two parts of the `size` box (centered on the
/// entity; each child is centered in its part); dragging the bar changes `ratio`.
@Component("splitContainer")
public struct SplitContainer: Equatable {
    public var vertical = false
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(300, 200)
    @Prop(min: 0, max: 1, step: 0.01, animatable: true) public var ratio: Float = 0.5
    @Prop(min: 1) public var dividerWidth: Float = 6
    public var dividerColor: SIMD4<Float> = SIMD4(0.3, 0.32, 0.4, 1)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var dragging = false
    public init() {}
}

/// Aspect-ratio container (`AspectRatioContainer`): the **first child** is scaled to fit the `size` box keeping `ratio` (width ÷
/// height) and centered in it.
@Component("aspectContainer")
public struct AspectContainer: Equatable {
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(300, 200)
    @Prop(min: 0.01) public var ratio: Float = 1.7777778
    public init() {}
}

/// Foldable container (`FoldableContainer`): clickable title bar (`title`) and, below it, the children — hidden (`canvasItem`) when
/// `folded`. The `size` box is centered on the entity; children use the top-left corner of the content as origin.
@Component("foldable")
public struct Foldable: Equatable {
    public var title: String = "Section"
    public var folded = false
    /// `FoldableGroup`: unfolding a container turns the others with the same non-empty `group` folded.
    public var group: String = ""
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(260, 160)
    @Prop(min: 8) public var headerHeight: Float = 28
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    public var headerColor: SIMD4<Float> = SIMD4(0.2, 0.22, 0.3, 1)
    public var backColor: SIMD4<Float> = SIMD4(0.1, 0.11, 0.14, 0.95)
    public var textColor: SIMD4<Float> = .one
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var changed = false
    public init() {}
}

/// Animation state machine (`AnimationTree` + `AnimationNodeStateMachine`): `states` maps state → animation of the target `animationPlayer`
/// (`name=animation`, one per line); `transitions` lists the allowed passages (`from>to`, and `from>to:auto` advances by itself
/// when the animation ends). `travel` requests a state: if a path exists through transitions, `current` changes (and the animation switches).
@Component("animationTree")
public struct AnimationTree: Equatable {
    public var player: Entity?
    @Prop(multiline: true) public var states: String = ""
    @Prop(multiline: true) public var transitions: String = ""
    /// Initial/current state.
    public var current: String = ""
    /// Requested state (cleared by the system when reached or impossible).
    public var travel: String = ""
    @Prop(usage: .readOnly) public var changed = false
    public init() {}
}
