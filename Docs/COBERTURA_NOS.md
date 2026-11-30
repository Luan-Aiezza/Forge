# Cobertura dos nós do Godot

Comparação, classe a classe, entre os nós 2D e de interface do Godot 4 e o Forge (2026-11-29). **✅** = existe (componente e modelo no
catálogo); **◐** = existe com limitação anotada; **✗** = não existe. Onde há ✗, a coluna "motivo" diz se é decisão de escopo ou trabalho
que falta.

## Base

| Godot | Forge | |
|---|---|---|
| `Node`, `Node2D`, `Marker2D` | `node`, `node2d`, `marker2d` | ✅ |
| `CanvasItem` (`visible`, `modulate`) | `canvasItem` | ✅ (`self_modulate`, `z_as_relative`, materiais por nó: ✗) |
| `CanvasLayer` | `canvasLayer` | ✅ |
| `CanvasModulate` | `canvasModulate` | ✅ |
| `Timer` | `timer` | ✅ |
| `RemoteTransform2D` | `remoteTransform` | ✅ |
| `Viewport`, `SubViewport`, `Window` | — | ✗ sem render para textura (trabalho que falta) |
| `AnimationPlayer` | `animationPlayer` + `animationLibrary` | ◐ trilhas de propriedade (linear/degrau); sem trilhas de método/áudio/bezier |
| `Tween` | `TweenSystem` (`GameRuntime.tweens.start`) | ◐ por código (como no Godot, não é nó): propriedade única, atraso, 13 curvas, callback; sem *chains*/paralelo |
| `AnimationTree` | `animationTree` | ◐ máquina de estados (`travel` por transições, `:auto`); sem *blend spaces*/BlendTree nem cruzamento entre animações |
| `HTTPRequest`, `ResourcePreloader`, `Node` de rede | — | ✗ fora de escopo (use `URLSession`/SwiftPM) |

## Visual 2D

| Godot | Forge | |
|---|---|---|
| `Sprite2D` (+ região, flip, `normal_map`) | `sprite` | ◐ sem `hframes/vframes`/`offset` por quadro (use `region` ou `AnimatedSprite2D`) |
| `AnimatedSprite2D` | `animatedSprite` + `SpriteFrames` | ✅ |
| `Label` | `text` | ✅ |
| `RichTextLabel` | `richText` | ◐ BBCode `color`, `u`, `b`, `i`, `br` (negrito/itálico sintetizados), quebra por palavras (`maxWidth`); sem imagens, links nem tabelas |
| `TileMapLayer` | `tilemap` (quadrado, isométrico, hexagonal) | ◐ sem física/navegação por tile nem terrenos |
| `Line2D` | `line` | ◐ polilinha reta ou suave (`smooth`) de cor sólida; sem textura, pontas arredondadas nem gradiente |
| `Polygon2D` | `polygon` | ◐ cor sólida, côncavo por *ear clipping*; sem textura nem *skinning* |
| `CPUParticles2D`, `GPUParticles2D` | `particleEmitter` (CPU) | ◐ emissor básico |
| `Parallax2D` / `ParallaxBackground` | `parallax` | ✅ (`ParallaxBackground` = `canvasLayer` + `parallax`) |
| `Camera2D` | `camera` | ◐ zoom, `offset`, suavização, limites; sem *drag margins* nem rotação suavizada |
| `PointLight2D`, `DirectionalLight2D` | `light` | ◐ difusa + especular nos sprites com `normalMap` (até 8 luzes), sombras duras |
| `LightOccluder2D` | `lightOccluder` | ✅ |
| `Skeleton2D`, `Bone2D` | `skeleton2d`, `bone2d` | ◐ hierarquia, pose de repouso; sem deformação de polígonos nem IK |
| `MeshInstance2D`, `MultiMeshInstance2D`, `CanvasGroup`, `BackBufferCopy` | — | ✗ trabalho que falta (exigem malhas/passes de composição) |
| `VisibleOnScreenNotifier2D` | `visibilityNotifier` | ✅ (`VisibleOnScreenEnabler2D`: ✗) |

## Física, caminhos e navegação

