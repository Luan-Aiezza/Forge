// Copyright © 2026 Luan Aiezza.

import ForgeCore
import ForgeMath

/// Aparência/comportamento do `button`: botão comum, `CheckBox` (liga/desliga sozinho), `TextureButton` (desenha `texture` em vez da caixa)
/// `OptionButton` (cada clique avança `selected` pelas linhas de `options`) e `MenuButton` (abre uma lista de `options` abaixo; escolher
/// uma linha define `selected` e liga `pressed` por um passo).
public enum ButtonStyle: String, FieldEnum { case button, checkBox, textureButton, optionButton, menuButton, link }

public enum ContainerLayout: String, FieldEnum { case vertical, horizontal, grid, center, flow }

/// Botão (`Button`): caixa de `size` pixels **centrada** na entidade com `text`. `hover`/`down` são saídas; `pressed` vale `true`
/// por um passo ao soltar sobre o botão (use `onFramePoint`/leitura do componente). Com `toggle`, `isOn` alterna a cada clique.
@Component("button")
public struct UIButton: Equatable {
    @Prop(multiline: true) public var text: String = "Botão"
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(120, 40)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    public var style: ButtonStyle = .button
    @Prop(assetKind: "texture") public var texture: AssetRef = AssetRef(path: "")
    /// `optionButton`: uma opção por linha.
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
    /// Foco do teclado (Tab/Shift+Tab muda, Enter/Espaço aciona).
    @Prop(usage: .readOnly) public var focused = false
    /// `menuButton`: a lista está aberta.
    @Prop(usage: .readOnly) public var isOpen = false
    public var isOn = false
    public init() {}
}

public enum ProgressFill: String, FieldEnum { case leftToRight, rightToLeft, topToBottom, bottomToTop }

/// Barra de progresso (`ProgressBar`): `value` entre `minValue` e `maxValue`, preenchida da esquerda para a direita.
@Component("progressBar")
public struct ProgressBar: Equatable {
    @Prop(animatable: true) public var value: Float = 50
    public var minValue: Float = 0
    public var maxValue: Float = 100
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(160, 16)
    public var fillColor: SIMD4<Float> = SIMD4(0.3, 0.8, 0.4, 1)
    public var backColor: SIMD4<Float> = SIMD4(0.12, 0.12, 0.14, 1)
    /// `TextureProgressBar`: com `progress`, as texturas substituem as cores — `under` é o fundo (opcional) e `progress` aparece recortada
    /// conforme `value`, na direção de `fillMode`.
    @Prop(assetKind: "texture") public var under: AssetRef = AssetRef(path: "")
    @Prop(assetKind: "texture") public var progress: AssetRef = AssetRef(path: "")
    public var fillMode: ProgressFill = .leftToRight
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}

    /// 0…1.
    public var ratio: Float { maxValue > minValue ? min(max((value - minValue) / (maxValue - minValue), 0), 1) : 0 }
}

/// Contêiner de layout (`VBoxContainer`/`HBoxContainer`/`GridContainer`/`MarginContainer`): posiciona os **filhos diretos** que têm
/// tamanho (`button`, `progressBar`, `sprite`, `text` não conta, outro `container`) em coluna, linha ou grade. A origem do contêiner é o
/// canto superior esquerdo; cada filho fica **centrado** na sua célula. `padding` é a margem interna.
@Component("container")
public struct UIContainer: Equatable {
    public var layout: ContainerLayout = .vertical
    @Prop(min: 0) public var separation: Float = 8
    @Prop(min: 1) public var columns: Int = 2
    @Prop(min: 0) public var padding: Float = 0
    /// `PanelContainer`: cor de fundo atrás dos filhos (alfa 0 = sem fundo).
    public var background: SIMD4<Float> = .zero
    /// `flow` (`HFlowContainer`): largura em que a linha quebra.
    @Prop(min: 1) public var wrapWidth: Float = 300
    /// Tamanho resultante (saída).
    @Prop(usage: .readOnly) public var size: SIMD2<Float> = .zero
    public init() {}
}

