# Do Godot para o Forge

O Forge segue o comportamento do Godot 4 onde isso faz sentido; estas são as diferenças.

## Nós

No editor você adiciona **nós** como no Godot (⇧⌘A, busca por nome ou pelo nome do Godot). Por baixo, um "nó" é uma entidade com os
componentes do tipo: *Sprite 2D* = `transform` + `sprite`; *Corpo Rígido 2D* = `transform` + `collider` + `rigidBody`; *Área 2D* = um `collider`
com `isTrigger`. A árvore mostra o tipo reconhecido de cada entidade, e "Mudar tipo" acrescenta os componentes que faltam. Você cria os
seus em `.forge/nodes/*.node.json` (veja `Docs/FORMATO.md`).

| Godot | Forge |
|---|---|
| `Node`, `Node2D`, `Marker2D` | Nó, Nó 2D, Marcador 2D |
| `Sprite2D`, `AnimatedSprite2D`, `Label` | Sprite 2D, Sprite Animado 2D, Texto |
| `TileMapLayer`, `CPUParticles2D`, `Camera2D` | Mapa de Tiles (+ isométrico/hexagonal), Partículas 2D, Câmera 2D |
| `StaticBody2D`, `RigidBody2D`, `CharacterBody2D`, `AnimatableBody2D`, `Area2D` | Corpo Estático, Rígido, de Personagem, Animável, Área 2D |
| `AudioStreamPlayer`, `AudioStreamPlayer2D` | Player de Áudio, Player de Áudio 2D |
| `Line2D`, `Polygon2D`, `Path2D`, `PathFollow2D`, `CanvasLayer`, `VisibleOnScreenNotifier2D`, `AnimationPlayer` | Componentes `line`, `polygon`, `path`, `pathFollow`, `canvasLayer`, `visibilityNotifier`, `animationPlayer` |
| `CheckBox`, `TextureButton`, `OptionButton`, `LineEdit`, `DirectionalLight2D` | `button.style`, `lineEdit`, `light.kind = directional` |
| `LightOccluder2D`, `ScrollContainer`, `TextEdit` | `lightOccluder` (+ `light.shadows`), `scrollContainer`, `lineEdit.multiline` |
| `CollisionPolygon2D`, `ShapeCast2D`, `PinJoint2D`, `DampedSpringJoint2D`, `GrooveJoint2D`, `RemoteTransform2D`, `AudioListener2D`, `Skeleton2D`/`Bone2D`, `RichTextLabel`, `TextureProgressBar`, `LinkButton` | veja [Docs/COBERTURA_NOS.md](../../../Docs/COBERTURA_NOS.md) |
| `TabContainer`, `MenuButton`, `ColorPicker`, `CanvasItem.visible` | `tabContainer`, `button.style = menuButton`, `colorPicker`, `canvasItem.visible` |
| `HSlider`, `VSlider`, `SpinBox`, `NinePatchRect`, `HSeparator` | `slider` (`vertical`), `spinBox`, `ninePatch`, sprite `builtin:white` |
| `ItemList`, `Tree`, `Theme` | `itemList` (`tree`), `uiTheme` |
| `CollisionShape2D` | `collisionShape` num filho do corpo (ou `collider` no próprio corpo) |
| `Control`, `Button`, `ProgressBar`, `VBoxContainer`/`HBoxContainer`/`GridContainer`/`MarginContainer`, `Panel`, `TextureRect` | `button`, `progressBar`, `container` (+ `sprite` para painel e imagem); sem foco, temas nem `LineEdit` |
| `PointLight2D`, `CanvasModulate` | `light`, `canvasModulate` (aproximação sem sombras) |
| `NavigationRegion2D`, `NavigationAgent2D` | `navigationRegion`, `navigationAgent` |
| `AStarGrid2D` | `AStarGrid` (ForgeMath) |
| `Timer`, `RayCast2D` | Temporizador (`timedOut` por um passo fixo), Raio 2D (`isColliding`, `collider`, `point`, `normal`) |
| `ColorRect`, `ParallaxLayer` | Retângulo de Cor (`builtin:white` tingido), Camada de Parallax (`parallax.factor`) |
| `Control` e UI, `CollisionShape2D` | SwiftUI (`ForgeStage`); a forma é o `collider` do próprio corpo |
| `AnimationPlayer`, luz, navegação, `Path2D`, `Line2D`, `CanvasLayer` | ainda não existem |

## Equivalências

| Godot | Forge |
|---|---|
| `Node2D`, árvore de nós | entidade + `transform` + `parent`; ordem de irmãos preservada |
| `PackedScene`, cenas herdadas | prefab = cena; instância com `overrides`; herança com `base` |
| `Sprite2D`, `Label`, `Camera2D`, `TileMapLayer` | `sprite`, `text`, `camera`, `tilemap` |
| `RigidBody2D`, `StaticBody2D`, `CollisionShape2D` | `rigidBody` + `collider` (a física é a mesma, portada) |
| `InputMap` e `Input.is_action_just_pressed` | `defineAction` e `input.justPressed(_:_:)` com carimbo de quadro |
| `AudioStreamPlayer` e `AudioServer` | `audioSource` e buses do `ForgeMixer` |
| `Project Settings` | `forge.project.json` |
| Editor, undo/redo, live edit | `ForgeEditor`; `EditCommand` é o mesmo comando para desfazer e para o live edit |

## Diferenças deliberadas

- **Sem camada de nós por ora**: a API pública é o ECS. Não há `_process` em nós; há sistemas com prioridade.
- **UI do jogo é SwiftUI** (`ForgeStage`), não `Control`.
- **Formato canônico**: o escritor omite valores padrão e fixa a ordem dos campos para o diff do git ser mínimo.
- **`move_and_slide`, SAT e o solver** foram portados com `Float`; a paridade numérica ainda não foi medida contra um binário do Godot.
- O renderer é Metal, com shaders do usuário em **MSL** (`forge_fragment`, `forge_vertex`), não na linguagem de shader do Godot.