| Godot | Forge | |
|---|---|---|
| `StaticBody2D`, `RigidBody2D`, `CharacterBody2D`, `AnimatableBody2D` | `collider` + `rigidBody`/`characterBody` | ✅ |
| `Area2D` | `collider.isTrigger` | ◐ detecta entrada/saída; sem sobrescrever gravidade/amortecimento |
| `CollisionShape2D` | `collisionShape` | ✅ caixa, círculo, cápsula (`SegmentShape` da física não é exposto) |
| `CollisionPolygon2D` | `collisionShape`/`collider` com `shape = polygon` | ✅ côncavo (triangulado) |
| `RayCast2D`, `ShapeCast2D` | `rayCast`, `shapeCast` | ✅ (`shapeCast`: sem polígono nem normal) |
| `PinJoint2D`, `DampedSpringJoint2D`, `GrooveJoint2D` | `pinJoint`, `springJoint`, `grooveJoint` | ✅ porta do `godot_joints_2d.cpp` (`disable_collision` entre os corpos: ✗) |
| `Path2D`, `PathFollow2D` | `path`, `pathFollow` | ◐ polilinha ou curva suave Catmull-Rom (`smooth`); sem alças de Bézier por ponto |
| `NavigationRegion2D`, `NavigationAgent2D`, `NavigationLink2D`, `NavigationObstacle2D` | `navigationRegion`, `navigationAgent`, `navigationLink`, `navigationObstacle` | ◐ grade A\* sobre `tilemap` (quadrado, isométrico, hexagonal); sem malha de polígonos nem *avoidance* entre agentes |
| `TouchScreenButton` | — | ✗ o `button` já recebe toque como clique |

## Áudio

| Godot | Forge | |
|---|---|---|
| `AudioStreamPlayer` | `audioSource` | ✅ |
| `AudioStreamPlayer2D` | `audioSource.spatial` | ◐ ganho e pan por distância; sem Doppler nem *areas* de áudio |
| `AudioListener2D` | `audioListener` | ✅ |

## Interface (`Control`)

| Godot | Forge | |
|---|---|---|
| `Control`, `Panel`, `ColorRect`, `TextureRect`, `NinePatchRect`, `HSeparator`/`VSeparator` | modelos com `transform`, `sprite`, `ninePatch` | ✅ (sem âncoras/`size_flags`; layout por contêineres) |
| `Button`, `CheckBox`/`CheckButton`, `LinkButton`, `TextureButton`, `OptionButton`, `MenuButton` | `button.style` | ✅ |
| `LineEdit`, `TextEdit` | `lineEdit` (`multiline`) | ◐ cursor, seleção por teclado e mouse, copiar/recortar/colar (sistema); duplo clique seleciona a palavra; sem rolagem interna, desfazer nem `CodeEdit` |
| `Slider`, `SpinBox` | `slider`, `spinBox` | ✅ |
| `ScrollBar`, `ProgressBar`, `TextureProgressBar` | `progressBar` | ◐ `ScrollBar` ✗ (o `scrollContainer` rola pela roda) |
| `HBoxContainer`, `VBoxContainer`, `GridContainer`, `MarginContainer`, `CenterContainer`, `HFlowContainer` | `container.layout` | ✅ |
| `ScrollContainer`, `TabContainer` | `scrollContainer`, `tabContainer` | ✅ |
| `ItemList`, `Tree` | `itemList` (`tree`, `columns`) | ◐ sem edição de células nem seleção múltipla |
| `ColorPicker` | `colorPicker` | ◐ barras RGBA; sem roda de matiz nem `ColorPickerButton` |
| `Theme` | `uiTheme` | ◐ cores e fonte; sem estilos por estado (`StyleBox`) |
| `PanelContainer`, `HSplitContainer`/`VSplitContainer` | `container.background`, `splitContainer` | ✅ |
| `AcceptDialog`/`Popup`/`PopupMenu` | modelo "Diálogo" (Camada de Tela + `canvasItem.visible`), `menuButton` | ◐ sem foco modal nem arrastar a janela |
| `AspectRatioContainer`, `FoldableContainer` | `aspectContainer`, `foldable` | ✅ |
| `MenuBar` | modelo com `menuButton`s num contêiner horizontal | ◐ sem atalhos de teclado nem submenus |
| `GraphEdit`, `FileDialog`, `VideoStreamPlayer`, `SubViewportContainer`, `ReferenceRect` | — | ✗ trabalho que falta (para diálogos de arquivo e vídeo do sistema use SwiftUI com `ForgeStage`) |

Atualize esta tabela sempre que um tipo entrar ou sair do catálogo (`NodeCatalog+BuiltIn.swift`).