/// Campo de texto de uma linha (`LineEdit`): clicar nele dá foco; o texto digitado entra no fim; Backspace apaga; Enter dispara `submitted`
/// (um passo). Sem cursor móvel nem seleção.
@Component("lineEdit")
public struct LineEdit: Equatable {
    @Prop(multiline: false) public var text: String = ""
    public var placeholder: String = ""
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(200, 32)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 0) public var maxLength: Int = 0
    public var editable = true
    /// `TextEdit`: Enter insere uma quebra de linha em vez de disparar `submitted`.
    public var multiline = false
    /// Posição do cursor em caracteres (−1 = no fim) e âncora da seleção (−1 = sem seleção; seleção = entre `anchor` e `caret`).
    public var caret: Int = -1
    public var anchor: Int = -1
    /// Selecionando com o mouse (arrasto em andamento).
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

/// Área rolável (`ScrollContainer`): mostra `size` pixels (centrada na entidade) do **primeiro filho** (o conteúdo, normalmente um
/// `container` com a origem no canto superior esquerdo), recortando o que passa da caixa. A roda do mouse com o ponteiro em cima
/// muda `scroll`; o sistema posiciona o conteúdo em `−scroll` e limita `scroll` ao tamanho do conteúdo.
@Component("scrollContainer")
public struct ScrollContainer: Equatable {
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(200, 200)
    @Prop(animatable: true) public var scroll: SIMD2<Float> = .zero
    @Prop(min: 0) public var wheelStep: Float = 24
    public init() {}
}

/// Lista (`ItemList`) e árvore (`Tree`): uma linha de `items` por item. Com `tree`, o recuo é o número de pares de espaços (ou tabs) no
/// começo da linha; um item com filhos tem seta e dobra/desdobra ao clicar nela (`collapsed`: índices separados por vírgula). Clicar numa
/// Um item pode começar com `@caminho.png ` para mostrar um ícone de 16 px antes do texto. Clicar numa
/// linha a seleciona (`selected`, −1 = nenhuma) e liga `activated` por um passo. A roda do mouse rola `scrollRow`.
@Component("itemList")
public struct ItemList: Equatable {
    @Prop(multiline: true) public var items: String = "Item 1\nItem 2\nItem 3"
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(200, 120)
    @Prop(min: 1, step: 1) public var fontSize: Float = 16
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 8) public var rowHeight: Float = 22
    public var tree = false
    /// Colunas: as células de cada item são separadas por `|`; as colunas dividem a largura (depois do recuo) em partes iguais.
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

/// Tema (`Theme`): vale para **todos os descendentes** da entidade com `button`, `progressBar`, `lineEdit` e `itemList`; os campos
/// de cor/fonte deles são sobrescritos a cada passo.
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

/// Controle deslizante (`HSlider`/`VSlider`): arrastar com o ponteiro muda `value` (arredondado a `step`). `size` é a caixa do trilho.
@Component("slider")
public struct Slider: Equatable {
    @Prop(animatable: true) public var value: Float = 0
    public var minValue: Float = 0
    public var maxValue: Float = 100
    /// 0 = contínuo.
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

/// Campo numérico com setas (`SpinBox`): clicar na metade de cima da faixa direita soma `step`, na de baixo subtrai; `value` fica entre
/// `minValue` e `maxValue`.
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

/// Retângulo de nove partes (`NinePatchRect`): estica o centro e os lados da `texture` mantendo os cantos de `margins`
/// (esquerda, cima, direita, baixo, em pixels da textura) — painéis e botões que escalam sem distorcer a borda.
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

/// Propriedades de qualquer item de desenho (`CanvasItem`): `visible = false` esconde a entidade **e os descendentes** (e desliga o
/// clique neles).
@Component("canvasItem")
public struct CanvasItem: Equatable {
    public var visible = true
    /// Cor multiplicada nos desenhos da entidade e dos descendentes (`CanvasItem.modulate`); se acumula pela hierarquia.
    @Prop(animatable: true) public var modulate: SIMD4<Float> = .one
    public init() {}
}

/// Abas (`TabContainer`): `tabs` (um nome por linha) e as **páginas** são os filhos diretos, na mesma ordem; só a de `current` fica
/// visível. A barra de abas ocupa o topo da caixa `size` (centrada na entidade); clicar numa aba a escolhe.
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

/// Seletor de cor (`ColorPicker`): amostra e quatro barras (R, G, B, A); arrastar numa barra muda o canal de `color`.
@Component("colorPicker")
public struct ColorPicker: Equatable {
    @Prop(animatable: true) public var color: SIMD4<Float> = SIMD4(1, 0.5, 0.2, 1)
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(160, 120)
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    @Prop(usage: .readOnly) public var changed = false
    /// Canal em arrasto (0…3) ou −1.
    @Prop(usage: .readOnly) public var dragging = -1
    public init() {}

    /// Geometria compartilhada pelo desenho e pelo clique: a amostra ocupa 40 % da altura e as 4 barras dividem o resto.
    public func barRect(_ i: Int) -> (y: Float, height: Float) {
        let top = -size.y / 2 + size.y * 0.4
        let h = (size.y * 0.6) / 4
        return (top + Float(i) * h, h)
    }
}

/// Texto formatado (`RichTextLabel`) com BBCode: `[color=#ff8800]…[/color]` (hex ou `red`, `green`, `blue`, `yellow`, `white`, `gray`, `orange`,
/// `cyan`, `magenta`), `[u]…[/u]` (sublinhado), `[b]` (negrito sintetizado: o glifo é desenhado duas vezes, 0,7 px deslocado), `[i]` (itálico sintetizado por inclinação),
/// `[br]` e quebras de linha. Quebra por palavras com `maxWidth`.
@Component("richText")
public struct RichText: Equatable {
    @Prop(multiline: true) public var text: String = "Texto [color=#ffcc00]colorido[/color] e [u]sublinhado[/u]"
    @Prop(assetKind: "font") public var font: AssetRef = AssetRef(path: "")
    @Prop(min: 1, step: 1) public var size: Float = 16
    public var color: SIMD4<Float> = .one
    /// Largura (px) em que o texto quebra entre palavras; 0 = sem quebra automática.
    @Prop(min: 0) public var maxWidth: Float = 0
    public var layer: Int = 0
    @Prop(animatable: true) public var z: Int = 0
    public init() {}
}

/// Osso 2D (`Bone2D`): um nó de transformação com `length` (pixels ao longo do eixo X local) — junta para esqueletos feitos à mão (a
/// rotação do osso move os filhos). Não deforma polígonos sozinho.
@Component("bone2d")
public struct Bone2D: Equatable {
    @Prop(min: 0) public var length: Float = 32
    public init() {}
}

/// Raiz de um esqueleto (`Skeleton2D`): agrupa `bone2d` filhos; `restPose` guarda as rotações de repouso (uma por osso, em pré-ordem,
/// separadas por espaço) para voltar à pose original com `SkeletonSystem.resetPose`.
@Component("skeleton2d")
public struct Skeleton2D: Equatable {
    public var restPose: String = ""
    public init() {}
}

/// Divisor arrastável (`HSplitContainer`/`VSplitContainer`): os **dois primeiros filhos** ocupam as duas partes da caixa `size` (centrada na
/// entidade; cada filho fica centrado na sua parte); arrastar a barra muda `ratio`.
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

/// Contêiner de proporção (`AspectRatioContainer`): o **primeiro filho** é escalado para caber na caixa `size` mantendo `ratio` (largura ÷
/// altura) e centrado nela.
@Component("aspectContainer")
public struct AspectContainer: Equatable {
    @Prop(min: 1) public var size: SIMD2<Float> = SIMD2(300, 200)
    @Prop(min: 0.01) public var ratio: Float = 1.7777778
    public init() {}
}

/// Contêiner dobrável (`FoldableContainer`): barra de título clicável (`title`) e, abaixo dela, os filhos — escondidos (`canvasItem`) quando
/// `folded`. A caixa `size` é centrada na entidade; os filhos usam a origem no canto superior esquerdo do conteúdo.
@Component("foldable")
public struct Foldable: Equatable {
    public var title: String = "Seção"
    public var folded = false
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

/// Máquina de estados de animação (`AnimationTree` + `AnimationNodeStateMachine`): `states` mapeia estado → animação do `animationPlayer`
/// apontado (`nome=animação`, uma por linha); `transitions` lista as passagens permitidas (`de>para`, e `de>para:auto` avança sozinha
/// quando a animação termina). `travel` pede um estado: se houver caminho por transições, o `current` muda (e a animação troca).
@Component("animationTree")
public struct AnimationTree: Equatable {
    public var player: Entity?
    @Prop(multiline: true) public var states: String = ""
    @Prop(multiline: true) public var transitions: String = ""
    /// Estado inicial/atual.
    public var current: String = ""
    /// Estado pedido (limpo pelo sistema quando atendido ou impossível).
    public var travel: String = ""
    @Prop(usage: .readOnly) public var changed = false
    public init() {}
}
