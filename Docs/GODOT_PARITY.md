# Catálogo de paridade com o Godot (2D)

Lista do que o Godot 4.x faz no 2D básico, no maior nível de detalhe razoável, com o equivalente planejado no Forge. É a **fonte do backlog**: cada linha vira (ou entra em) uma feature a implementar uma de cada vez (ver `ROADMAP_POS_MVP.md`).

**Status de fidelidade (revisão de 2026-10-05).** Este catálogo foi escrito de memória e depois **revisado contra o código do Godot 4.8-dev** (commit `c016f22009`) por 10 revisores (`REVISAO_GODOT.md`, relatórios em `revisao-godot/`). Linhas marcadas com **⚠** têm correção na seção *Errata*; itens que o catálogo não tinha estão na seção *Itens adicionados pela revisão* (IDs novos). Mesmo assim, **antes de implementar qualquer feature, conferir a classe em `doc/classes/*.xml` e o código**, e citar o caminho na spec. Os nomes de componentes do Forge são **propostas**.

## Legenda

**Prioridade**
| Tag | Significado |
|---|---|
| `MVP` | Coberto pelas Fases 1–4 do `PLANO.md` |
| `P1` | Pós-MVP essencial: sem isso não se faz um jogo completo |
| `P2` | Pós-MVP desejável: jogos reais sentem falta |
| `P3` | Avançado ou nicho: só com demanda |
| `APPLE` | Substituído por tecnologia da plataforma (SwiftUI, Core*, GameKit…); só precisamos da integração |
| `FORA` | Fora do escopo do projeto |

**Como o Forge mapeia "nós":** não há nós. Um "nó do Godot" vira uma **entidade com um pacote de componentes** (por exemplo, `Sprite2D` = `Transform2D` + `Sprite`). Onde o Godot tem comportamento num nó (ex.: `CharacterBody2D.move_and_slide`), o Forge tem um componente de dados + um sistema (ou uma função utilitária sobre `World`).

---

## 1. Núcleo do motor (CORE)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| CORE-01 ⚠ | Loop principal | `_process(delta)` (por quadro) e `_physics_process(delta)` (passo fixo, `physics_ticks_per_second`, padrão 60); limite de passos por quadro (evita espiral da morte) | `Schedule` com fases `update` e `fixedUpdate` | MVP |
| CORE-02 ⚠ | Escala de tempo | `Engine.time_scale` multiplica o delta; câmera lenta | `Time` (singleton de mundo) | P1 |
| CORE-03 ⚠ | Pausa | `tree.paused`; `process_mode`: herdar, pausável, só pausado, sempre, desabilitado | componente `ProcessMode` + fase de pausa | P1 |
| CORE-04 ⚠ | Ordem de execução | `process_priority` por nó | prioridade por sistema no `Schedule` | P1 |
| CORE-05 ⚠ | Ritmo de quadros | V-Sync (desligado/ligado/adaptativo/mailbox), `max_fps`, modo de baixo consumo (só redesenha ao mudar) | `CADisplayLink`/`preferredFrameRateRange` | MVP |
| CORE-06 | Contadores do motor | FPS atual, ticks em ms, `physics_interpolation_fraction`, índice de quadro | `Time` | P1 |
| CORE-07 ⚠ | Interpolação de física | `4.3+`: interpolar transforms entre passos fixos para render suave | sistema de interpolação no snapshot | P1 |
| CORE-08 ⚠ | Autoloads (singletons) | nós globais carregados antes da cena, acessíveis de qualquer lugar | "recursos de mundo" (`world.resource(T.self)`) | P1 |
| CORE-09 | Concorrência | threads, `call_deferred`, `WorkerThreadPool` | `Commands` + Swift concurrency | P1 |
| CORE-10 ⚠ | Timer | `Timer` (wait_time, one_shot, autostart, paused, process_callback, timeout) e `SceneTreeTimer` (`create_timer`) | componente `Timer` + sistema; `await` helper | P1 |
| CORE-11 ⚠ | Grupos | `add_to_group`, `is_in_group`, `call_group`, `get_nodes_in_group`, grupos persistentes | componente `Tags` + consulta | P1 |
| CORE-12 ⚠ | Ciclo de vida do nó | `_enter_tree`, `_ready`, `_exit_tree`, `tree_entered/exiting` | eventos `EntityAdded/Removed` + `OnAdd` hooks | P1 |
| CORE-13 ⚠ | Notificações do app | foco ganho/perdido, pausa, fechamento, aviso de memória, app em segundo plano | eventos de ciclo de vida (`scenePhase`) | MVP |
| CORE-14 | Sair do jogo / OS | `quit()`, argumentos de linha de comando, info de plataforma | `ForgeApp.quit()`, `ProcessInfo` | P2 |
| CORE-15 ⚠ | Configurações do projeto | resolução base, stretch, ticks de física, nomes de camadas, input map, autoloads | `forge.project.json` | P1 |
| CORE-16 | Modo headless | rodar sem janela/GPU (servidores, testes, CI) | `forge run --headless` | P1 |

## 2. Cenas, nós e árvore (SCN)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| SCN-01 ⚠ | Árvore de nós | `add_child`, `remove_child`, `reparent` (mantendo transform global), `get_parent`, `get_children`, `get_node(path)`, `find_child`, `move_child` (ordem), nomes únicos entre irmãos, `owner` | `Parent` + `ChildOrder`, API de hierarquia em `World` | MVP |
| SCN-02 ⚠ | Cena como arquivo | `.tscn` texto: nós, propriedades, `ext_resource`, `sub_resource`, conexões de sinais | `.forge.json` | MVP |
| SCN-03 ⚠ | Instanciar cena | `PackedScene.instantiate()` em tempo de execução, em qualquer lugar | `Prefab.instantiate(into:)` | MVP |
| SCN-04 ⚠ | Cenas herdadas | cena que estende outra e sobrescreve | prefab com `base` | P2 |
| SCN-05 ⚠ | Sobrescrita em instância | propriedades alteradas na instância; "Editable Children" | `overrides` | MVP |
| SCN-06 ⚠ | Trocar de cena | `change_scene_to_file/packed`, `reload_current_scene`, cena principal | `SceneManager` | P1 |
| SCN-07 ⚠ | Destruição adiada | `queue_free()` ao fim do quadro; liberar subárvore | `Commands.destroy(recursive)` | MVP |
| SCN-08 | Duplicar | `duplicate()` com flags (sinais, grupos, scripts) | `World.clone(subtree:)` | P1 |
| SCN-09 ⚠ | Sinais | declarar, conectar/desconectar, emitir, `CONNECT_ONE_SHOT`, `CONNECT_DEFERRED`, argumentos tipados, `await signal` | `EventChannel<T>` (tipado) | P1 |
| SCN-10 ⚠ | Marcadores | `Node`, `Node2D`, `Marker2D` (ponto de referência no editor) | entidade com `Transform2D` (+`Name`) | MVP |
| SCN-11 | Caminhos e nomes únicos | `NodePath`, `%NomeUnico`, `$Filho` | IDs estáveis + consulta por nome/caminho | P1 |
| SCN-12 | Carga assíncrona | `ResourceLoader.load_threaded_request` e progresso (tela de loading) | `Scene.load(async:)` com progresso | P1 |
| SCN-13 ⚠ | Dados entre cenas | passar parâmetros à nova cena | payload do `SceneManager` | P1 |
| SCN-14 | Tela inicial / cena principal | configuração do projeto | `forge.project.json` | P1 |
| SCN-15 | Transições de cena | fade/wipe (padrão por shader + tween) | helper `Transition` | P2 |

## 3. Transform e CanvasItem (XFM)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| XFM-01 | Transform 2D | `position`, `rotation` (rad/graus), `scale`, `skew`; global vs local; `to_local/to_global`; `global_position`; `transform` completo | `Transform2D`, `GlobalTransform2D` | MVP |
| XFM-02 ⚠ | Propagação hierárquica | filho herda o transform do pai; `top_level` (ignora o pai) | `TransformSystem` (topológico, cache sujo), flag `TopLevel` | MVP |
| XFM-03 ⚠ | Ordem Z | `z_index` (-4096..4096), `z_as_relative`; ordem da árvore desempata | `ZIndex` + chave de ordenação | MVP |
| XFM-04 ⚠ | Ordenação por Y | `y_sort_enabled` (e `y_sort_origin` em tiles) para top-down | modo `YSort` no `Layer` | P1 |
| XFM-05 | Visibilidade | `visible`, `show()/hide()`, herdada; `is_visible_in_tree` | `Visibility` (+ efetiva) | MVP |
| XFM-06 ⚠ | Modulate | `modulate` (herdado, multiplicativo) e `self_modulate` (só no nó) | `Tint`, `SelfTint` | MVP |
| XFM-07 ⚠ | Máscaras de visibilidade | `visibility_layer` (câmeras), `light_mask` | `RenderLayers` | P2 |
| XFM-08 | Filtro/repetição de textura | `texture_filter`, `texture_repeat` herdáveis | `SamplerOptions` | MVP |
| XFM-09 ⚠ | Material do item | `material`, `use_parent_material`, `clip_children` | componente `Material` | MVP |
| XFM-10 ⚠ | CanvasLayer | camada independente da câmera (HUD, parallax): `layer`, `offset`, `rotation`, `scale`, `follow_viewport`, `visible` | `RenderLayer` (entidade) | MVP |
| XFM-11 ⚠ | CanvasGroup | renderiza filhos juntos e aplica material/efeito ao conjunto; `fit_margin`, `clear_margin` | `RenderGroup` (render para textura) | P2 |
| XFM-12 ⚠ | CanvasModulate | tinge todo o canvas (ambiente) | `AmbientTint` | P1 |
| XFM-13 | Operações de transform | `look_at`, `rotate`, `translate`, `global_translate`, `move_local_x/y`, `apply_scale`, `get_angle_to`, `to_local` | funções de `Transform2D` | MVP |
| XFM-14 | RemoteTransform2D | faz outro nó seguir (posição/rotação/escala, `use_global_coordinates`) | `Follow` | P2 |
| XFM-15 | Notificador de tela | `VisibleOnScreenNotifier2D` (`screen_entered/exited`, `rect`), `VisibleOnScreenEnabler2D` (liga/desliga processamento) | `OnScreen` + evento, culling | P1 |
| XFM-16 ⚠ | Desenho customizado | `_draw`, `queue_redraw`; `draw_line/rect/circle/arc/polyline/polygon/colored_polygon/texture/texture_rect_region/string/multiline/mesh/set_transform`, antialias, largura | `DebugDraw` / `ShapeDraw` | P1 |
| XFM-17 ⚠ | Pixel snap | `snap_2d_transforms_to_pixel`, `snap_2d_vertices_to_pixel` (pixel art) | opção do renderer | P1 |

## 4. Sprites e desenho 2D (SPR)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| SPR-01 | Sprite2D | `texture`, `centered`, `offset`, `flip_h/v`, `hframes/vframes/frame/frame_coords`, `region_enabled/region_rect/region_filter_clip_enabled` | `Sprite` | MVP |
| SPR-02 ⚠ | AnimatedSprite2D / SpriteFrames | várias animações nomeadas, fps por animação, loop, duração relativa por quadro; `play/play_backwards/stop/pause`, `speed_scale`, `autoplay`, `frame/frame_progress`; sinais `animation_finished/looped/frame_changed` | `AnimatedSprite` + `SpriteFrames` | P1 |
| SPR-03 ⚠ | AtlasTexture / atlas | sub-região de textura; fatiamento de sprite sheet em grade; empacotamento automático | `Atlas`, ferramenta `forge atlas` | MVP |
| SPR-04 ⚠ | Texturas | PNG/JPG/WebP/SVG (rasterização em escala); mipmaps; filtro nearest/linear(+mipmap)/anisotrópico; repetição (off/on/espelhada); alpha premultiplicado; compressão (Apple: ASTC) | `Texture` + importador | MVP |
| SPR-05 ⚠ | Blend modes | Mix, Add, Subtract, Multiply, Premultiplied Alpha, Disabled | `BlendMode` no `Material` | MVP |
| SPR-06 | NinePatchRect / StyleBox | margens de 9 fatias (painéis redimensionáveis) | `Sprite9Slice` | P2 |
| SPR-07 ⚠ | Line2D | pontos, `width`, `width_curve`, `gradient`, `texture_mode` (tile/stretch), `joint_mode`, `begin/end_cap_mode`, `round_precision`, `antialiased`, `sharp_limit` (rastros, lasers) | `Line` | P1 |
| SPR-08 ⚠ | Polygon2D | `polygon`, `uv`, `texture`, cores por vértice, `internal_vertex_count`, `polygons`, `invert`, esqueleto | `PolygonShape` | P2 |
| SPR-09 ⚠ | Parallax | `4.3+` `Parallax2D` (`scroll_scale`, `scroll_offset`, `repeat_size`, `repeat_times`, `autoscroll`, limites, `ignore_camera_scroll`); antigo `ParallaxBackground/Layer` | `Parallax` | P1 |
| SPR-10 | Cor de fundo | `clear_color` | opção do renderer | MVP |
| SPR-11 | MultiMesh | instanciamento em massa (`MultiMeshInstance2D`) | interno ao batch; API pública | P3 |
| SPR-12 | Malha 2D customizada | `MeshInstance2D` | `Mesh2D` | P3 |
| SPR-13 | Esqueleto 2D | `Skeleton2D`, `Bone2D`, modificadores/IK | `Skeleton2D` | P3 |
| SPR-14 ⚠ | Glow/ajustes 2D | `WorldEnvironment` com glow, brilho/contraste/saturação no canvas | pós-processamento | P3 |
| SPR-15 | Imagens em tempo de execução | `Image` (`get/set_pixel`, `blit_rect`, `resize`, `fill`, conversões de formato, `save_png`), `ImageTexture` | `ImageBuffer` | P2 |
| SPR-16 | Texturas procedurais | `GradientTexture1D/2D`, `NoiseTexture2D` | geradores | P2 |

## 5. Tilemap (TIL)

Nota: `4.3+` substituiu o nó `TileMap` por vários `TileMapLayer`.

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| TIL-01 ⚠ | TileSet | formas (`SQUARE`, `ISOMETRIC`, `HALF_OFFSET_SQUARE`, `HEXAGON`), layout, `tile_offset_axis`, `tile_size`, `uv_clipping` | `TileSet` | MVP |
| TIL-02 ⚠ | Fontes do TileSet | `TileSetAtlasSource` (textura, `margins`, `separation`, `texture_region_size`, padding) e `TileSetScenesCollectionSource` (tiles que são cenas) | `TileSet.sources` | MVP / P2 (cenas) |
| TIL-03 ⚠ | Dados por tile | `texture_origin`, `modulate`, `z_index`, `y_sort_origin`, flips/transposição, `material`, `probability` | `TileData` | MVP |
| TIL-04 ⚠ | Camadas de dados do tile | física (polígonos por tile, one-way, atrito/quique), navegação, oclusão de luz, dados customizados tipados | `TileData.layers` | P1 |
| TIL-05 ⚠ | Tiles animados | quadros, colunas, velocidade, modo, separação | `TileAnimation` | P1 |
| TIL-06 | Tiles alternativos | variações do mesmo tile (flips, cor, dados) | `alternative` id | P1 |
| TIL-07 ⚠ | Terrenos (autotile) | conjuntos de terreno (match cantos+lados / cantos / lados), bits de vizinhança, pintar conectando/caminho | `TerrainSet` + solver | P1 |
| TIL-08 | API de células | `set_cell`, `get_cell_source_id/atlas_coords/alternative_tile`, `erase_cell`, `clear`, `get_used_cells(_by_id)`, `get_used_rect` | `Tilemap.cells` | MVP |
| TIL-09 | Coordenadas | `local_to_map`, `map_to_local`, `get_neighbor_cell`, `get_surrounding_cells`, formas iso/hex | `Tilemap.coords` | MVP |
| TIL-10 | Terreno por código | `set_cells_terrain_connect/path` | API de terreno | P1 |
| TIL-11 ⚠ | Padrões | `TileMapPattern`, `get/set_pattern` (carimbos) | `TilePattern` | P2 |
| TIL-12 ⚠ | Atualização em tempo de execução | `_use_tile_data_runtime_update`, `_tile_data_runtime_update` | hook por célula | P2 |
| TIL-13 ⚠ | Renderização | quadrantes (`rendering_quadrant_size`), y-sort, culling, uma camada = poucos draw calls | chunks | MVP |
| TIL-14 ⚠ | Física a partir de tiles | `collision_enabled`, `collision_visibility_mode`, `use_kinematic_bodies` | gera colliders por chunk | P1 |
| TIL-15 | Navegação a partir de tiles | polígonos de navegação por tile | `NavigationLayer` | P2 |
| TIL-16 | Oclusão de luz de tiles | `occlusion_enabled` | `LightOccluder` por tile | P3 |
| TIL-17 ⚠ | Múltiplas camadas | várias `TileMapLayer` com `modulate`, `z_index`, `y_sort_enabled` próprios | várias entidades `Tilemap` | MVP |
| TIL-18 | Importar Tiled/LDtk | `.tmx`/`.tmj`, `.ldtk` (não é do Godot nativo, mas é o fluxo da maioria) | importadores | P1 |
| TIL-19 ⚠ | Editor de tilemap | pincel, retângulo, balde, linha, conta-gotas, borracha, aleatório/dispersão, modo terreno, padrões, seleção, girar/espelhar | editor Fase 6 | P1 |

## 6. Câmera, viewport e janela (CAM)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| CAM-01 ⚠ | Camera2D básica | `enabled`/`make_current`, `zoom`, `offset`, `anchor_mode` (fixa no canto / centro), `ignore_rotation` | `Camera2D` | MVP |
| CAM-02 | Limites | `limit_left/top/right/bottom`, `limit_smoothed`, `limit_enabled` | `Camera2D.limits` | P1 |
| CAM-03 ⚠ | Suavização | `position_smoothing_enabled/speed`, `rotation_smoothing_enabled/speed`, `reset_smoothing` | `Camera2D.smoothing` | P1 |
| CAM-04 | Margens de arrasto | `drag_horizontal/vertical_enabled`, `drag_*_offset`, `drag_left/top/right/bottom_margin` (zona morta) | `Camera2D.drag` | P1 |
| CAM-05 | Callback e consultas | `process_callback` (idle/physics), `get_screen_center_position`, `get_target_position`, `force_update_scroll`, `align` | `Camera2D` | P1 |
| CAM-06 ⚠ | Várias câmeras | só uma ativa por viewport; troca com prioridade | `Camera2D.priority` | P1 |
| CAM-07 | Tremor de tela | não nativo (padrão via `offset`/"trauma") | helper `CameraShake` | P1 |
| CAM-08 ⚠ | Modos de stretch | `disabled`, `canvas_items`, `viewport`; aspecto `ignore/keep/keep_width/keep_height/expand`; escala `fractional/integer`; resolução base | `ViewportPolicy` | MVP |
| CAM-09 ⚠ | Conversões | `get_viewport_rect`, `get_global_mouse_position`, `get_canvas_transform`, tela⇄mundo | `Camera2D.worldToScreen/screenToWorld` | MVP |
| CAM-10 ⚠ | SubViewport | render para textura (minimapa, tela dividida, espelhos, pós-processamento); `size`, `transparent_bg`, `msaa`, `clear_mode`, `update_mode`, `world_2d` compartilhado; `ViewportTexture`, `SubViewportContainer` | `RenderTarget` | P1 |
| CAM-11 | Janela | fullscreen, sem borda, redimensionável, tamanho mínimo, DPI/HiDPI, `content_scale_factor`, área segura, orientação, vários monitores/janelas | integração com `NSWindow`/UIKit | P1 |
| CAM-12 ⚠ | Anti-aliasing 2D | MSAA 2D, filtro de textura do viewport | opção do renderer | P2 |
| CAM-13 | Zoom por gesto | pinça/roda do mouse | helper | P2 |

## 7. Luz 2D (LIT)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| LIT-01 ⚠ | PointLight2D | `texture`, `texture_scale`, `color`, `energy`, `blend_mode` (add/sub/mix), `range_z_min/max`, `range_layer_min/max`, `range_item_cull_mask`, `shadow_enabled/color/filter/filter_smooth`, `height` | `Light2D(.point)` | P2 |
| LIT-02 ⚠ | DirectionalLight2D | `angle`/direção, `height`, `max_distance`, sombras | `Light2D(.directional)` | P2 |
| LIT-03 ⚠ | LightOccluder2D | `occluder` (polígono), `sdf_collision`, `occluder_light_mask`, `cull_mode` | `LightOccluder` | P2 |
| LIT-04 ⚠ | CanvasTexture | difusa + normal + especular por sprite; `specular_shininess`, `specular_color` | `Sprite.normalMap` | P2 |
| LIT-05 | Modos de luz do shader | `light()`, `unshaded`, `light_only` | `Material.lightMode` | P2 |
| LIT-06 ⚠ | SDF 2D global | usado por partículas e shaders | — | P3 |
| LIT-07 | Ambiente | `CanvasModulate` (ver XFM-12) | `AmbientTint` | P1 |

## 8. Shaders e materiais (SHD)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| SHD-01 ⚠ | Shader `canvas_item` | funções `vertex()`, `fragment()`, `light()`; `render_mode` (blend_*, unshaded, light_only, skip_vertex_transform, world_vertex_coords); variáveis embutidas (`UV`, `COLOR`, `TEXTURE`, `TEXTURE_PIXEL_SIZE`, `SCREEN_UV`, `SCREEN_PIXEL_SIZE`, `TIME`, `FRAGCOORD`, `MODULATE`, `VERTEX`, `NORMAL`) | `Material(shader:)` em MSL com uniformes padrão (tempo, resolução, textura, tint) | MVP |
| SHD-02 | Uniforms | tipos e dicas (`source_color`, `hint_range`, `hint_normal`, `filter_nearest`, `repeat_enable`), uniform por instância, uniform global | reflexão do MSL → `Material.parameters` | MVP / P1 |
| SHD-03 ⚠ | Textura da tela | `hint_screen_texture` para refração/distorção | passe de pós-processo | P1 |
| SHD-04 | Includes e preprocessador | `.gdshaderinc`, `#define/#include/#if` | `#include` MSL | P2 |
| SHD-05 ⚠ | CanvasItemMaterial | `blend_mode`, `light_mode`, animação de partículas por sprite sheet | `Material.preset` | MVP |
| SHD-06 ⚠ | Pós-processamento | quad de tela inteira com `hint_screen_texture` | cadeia `PostProcess` | P1 |
| SHD-07 | Erros de shader | mensagens com linha, recarregar ao salvar | erros do `MTLLibrary` na tela; hot reload | P1 |
| SHD-08 | Biblioteca de efeitos | não vem no Godot (comunidade): contorno, flash de dano, dissolução, onda, troca de paleta, cinza, pixelização, blur, vinheta, CRT | pacote `ForgeEffects` (além do Godot) | P1 |
| SHD-09 | Shaders visuais (nós) | editor de grafo | — | FORA |

## 9. Partículas (PTC)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| PTC-01 ⚠ | Emissor | `emitting`, `amount`, `lifetime`, `one_shot`, `preprocess`, `speed_scale`, `explosiveness`, `randomness`, `fixed_fps`, `interpolate`, `fract_delta`, `local_coords`, `draw_order` (índice/tempo de vida/reverso), `texture`, `visibility_rect` | `ParticleEmitter` | P1 |
| PTC-02 ⚠ | Formas de emissão | ponto, esfera, superfície da esfera, caixa, pontos, pontos direcionados, anel | `EmissionShape` | P1 |
| PTC-03 ⚠ | Velocidade e aceleração | `direction`, `spread`, `initial_velocity` min/max, `angular_velocity`, `orbit_velocity`, `linear_accel`, `radial_accel`, `tangential_accel`, `damping`, `gravity` | `ParticleParams` | P1 |
| PTC-04 | Aparência ao longo da vida | `angle` min/max, `scale` min/max + `scale_curve`, `color`, `color_ramp`, `color_initial_ramp`, `hue_variation`, `alpha_curve` | curvas e gradientes | P1 |
| PTC-05 | Animação por sprite sheet | `anim_speed`, `anim_offset` | `ParticleParams.animation` | P2 |
| PTC-06 ⚠ | Turbulência | ruído que perturba as partículas (`4.x`) | `Turbulence` | P3 |
| PTC-07 ⚠ | Colisão | colisão por SDF 2D | — | P3 |
| PTC-08 ⚠ | Sub-emissores | modos constante, no fim, na colisão | `SubEmitter` | P2 |
| PTC-09 ⚠ | Controle | `restart`, `emit_particle`, rajada única (one-shot + explosiveness), sinal `finished` | API do emissor | P1 |
| PTC-10 | Modo de blend | add, mix, etc. (via material) | `Material.blend` | P1 |
| PTC-11 | Importar emissores do SpriteKit | `SKEmitterNode` do `.sks` | importador (etapa 2.7) | MVP |
| PTC-12 | Presets | fogo, fumaça, faíscas, explosão (comunidade) | `ForgeParticles` presets | P2 |

## 10. Física 2D (PHY)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| PHY-01 ⚠ | Passo de física | passo fixo, iterações do solver, `physics_ticks_per_second`, jitter fix | `PhysicsStepSystem` na fase `fixedUpdate` | P1 |
| PHY-02 ⚠ | Tipos de corpo | `StaticBody2D` (`constant_linear/angular_velocity`, `physics_material_override`), `RigidBody2D`, `CharacterBody2D`, `AnimatableBody2D` (`sync_to_physics`), `Area2D` | componentes `StaticBody`, `RigidBody`, `CharacterBody`, `KinematicBody`, `Area` | P1 |
| PHY-03 ⚠ | RigidBody: propriedades | `mass`, `inertia`, `center_of_mass_mode`, `gravity_scale`, `linear/angular_damp` (+modo combinar/substituir), `lock_rotation`, `can_sleep`/`sleeping`, `freeze` + `freeze_mode` (static/kinematic), `linear_velocity`, `angular_velocity`, `constant_force`, `constant_torque`, `continuous_cd` (off/ray/shape), `contact_monitor`, `max_contacts_reported` | `RigidBody` | P1 |
| PHY-04 | RigidBody: forças | `apply_force`, `apply_central_force`, `apply_impulse`, `apply_central_impulse`, `apply_torque`, `apply_torque_impulse`, `add_constant_*`; `_integrate_forces(state)` com `PhysicsDirectBodyState2D` | métodos de `RigidBody` + hook de integração | P1 |
| PHY-05 ⚠ | RigidBody: sinais | `body_entered/exited`, `body_shape_entered/exited`, `sleeping_state_changed` | eventos de contato | P1 |
| PHY-06 ⚠ | CharacterBody2D: movimento | `velocity`, `motion_mode` (grounded/floating), `up_direction`, `slide_on_ceiling`, `max_slides`, `wall_min_slide_angle`, `floor_stop_on_slope`, `floor_constant_speed`, `floor_block_on_wall`, `floor_max_angle`, `floor_snap_length`, `safe_margin`; `move_and_slide()` | `CharacterBody` + `moveAndSlide` | P1 |
| PHY-07 | CharacterBody2D: consultas | `is_on_floor/wall/ceiling(_only)`, `get_floor_normal`, `get_wall_normal`, `get_last_motion`, `get_position_delta`, `get_real_velocity`, `get_slide_collision_count/get_slide_collision(i)`, `get_platform_velocity`, `apply_floor_snap` | resultado de `moveAndSlide` | P1 |
| PHY-08 ⚠ | Plataformas móveis | `platform_on_leave` (adicionar velocidade / só para cima / nada), `platform_floor_layers`, `platform_wall_layers` | `CharacterBody.platform` | P1 |
| PHY-09 ⚠ | move_and_collide | `move_and_collide(motion, test_only, safe_margin, recovery_as_collision)` → `KinematicCollision2D` (`collider`, `normal`, `position`, `travel`, `remainder`, `depth`, `collider_velocity`, `get_angle`) | `moveAndCollide` | P1 |
| PHY-10 ⚠ | Area2D | `monitoring`, `monitorable`, `priority`, `space_override` (disabled/combine/combine_replace/replace/replace_combine), `gravity` (ponto, distância unitária, direção, intensidade), `linear/angular_damp` override, `audio_bus_override`; `body/area_entered/exited` (+ variantes de shape); `get_overlapping_bodies/areas`, `has_overlapping_*` | `Area` | P1 |
| PHY-11 ⚠ | Formas | `RectangleShape2D`, `CircleShape2D`, `CapsuleShape2D`, `SegmentShape2D`, `SeparationRayShape2D`, `WorldBoundaryShape2D`, `ConvexPolygonShape2D`, `ConcavePolygonShape2D` (só estático) | `Collider` (enum de formas) | P1 |
| PHY-12 ⚠ | CollisionShape/Polygon | `disabled`, `one_way_collision`, `one_way_collision_margin`, `debug_color`; `CollisionPolygon2D` (`build_mode` sólido/segmentos), decomposição convexa | `Collider` + `Collider.polygon` | P1 |
| PHY-13 ⚠ | Camadas e máscaras | 32 bits de `collision_layer` e `collision_mask`, nomes configuráveis | `CollisionFilter` | P1 |
| PHY-14 ⚠ | RayCast2D | `target_position`, `enabled`, `exclude_parent`, `collision_mask`, `collide_with_areas/bodies`, `hit_from_inside`, `is_colliding`, `get_collider`, `get_collision_point/normal`, `force_raycast_update`, `add_exception` | `RayCast` | P1 |
| PHY-15 | ShapeCast2D | `shape`, `target_position`, `margin`, `max_results`, `collision_result`, `get_closest_collision_*` | `ShapeCast` | P2 |
| PHY-16 | Consultas diretas | `PhysicsDirectSpaceState2D`: `intersect_ray`, `intersect_point`, `intersect_shape`, `cast_motion`, `collide_shape`, `get_rest_info` (com `PhysicsRayQueryParameters2D` etc.) | `PhysicsWorld.query` | P1 |
| PHY-17 ⚠ | Juntas | `PinJoint2D` (softness, limites angulares, motor), `GrooveJoint2D`, `DampedSpringJoint2D` (`rest_length`, `stiffness`, `damping`); `node_a/node_b`, `bias`, `disable_collision` | `Joint` | P2 |
| PHY-18 ⚠ | Material físico | `PhysicsMaterial` (`friction`, `rough`, `bounce`, `absorbent`) | `PhysicsMaterial` | P1 |
| PHY-19 ⚠ | Configurações globais | gravidade padrão (valor e vetor), damping padrão, limiares de sono, iterações, `contact_bias` | `PhysicsSettings` | P1 |
| PHY-20 | Plataformas one-way | colisão unidirecional (ver PHY-12) e `AnimatableBody2D` para plataformas | — | P1 |
| PHY-21 ⚠ | Interpolação e CCD | evitar tunneling, interpolar render (ver CORE-07) | — | P1 |
| PHY-22 | Depuração | mostrar formas, contatos, juntas | `PhysicsDebugDraw` | P1 |
| PHY-23 ⚠ | Picking de objetos | `input_pickable`, `_input_event`, `mouse_entered/exited` em `CollisionObject2D` | `Pickable` + evento | P1 |
| PHY-24 ⚠ | API de baixo nível | `PhysicsServer2D` por RIDs | — | P3 |

## 11. Navegação (NAV)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| NAV-01 ⚠ | AStar2D / AStarGrid2D | grafo e grade; diagonais (`diagonal_mode`), heurísticas, `cell_size`, `region`, células sólidas, `weight_scale`, `get_id_path/get_point_path` | `AStarGrid`, `AStarGraph` | P1 |
| NAV-02 ⚠ | NavigationRegion2D | `NavigationPolygon`, bake a partir de tilemap/colisão, `navigation_layers`, `enter_cost`, `travel_cost` | `NavRegion` | P2 |
| NAV-03 ⚠ | NavigationAgent2D | `target_position`, `path_desired_distance`, `target_desired_distance`, `max_speed`, `radius`, `avoidance_enabled` (RVO), `neighbor_distance`, `max_neighbors`, `time_horizon`, camadas de evitação, `velocity_computed`, `navigation_finished`, `waypoint_reached`, `link_reached`, `simplify_path` | `NavAgent` | P2 |
| NAV-04 ⚠ | NavigationLink2D e Obstacle2D | links entre regiões; obstáculos dinâmicos | `NavLink`, `NavObstacle` | P3 |
| NAV-05 ⚠ | NavigationServer2D | API de baixo nível | — | P3 |

## 12. Input (INP)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| INP-01 ⚠ | Eventos | `InputEventKey` (keycode, physical_keycode, unicode, pressed, echo, modificadores), `MouseButton` (L/M/R/roda/extras, `double_click`), `MouseMotion` (`relative`, `velocity`, pressão, inclinação, caneta), `ScreenTouch` (`index`, `canceled`, `double_tap`), `ScreenDrag`, `JoypadButton`, `JoypadMotion`, `MagnifyGesture`, `PanGesture`, `Action`, `Shortcut` | enum `InputEvent` | MVP |
| INP-02 ⚠ | Consulta (polling) | `is_key_pressed`, `is_physical_key_pressed`, `is_mouse_button_pressed`, `get_joy_axis`, `get_connected_joypads`, `is_action_pressed/just_pressed/just_released`, `get_action_strength`, `get_axis`, `get_vector(…, deadzone)`, `get_last_mouse_velocity` | `Input` (singleton de mundo) | MVP |
| INP-03 ⚠ | InputMap | ações com várias entradas e `deadzone`; criar/remover ação e evento em runtime; reconfiguração e salvar bindings | `InputMap` + persistência | MVP |
| INP-04 ⚠ | Ordem de propagação | `_input` → UI → `_shortcut_input` → `_unhandled_key_input` → `_unhandled_input` → picking; `set_input_as_handled` | pipeline em camadas; SwiftUI recebe primeiro | MVP |
| INP-05 ⚠ | Mouse | modos (visível/oculto/capturado/confinado), `warp_mouse`, cursores customizados, entrada/saída da janela | integração com `NSCursor`/`CGWarp…` | P1 |
| INP-06 ⚠ | Toque | multitoque por índice, emular mouse⇄toque, gestos (pinça/pan) | `TouchInput` | MVP |
| INP-07 ⚠ | Botões virtuais | `TouchScreenButton` (`passby_press`, `visibility_mode`, forma, ação); joystick virtual (comunidade) | `VirtualButton`, `VirtualStick` | P1 |
| INP-08 ⚠ | Gamepad | ids de dispositivo, hot-plug, nome/GUID, layout padronizado, deadzones, gatilhos como eixos, D-pad, giroscópio | `GCController` (layout estendido já padronizado) | MVP |
| INP-09 ⚠ | Vibração e luz | `start/stop_joy_vibration`, `vibrate_handheld`; cor da luz do controle | CoreHaptics, `GCDeviceLight` | P1 |
| INP-10 ⚠ | Sensores | acelerômetro, gravidade, giroscópio, magnetômetro | CoreMotion | P2 |
| INP-11 ⚠ | Teclado | independência de layout (`physical_keycode`), IME/entrada de texto, teclado virtual, repetição (echo) | AppKit/UIKit | MVP |
| INP-12 | Buffer e coyote time | não nativo; essencial para "game feel" de plataforma | `InputBuffer`, `CoyoteTimer` (além do Godot) | P1 |
| INP-13 | Gravar e reproduzir input | não nativo; testes determinísticos | `InputRecorder` | P3 |
| INP-14 | Atalhos e menu do macOS | `Shortcut`, barra de menu | integração com `Commands` do SwiftUI | P2 |
| INP-15 ⚠ | Siri Remote (tvOS) | foco e micro-gamepad | `GCMicroGamepad` | P2 |

## 13. Áudio (AUD)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| AUD-01 ⚠ | AudioStreamPlayer | `stream`, `volume_db`, `pitch_scale`, `playing`, `autoplay`, `stream_paused`, `mix_target`, `bus`, `max_polyphony`; `play(from)`, `stop`, `seek`, `get_playback_position`; sinal `finished` | `AudioSource` | MVP |
| AUD-02 ⚠ | AudioStreamPlayer2D | posicional: atenuação, `max_distance`, `panning_strength`, `area_mask`, `bus` | `AudioSource.spatial` | P1 |
| AUD-03 ⚠ | AudioListener2D | ouvinte explícito (padrão: câmera) | `AudioListener` | P1 |
| AUD-04 ⚠ | Formatos | WAV (PCM/ADPCM, loop forward/pingpong/backward e pontos), OGG, MP3, QOA (`4.3+`); Apple: AAC/CAF/M4A | `AVAudioFile` | MVP |
| AUD-05 ⚠ | Streams especiais | `AudioStreamGenerator` (PCM procedural), `AudioStreamRandomizer` (variação de pitch/volume), `AudioStreamPlaylist`, `AudioStreamSynchronized`, `AudioStreamInteractive` (`4.3+`, transições entre trechos), microfone | `AudioClip` variantes | P2 |
| AUD-06 ⚠ | Barramentos | `AudioServer`: Master + customizados, `volume_db`, mute, solo, bypass, envio para outro bus, cadeia de efeitos, pico por bus, adicionar/remover em runtime | `AudioMixer` (`AVAudioEngine`) | P1 |
| AUD-07 ⚠ | Efeitos | Reverb, Delay, Chorus, Phaser, Compressor, Limiter, Amplify, Distortion, EQ 6/10/21, filtros (LowPass, HighPass, BandPass, Notch, shelves), PitchShift, Panner, StereoEnhance, Record, SpectrumAnalyzer | `AVAudioUnit*` | P2 |
| AUD-08 ⚠ | Importação | loop, normalizar, cortar silêncio, modo de compressão | importador de áudio | P1 |
| AUD-09 ⚠ | Pool e "disparar e esquecer" | tocar efeito sem manter o nó (padrão comum) | `Audio.playOneShot` | MVP |
| AUD-10 ⚠ | Música adaptativa | crossfade entre faixas, camadas | helper | P2 |
| AUD-11 | Áudio espacial Apple | PHASE / áudio espacial em visionOS | integração | P3 |
| AUD-12 ⚠ | Sessão de áudio | interrupções, rota de saída, mix com outros apps | `AVAudioSession` | MVP |

## 14. Animação (ANI)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| ANI-01 ⚠ | Recurso `Animation` | `length`, `loop_mode` (none/linear/pingpong), `step` | `AnimationClip` | P1 |
| ANI-02 ⚠ | Trilhas de propriedade | `update_mode` (continuous/discrete/capture), `interpolation` (nearest/linear/cubic/linear angle/cubic angle), `loop_wrap` | `PropertyTrack` | P1 |
| ANI-03 ⚠ | Outras trilhas | chamada de método (com argumentos), curva Bézier (alças de entrada/saída), áudio (offsets), reprodução de outra animação | `MethodTrack`, `BezierTrack`, `AudioTrack` | P1 / P2 |
| ANI-04 ⚠ | AnimationPlayer | `play/play_backwards/pause/stop/queue/seek/advance`, `speed_scale`, `autoplay`, `current_animation`, `playback_default_blend_time`, tempos de blend por par, `root_node`, `playback_process_mode`, `callback_mode_*`, sinais `animation_started/finished/changed`; `AnimationLibrary`; faixa `RESET` | `AnimationPlayer` | P1 |
| ANI-05 ⚠ | Animar qualquer propriedade | por caminho de propriedade | **chaves de componente + metadados do registro (etapa 1.3)**; decisão de design | P1 |
| ANI-06 ⚠ | AnimationTree | nós: Animation, Blend2/3, Add2/3, TimeScale, TimeSeek, Transition, OneShot, `BlendSpace1D/2D`, `BlendTree`, `StateMachine` (transições imediata/sync/no fim, condições, `xfade`, prioridade, `travel()`), filtros de trilha, parâmetros, movimento de raiz | `AnimationGraph` | P2 |
| ANI-07 ⚠ | Tween | `create_tween`, `tween_property`, `tween_method`, `tween_callback`, `tween_interval`, `parallel()`, `chain()`, `set_parallel`, `set_loops`, `set_speed_scale`, `set_delay`, `from`, `from_current`, `as_relative`, `pause/play/stop/kill`, sinais `step_finished/loop_finished/finished`, vínculo ao nó (morre junto) | `Tween` | P1 |
| ANI-08 ⚠ | Transições e easing | `TRANS_` LINEAR, SINE, QUAD, CUBIC, QUART, QUINT, EXPO, CIRC, BACK, ELASTIC, BOUNCE, SPRING × `EASE_` IN, OUT, IN_OUT, OUT_IN | `Easing` | P1 |
| ANI-09 ⚠ | Curvas e gradientes | `Curve` (pontos com tangentes, `bake`), `Curve2D` (Bézier, `sample_baked`, `get_closest_point`), `Gradient` (modos de interpolação) | `Curve`, `Curve2D`, `Gradient` | P1 |
| ANI-10 ⚠ | Caminhos | `Path2D`, `PathFollow2D` (`progress`, `progress_ratio`, `h_offset`, `v_offset`, `rotates`, `loop`) | `PathFollow` | P1 |
| ANI-11 | Esqueleto 2D animado | `Skeleton2D` + player | — | P3 |
| ANI-12 ⚠ | Eventos de animação | métodos e sinais em quadros específicos | `MethodTrack` | P1 |
| ANI-13 ⚠ | Editor de animação | linha do tempo, inserir keyframes, onion skin, snap, copiar/colar trilhas, editor de Bézier | editor Fase 6 | P1 |
| ANI-14 | Importar Aseprite | `.aseprite` → `SpriteFrames` + tags de animação (não nativo do Godot, mas comum) | importador | P1 |

## 15. UI (UIX) — substituída por SwiftUI

Decisão: sem sistema de UI próprio (`Control`). A tabela mostra o que o SwiftUI cobre e o que o Forge precisa fornecer **para a UI funcionar com o jogo**.

| ID | Feature no Godot | Como fica no Forge | Pri |
|---|---|---|---|
| UIX-01 | Layout (âncoras, `HBox/VBox/Grid/Margin/Scroll/Tab/Split`) | SwiftUI (`HStack`, `Grid`, `ScrollView`, `TabView`…) | APPLE |
| UIX-02 | Controles (`Button`, `Label`, `LineEdit`, `TextEdit`, `CheckBox`, `OptionButton`, `Slider`, `ProgressBar`, `SpinBox`, `ItemList`, `Tree`, `Popup`, `Dialog`) | SwiftUI | APPLE |
| UIX-03 | Tema | estilos SwiftUI | APPLE |
| UIX-04 | Foco e navegação por gamepad | engine de foco do SwiftUI/tvOS + ponte `GCController` → foco | MVP / P1 |
| UIX-05 | Overlay sobre o jogo | `ForgeView` com `.overlay`, ordem de input (UI primeiro) | MVP |
| UIX-06 | Estado compartilhado | `@Observable` do usuário lido pelo SwiftUI | MVP |
| UIX-07 | HUD ancorado ao mundo | barra de vida sobre inimigo: `worldToScreen` + âncora SwiftUI | P1 |
| UIX-08 | Menu de pausa | padrão + helper de pausa (`CORE-03`) | P1 |
| UIX-09 | Diálogo / caixa de texto com máquina de escrever | helper de `visible_characters` + sistema de diálogo | P2 |
| UIX-10 | Arrastar e soltar | SwiftUI | APPLE |
| UIX-11 | Tooltips | SwiftUI (`help`) | APPLE |
| UIX-12 | Telas de loading | `SceneManager` com progresso (SCN-12) + SwiftUI | P1 |
| UIX-13 | Texto rico na UI | `AttributedString`/`Text` | APPLE |

## 16. Texto e fontes no mundo (TXT)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| TXT-01 ⚠ | Label no mundo | `text`, alinhamento horizontal/vertical, `autowrap_mode` (off/arbitrary/word/word-smart), justificação, `clip_text`, `text_overrun_behavior`, `max_lines_visible`, `line_spacing` | `Text` | MVP |
| TXT-02 ⚠ | Estilo | `LabelSettings`: fonte, tamanho, cor, contorno (tamanho/cor), sombra (tamanho/cor/offset) | `TextStyle` | MVP |
| TXT-03 ⚠ | Máquina de escrever | `visible_characters`, `visible_ratio` | `Text.visibleCharacters` | P1 |
| TXT-04 ⚠ | Fontes | TTF/OTF/WOFF, fonte do sistema, variáveis, bitmap (BMFont `.fnt`), MSDF/SDF, hinting, antialias, subpixel, fallbacks, recursos OpenType, emoji colorido | Core Text + atlas | MVP / P1 (bitmap, SDF) |
| TXT-05 ⚠ | Texto complexo | shaping, bidi/RTL, quebra de linha, justificação | Core Text | P1 |
| TXT-06 ⚠ | RichText | BBCode (`b i u s code color font_size url img align`), efeitos (`wave tornado shake fade rainbow`), tabelas, efeitos customizados, `meta_clicked` | `RichText` | P2 |
| TXT-07 ⚠ | Texto por código | `draw_string`, `draw_multiline_string` | `ShapeDraw.text` | P1 |
| TXT-08 | Tradução de texto | `tr()` (ver I18N) | String Catalogs | P1 |

## 17. Recursos e assets (RES)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| RES-01 ⚠ | Sistema de recursos | compartilhados por referência; `local_to_scene`; `duplicate()`; `resource_path`; sinal `changed` | `Asset` (referência com cache) | MVP |
| RES-02 ⚠ | Carga | `load`, `preload`, `ResourceLoader` (cache, carga em thread), `ResourceSaver` | `AssetStore` | MVP |
| RES-03 ⚠ | Recursos de dados | classes `Resource` customizadas com `@export` (tipo "ScriptableObject"): itens, inimigos, falas | `DataAsset` (`Codable`) em `.forge.res.json` | P1 |
| RES-04 ⚠ | UIDs de recurso | referências estáveis a renomeações | `AssetID` | P1 |
| RES-05 ⚠ | Pipeline de importação | arquivos `.import`; reimportar ao mudar; presets (ex.: "2D pixel") | importadores + `forge import` | MVP / P1 |
| RES-06 | Caminhos virtuais | `res://` (somente leitura no exportado), `user://` (dados do usuário) | `Bundle` e `Application Support` | MVP |
| RES-07 ⚠ | Dependências | rastrear referências; detectar recursos ausentes; mover/renomear sem quebrar | verificador de assets | P1 |
| RES-08 ⚠ | Recarga a quente | ao mudar o arquivo | observador de arquivos | P1 |
| RES-09 | Importadores customizados | `EditorImportPlugin` | protocolo `AssetImporter` | P1 |
| RES-10 ⚠ | Compressão de textura | VRAM (Apple: ASTC), mipmaps | `texturetool`/importador | P2 |
| RES-11 | Vídeo | `VideoStreamPlayer` (Ogg Theora); Apple: AVPlayer (H.264/HEVC) | `VideoPlayer` | P2 |

## 18. Dados e persistência (DAT)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| DAT-01 | Arquivos | `FileAccess` (modos, texto/binário, big endian, compressão, criptografia, `get_modified_time`), `DirAccess` | `FileManager`/`URL` (nativo Swift) | APPLE |
| DAT-02 ⚠ | Configuração | `ConfigFile` (seções/chaves), `ProjectSettings` | `UserDefaults` / `forge.project.json` | P1 |
| DAT-03 ⚠ | Serialização | JSON (`stringify`, `parse`), `var_to_str`, `var_to_bytes` | `Codable` | APPLE |
| DAT-04 | Salvar jogo | padrão de grupo "persist"; versionamento tolerante | `SaveStore` | P1 |
| DAT-05 | Nuvem | não nativo | iCloud (KVS/CloudKit), Game Center saved games | P2 |
| DAT-06 | Segredos | criptografia de save | Keychain / CryptoKit | P2 |
| DAT-07 | Hash e compressão | `HashingContext`, `Crypto`, `Compression` | CryptoKit, `Compression` | APPLE |
| DAT-08 | Data e hora | `Time` (datetime, unix, ticks) | `Date`/`Calendar` | APPLE |
| DAT-09 | Regex | `RegEx` | Swift `Regex` | APPLE |

## 19. Matemática e utilidades (MTH)

| ID | Feature no Godot | Detalhes a cobrir | Forge | Pri |
|---|---|---|---|---|
| MTH-01 | `Vector2` | `length`, `normalized`, `dot`, `cross`, `angle`, `angle_to`, `angle_to_point`, `distance_to`, `direction_to`, `lerp`, `slerp`, `move_toward`, `rotated`, `bounce`, `reflect`, `slide`, `project`, `snapped`, `clamp`, `abs`, `sign`, `round/floor/ceil`, `limit_length`, `orthogonal`, `from_angle`, constantes `ZERO/ONE/UP/DOWN/LEFT/RIGHT` | extensões sobre `SIMD2<Float>` | MVP |
| MTH-02 | `Vector2i` | inteiros, operações básicas | `SIMD2<Int32>` | MVP |
| MTH-03 | `Rect2` / `Rect2i` | `position`, `size`, `end`, `has_point`, `intersects`, `intersection`, `merge`, `expand`, `grow`, `get_center`, `encloses`, `abs` | `Rect` | MVP |
| MTH-04 | `Transform2D` | `origin`, `x`, `y`, `rotated`, `scaled`, `translated`, `inverse`, `affine_inverse`, `orthonormalized`, `interpolate_with`, `basis_xform(_inv)`, `looking_at`, `get_rotation/scale/skew`, `determinant` | `Transform2D` (matriz 3×2) | MVP |
| MTH-05 | `Color` | RGB/RGBA, HSV, hex, nomes, `lerp`, `lightened`, `darkened`, `inverted`, `blend`, `linear_to_srgb`, `srgb_to_linear`, `get_luminance`, `to_html`, constantes | `Color` | MVP |
| MTH-06 | Funções | `lerp`, `lerp_angle`, `inverse_lerp`, `remap`, `smoothstep`, `move_toward`, `rotate_toward`, `wrap`, `pingpong`, `posmod`, `snapped`, `angle_difference`, `is_equal_approx`, `is_zero_approx`, `ease`, `cubic_interpolate`, `bezier_interpolate`, `deg_to_rad` | `ForgeMath` | MVP |
| MTH-07 | Aleatório | `RandomNumberGenerator` (seed, state, `randi/randf/randfn/randi_range/randf_range/rand_weighted`), embaralhar, escolher | `Random` (semente reprodutível) | P1 |
| MTH-08 | Ruído | `FastNoiseLite` (Perlin, Simplex, Value, Cellular, fractal, `frequency/octaves/lacunarity/gain`, domain warp), `NoiseTexture2D` | `Noise` | P2 |
| MTH-09 | Geometria 2D | ponto em polígono/círculo, interseção de segmentos/linhas/círculos, ponto mais próximo no segmento, envoltória convexa, triangulação/Delaunay, união/interseção/diferença de polígonos, `offset_polygon/polyline`, decomposição convexa, Bresenham, empacotamento de atlas | `Geometry2D` | P1 |
| MTH-10 | Curvas Bézier e splines | (ver ANI-09) | — | P1 |

## 20. Plataforma, distribuição e vantagens Apple (PLT)

| ID | Feature no Godot | Forge / Apple | Pri |
|---|---|---|---|
| PLT-01 | Presets de exportação (macOS, iOS), assinatura, entitlements, notarização | templates do Xcode + guia | P1 |
| PLT-02 | Orientação, área segura, barra de status, indicador de home oculto | integração UIKit/SwiftUI | P1 |
| PLT-03 ⚠ | Ciclo de vida do app (segundo plano, interrupções, aviso de memória) | `scenePhase` + eventos (CORE-13) | MVP |
| PLT-04 | Haptics | CoreHaptics | P1 |
| PLT-05 | Compras (não nativo) | StoreKit 2 | P2 |
| PLT-06 | Game Center (não nativo): conquistas, placares, multiplayer, jogos salvos, amigos | GameKit | P2 |
| PLT-07 | iCloud | KVS/CloudKit | P2 |
| PLT-08 | Gravação de tela/replay | ReplayKit | P3 |
| PLT-09 | Notificações locais | UserNotifications | P3 |
| PLT-10 ⚠ | Game Mode (macOS) | `LSApplicationCategoryType` + Info.plist | P1 |
| PLT-11 | Depuração de GPU | Metal HUD, captura de quadro do Xcode | P1 |
| PLT-12 | Ampliação com MetalFX | upscaling espacial | P3 |
| PLT-13 ⚠ | HDR/EDR | `CAMetalLayer.wantsExtendedDynamicRangeContent` | P3 |
| PLT-14 | tvOS: foco e controle remoto | GameController + foco | P2 |
| PLT-15 ⚠ | visionOS: janela 2D; imersivo (RealityKit) depois | janela 2D no MVP; imersivo fora | MVP / FORA |
| PLT-16 | Acessibilidade | SwiftUI (VoiceOver), Reduce Motion, daltonismo | P2 |
| PLT-17 | Privacidade e App Store (manifestos de privacidade, ATT) | documentação | P1 |
| PLT-18 | Ícones, launch screen, Info.plist | templates | P1 |

## 21. Editor (EDT)

Resumo do editor do Godot, para guiar a Fase 6. Detalhe das telas e ferramentas:

| ID | Feature do editor | Detalhes | Forge | Pri |
|---|---|---|---|---|
| EDT-01 ⚠ | Dock de cena | criar/excluir/duplicar, arrastar para reordenar/reparentar, renomear, seleção múltipla, grupos, alternar visibilidade, travar, instanciar cena | painel de hierarquia (6.3) | P1 |
| EDT-02 ⚠ | Inspetor | tipos: bool, int, float, string, enum, flags, cor (alfa/HDR), vetores, rect, recurso (arrastar), array/dict; `@export_range/enum/file/group/subgroup`, tooltips, resetar ao padrão, copiar/colar, favoritos, edição de vários objetos | inspetor gerado do registro (6.5) | P1 |
| EDT-03 ⚠ | Viewport 2D | ferramentas: selecionar (caixa), mover, girar, escalar, panorâmica, régua, pivô; snap (grade/inteligente/pixel); guias; zoom (ajustar/100%); mostrar origem, grade, área segura, limites da câmera | viewport (6.2, 6.4) | P1 |
| EDT-04 | Gizmos de nós | formas de colisão, luzes, limites de câmera, caminhos, navegação; editar pontos de polígono | gizmos (6.4) | P1 |
| EDT-05 ⚠ | Executar | tocar projeto/cena/cena customizada, pausar, parar | botão "Run" + processo do jogo (Fase 7) | P1 |
| EDT-06 ⚠ | Opções de depuração ao rodar | colisões visíveis, caminhos visíveis, navegação visível, sincronizar mudanças de cena e de script (hot reload), manter depurador aberto | flags de debug | P1 |
| EDT-07 ⚠ | Hot reload | sincronizar cena em execução | Fase 7 | P1 |
| EDT-08 ⚠ | Depurador | pilha, erros, profiler de funções, profiler visual (CPU/GPU por quadro), monitores (FPS, tempos de processo/física, memória, objetos, nós, órfãos, draw calls, vértices, memória de vídeo, objetos de física/pares/ilhas, latência de áudio), cena remota + inspetor remoto editável, breakpoints | inspetor de `World` remoto + Instruments (Fase 9) | P2 |
| EDT-09 | Painel de saída/log | `print`, avisos, erros com link para a origem | console | P1 |
| EDT-10 ⚠ | Navegador de arquivos | busca, filtro, arrastar e soltar, mover/renomear **corrigindo dependências**, favoritos, miniaturas, dependências ausentes | navegador de assets (6.7) | P1 |
| EDT-11 | Dock de importação | presets de textura, reimportar | importação (RES-05) | P1 |
| EDT-12 ⚠ | Dock de nó | conectar sinais pela UI, editar grupos | conexões de eventos (P2) | P2 |
| EDT-13 ⚠ | Histórico | lista de undo/redo | desfazer/refazer (6.6) | P1 |
| EDT-14 | Editor de animação | linha do tempo, trilhas, Bézier, onion skin, snap (passo/FPS), copiar/colar, loop, velocidade | 6.9 | P1 |
| EDT-15 | Editor de SpriteFrames | quadros, fps, loops, importar sprite sheet | editor de sprites | P1 |
| EDT-16 ⚠ | Editor de TileSet e TileMap | ver TIL-19 | 6.8 | P1 |
| EDT-17 | Editor de shader | destaque de sintaxe, autocompletar, marcadores de erro, preview ao vivo | abre MSL no Xcode (editor próprio P3) | P3 |
| EDT-18 | Editor de script | autocompletar, docs, breakpoints | **Xcode** (decisão: código fica no Xcode) | APPLE |
| EDT-19 | Configurações do projeto | geral, mapa de input, localização, autoloads, plugins, globais de shader, tags de grupo | `forge.project.json` + tela | P1 |
| EDT-20 | Configurações do editor | tema, atalhos, fontes, escala, editor externo | preferências do app | P2 |
| EDT-21 ⚠ | Gerenciador de projetos | criar, importar, escanear, templates | assistente "Novo projeto" (Fase 8) | P1 |
| EDT-22 | Controle de versão | UI de commit/diff/stage | git por fora; formato textual já resolve o diff | P3 |
| EDT-23 ⚠ | Plugins do editor | `EditorPlugin`: inspetores, gizmos, docks, importadores, exportadores customizados | `ForgeEditorPlugin` | P3 |
| EDT-24 | Layouts e abas | abas de cena, layouts salvos, modo sem distração | casca do app | P2 |
| EDT-25 | Busca | abrir rápido, buscar em arquivos, paleta de comandos (`4.x`) | paleta de comandos | P2 |
| EDT-26 | Documentação integrada | referência de classes (F1) | DocC | P2 |
| EDT-27 | Exportar | presets, filtros, criptografia, deploy com um clique, templates | Xcode (Fase 8) | APPLE |
| EDT-28 ⚠ | Auto-save e recuperação | backup, aviso de alterações não salvas | document-based app | P1 |
| EDT-29 | Várias instâncias do jogo | rodar N janelas (multiplayer local) | opcional | P3 |
| EDT-30 | Tradução | geração de POT, tabelas | String Catalogs | P2 |

## 22. Depuração e testes (DBG)

| ID | Feature no Godot | Forge | Pri |
|---|---|---|---|
| DBG-01 ⚠ | `print`, `printerr`, `push_warning`, `push_error`, `assert`, `breakpoint` | `os.Logger` + `Debug.warning/assert` | MVP |
| DBG-02 ⚠ | Desenho de depuração (colisões, navegação, caminhos) | `DebugDraw` | P1 |
| DBG-03 | Monitores de performance, monitores customizados (`Performance`) | `Metrics` + signposts do Instruments | P1 |
| DBG-04 | Contador de FPS / overlay de estatísticas | overlay de depuração | MVP |
| DBG-05 ⚠ | Modos de depuração do viewport (overdraw, wireframe) | captura de quadro do Xcode | P3 |
| DBG-06 | Logs em arquivo; relatório de falhas | `os_log`, MetricKit | P2 |
| DBG-07 | Testes automatizados (GUT/GdUnit são da comunidade) | Swift Testing + modo headless (CORE-16) + golden images | MVP |
| DBG-08 | Captura de tela em runtime (`viewport.get_texture().get_image()`) | `Screenshot` | P1 |
| DBG-09 ⚠ | Movie Maker (gravar quadros determinísticos) | — | P3 |

## 23. Localização (I18N)

| ID | Feature no Godot | Forge | Pri |
|---|---|---|---|
| I18N-01 ⚠ | `TranslationServer`, CSV/PO/MO, `tr()`, `tr_n()` (plural), contexto | String Catalogs (`.xcstrings`) | P1 |
| I18N-02 | Troca de idioma em runtime | `Locale` + recarga | P1 |
| I18N-03 ⚠ | Remapeamento de recursos por idioma (texturas/áudio) | `AssetRemap` | P2 |
| I18N-04 | Fontes de fallback por idioma, RTL, espelhamento de layout | Core Text, SwiftUI | P1 |
| I18N-05 | Formatação de números e datas | `Foundation` | APPLE |
| I18N-06 | Pseudo-localização | opção de teste | P3 |

## 24. Rede (NET) — fora do escopo

`HTTPRequest`, `StreamPeer`/`PacketPeer`, UDP/TCP, WebSocket, WebRTC, UPNP, **multiplayer de alto nível** (ENet, RPC, `MultiplayerSpawner`, `MultiplayerSynchronizer`, autoridade): **FORA** do MVP e do pós-MVP básico. Alternativas Apple para um módulo futuro (P3): GameKit (Game Center em tempo real e por turnos), `Network.framework`, MultipeerConnectivity.

## 25. Linguagem (GDScript → Swift)

Não há o que implementar, mas as ideias do GDScript que os desenvolvedores usam tem equivalente e precisam ser **documentadas** no guia "Godot → Forge" (etapa 4.2):

| GDScript | Swift / Forge |
|---|---|
| `@export` (propriedades no inspetor) | componentes `Codable` + metadados do registro (1.3) |
| `signal` / `connect` / `emit` | `EventChannel<T>` (SCN-09) |
| `await` | `async/await` |
| `@onready`, `$Filho` | consulta por entidade/nome |
| `@tool` | `ForgeEditorPlugin` (EDT-23) |
| `class_name` | registro de componentes |
| tipagem estática, enums, lambdas, `match` | Swift nativo |
| grupos (`add_to_group`) | `Tags` (CORE-11) |
| `@rpc` | FORA |

## 26. 3D e outros — fora do escopo

`Node3D`, malhas, materiais PBR, luzes e sombras 3D, GI, física 3D, navegação 3D, `Skeleton3D`, CSG, `GridMap`, decalques, névoa, oclusão, VR/AR (WebXR/OpenXR). **FORA.** ARKit/RealityKit ficam para módulos opcionais (Fase 9).

---

## 27. Errata: correções verificadas no código (Godot 4.8-dev)

Cada linha corrige o item de mesmo ID (marcado ⚠ acima). Fonte: relatório em `revisao-godot/<nome>.md`, que traz o `arquivo:linha`.

| ID | Correção | Relatório |
|---|---|---|
| CORE-01 | O limite é `max_physics_steps_per_frame` = 8 e o excedente é **descartado** (perde tempo de propósito, `main.cpp:4982`). Há ainda `physics_jitter_fix` 0,5, `delta_smoothing` e o histórico de passos típicos de `MainTimerSync`; o `process_step` entregue aos nós é suavizado, não é o tempo real. | nucleo_cenas |
| CORE-02 | `time_scale` multiplica o delta, **não** a taxa de passos físicos; existem dois fatores (usuário/jogo); `ignore_time_scale` em `Timer`/`SceneTreeTimer`; `SceneTree.set_suspend` congela. | nucleo_cenas |
| CORE-03 | `paused` **também desliga o servidor de física**: um corpo `ALWAYS` recebe `_physics_process` mas não é simulado. `DISABLED` notifica; a raiz não pode ser `INHERIT`; `PAUSED/UNPAUSED` só disparam quando o efeito líquido muda. | nucleo_cenas |
| CORE-04 | **Erro conceitual:** a prioridade é **por instância** (process e physics separados), com desempate pela **ordem da árvore** (`node.h:190-196`); não é por sistema. Em ECS isso exige uma lista de processamento pré-ordenada. | nucleo_cenas |
| CORE-05 | O modo de baixo consumo só pula o **desenho**; a simulação roda todo quadro e o motor dorme 6900 µs. Falta `frame_delay_msec`. | nucleo_cenas |
| CORE-07 | Em 2D é feita no **servidor de render** (`renderer_canvas_cull.cpp:352,2757`), com `prev/curr` do transform **local**; `SceneTreeFTI` é só 3D. Modo por nó, `reset_physics_interpolation()`, flag global padrão `false`. O rótulo "4.3+" não foi confirmado. | nucleo_cenas |
| CORE-08 | Autoload é um **Node (ou cena) filho da raiz**, na árvore, com `process_mode`, que sobrevive à troca de cena (`main.cpp:4526`); "recurso de mundo" cobre só os dados. | nucleo_cenas |
| CORE-10 | `Timer` emite **no máximo um `timeout` por quadro** (`timer.cpp`, `if`, não `while`); `SceneTreeTimer` tem `process_always=true` por padrão e é processado depois dos nós; faltam `ignore_time_scale` e os 3 flags de `create_timer`. | nucleo_cenas / animacao |
| CORE-11 | `get_nodes_in_group` devolve em ordem da árvore; faltam `call_group_flags` (REVERSE/DEFERRED/UNIQUE), `notify_group`, `set_group`; "persistente" só afeta a cena salva. | nucleo_cenas |
| CORE-12 | Ordem real: `enter_tree` pai→filhos, `ready` filhos→pai e **uma única vez**, `exit_tree` em ordem reversa. Mutar a hierarquia durante a propagação é erro (`blocked`). | nucleo_cenas |
| CORE-13 | Não há pausa automática ao perder foco: só a notificação (e `release_pressed_events`). "Pausar ao perder foco" é decisão do Forge, não paridade. | nucleo_cenas / input_plataforma |
| CORE-15 | Faltam `main_scene`, `main_loop_type`, `physics/common/*` (ticks, max steps, jitter, interpolação), `auto_accept_quit`, `low_processor_mode`, `display/window/stretch/*`, `layer_names/*`, `config_version`, overrides por feature (`setting.ios=`). | nucleo_cenas / recursos_texto |
| SCN-01 | Colisão de nomes **renomeia automaticamente**; `reparent` = `remove_child`+`add_child` (dispara exit/enter, sem novo `_ready`); filhos internos; `add_child` proibido com o pai ocupado. | nucleo_cenas |
| SCN-02 | Formato `format=3|4` escolhido pelo conteúdo; `load_steps` removido; faltam `[editable]`, `instance=`, `groups=`, `index=`, `owner=`, `unique_id=`, `parent_id_path`. | recursos_texto |
| SCN-03 | `instantiate` **não** adiciona à árvore; dá para alterar propriedades antes do `enter_tree`. | nucleo_cenas |
| SCN-04 | Herança e instanciar são o **mesmo mecanismo** (`TYPE_INSTANTIATED`, delta contra a pilha de estados, `packed_scene.cpp:296-382`): projetar na 1.5. | nucleo_cenas |
| SCN-05 | "Editable Children" é só flag de editor. O arquivo guarda o delta por nó; **remoção não é registrada** (o nó some e o Godot avisa `has vanished`). | nucleo_cenas |
| SCN-06 | Remove a cena atual na hora, mas libera/adiciona a nova no fim do `process` (`_flush_scene_change`); chamadas repetidas descartam a pendente; carga síncrona. | nucleo_cenas |
| SCN-07 | A fila é esvaziada no fim de **cada tick físico e de cada `process`**; o nó continua processando até lá; liberar é sempre recursivo. | nucleo_cenas |
| SCN-09 | Há 6 flags (`DEFERRED, PERSIST, ONE_SHOT, REFERENCE_COUNTED, APPEND_SOURCE_OBJECT, INHERITED`); sinais **não** são tipados no motor; emissão síncrona com cópia dos slots; `ONE_SHOT` desconecta antes do callback. | nucleo_cenas |
| SCN-10 | Um `Node` puro **quebra** a cadeia de transform/visibilidade/modulate (`CanvasItem.xml:11`); no Forge a entidade sem `Transform2D` é transparente (diferença deliberada). | nucleo_cenas |
| SCN-13 | **Não existe no Godot** (`change_scene_*` não recebe payload). Extensão do Forge. | nucleo_cenas |
| XFM-02 | `top_level` também muda a **ordem de desenho**; notificações de transform são enfileiradas e entregues em `flush_transform_notifications`. | nucleo_cenas |
| XFM-03 | O Z **não cruza `CanvasLayer`**: cada camada é um canvas separado. | render2d |
| XFM-04 | Não existe "modo YSort no Layer": é por item e ordena só os **descendentes** do item, pelo Y **relativo ao dono do sort**, e só entre o mesmo `z`. | render2d |
| XFM-06 | Item com `modulate.a < 0,007` é cortado junto com os filhos. | render2d |
| XFM-07 | `visibility_layer` é comparado com `Viewport.canvas_cull_mask` (não com câmera) e **não é herdado**. | render2d |
| XFM-09 | `use_parent_material` propaga o material do dono até quebrar a cadeia; `clip_children` tem `DISABLED/ONLY/AND_DRAW`; faltam `show_behind_parent` e `move_to_front`. | render2d |
| XFM-10 | Camada padrão é **1** (int32 completo); campos: `transform`, `follow_viewport_enabled`, `follow_viewport_scale`, `custom_viewport`; mesmo índice → ordem **não determinística**. | nucleo_cenas / render2d |
| XFM-11 | `CanvasGroup` copia um retângulo do framebuffer (não é render para textura separada); tem `use_mipmaps`; `clip_children` não funciona dentro dele. | render2d |
| XFM-12 | É **por canvas**; só um ativo; não afeta itens `unshaded`/`light_only`. | render2d |
| XFM-16 | `_draw` é **retido** (lista de comandos até `queue_redraw`); faltam `draw_dashed_line`, `draw_ellipse(_arc)`, `draw_style_box`, `draw_msdf/lcd_texture_rect_region` etc. | render2d |
| XFM-17 | Dois ajustes distintos; `snap_2d_transforms_to_pixel` é aplicado **por nível** (item e pai separadamente). | render2d |
| SPR-02 | `loop` é `loop_mode` (NONE/LINEAR/PINGPONG); faltam `animation_changed`, `sprite_frames_changed`; tempo do quadro = `1/(fps·duration)`; `AnimatedTexture` está deprecated. | animacao / render2d |
| SPR-03 | `AtlasTexture` tem `margin` e `filter_clip`; fatiar e empacotar são do importador, não do runtime. | render2d |
| SPR-04 | SVG em escala é `DPITexture`; existem `StreamedTexture2D` e `PortableCompressedTexture2D`. | render2d |
| SPR-05 | O blend mode entra na **chave do pipeline**, não é um uniforme. | render2d |
| SPR-07 | Faltam `closed` e `default_color`; geometria sai como polígono e **não entra no batch**. | render2d |
| SPR-08 | `invert_enabled`/`invert_border`; faltam `antialiased`, `vertex_colors`, `skeleton`; triangulação depende de `Geometry2D`. | render2d |
| SPR-09 | Limites são `limit_begin/end`; faltam `screen_offset`, `follow_viewport`; a repetição é feita **no renderer**. | render2d |
| SPR-14 | Glow 2D só funciona reaproveitando o pipeline 3D (`BG_CANVAS`); não existe passe próprio. | render2d |
| CAM-01 | `anchor_mode` = `FIXED_TOP_LEFT`/`DRAG_CENTER`; falta `custom_viewport`. | render2d |
| CAM-03 | A suavização é `lerp(speed·dt)` **instável** e o código tem um FIXME admitindo bug; não copiar literalmente. | render2d |
| CAM-06 | **`Camera2D.priority` não existe** no Godot (verificado). É extensão do Forge. | render2d |
| CAM-08 | Faltam `content_scale_size` e `content_scale_factor`; o modo `viewport` renderiza em resolução interna e amplia. | render2d / input_plataforma |
| CAM-09 | `worldToScreen` não existe; as APIs reais são `get_canvas_transform/get_viewport_transform/get_global_mouse_position…`. | render2d |
| CAM-10 | `transparent_bg`, `msaa_2d`, `world_2d`, `canvas_cull_mask` são do `Viewport`; `WHEN_VISIBLE` usa "foi usado no quadro anterior" (1 quadro de atraso). | render2d |
| CAM-12 | Dois mecanismos: MSAA 2D e `antialiased` por desenho (feathering). | render2d |
| LIT-01 | **Sem `texture` a luz não renderiza**; o alcance é o tamanho da textura × escala (não há raio analítico); faltam `shadow_item_cull_mask`, `offset`, `editor_only`. | render2d |
| LIT-02 | Não há `angle`: a direção vem da **rotação do nó**; até 8 direcionais. | render2d |
| LIT-03 | `cull_mode` é do `OccluderPolygon2D`, não do `LightOccluder2D`. | render2d |
| LIT-04 | `CanvasTexture` é um recurso de textura (difusa+normal+especular), não "por sprite". | render2d |
| LIT-06 | O SDF 2D nasce de `LightOccluder2D` com `sdf_collision` e é consumido por partículas e `texture_sdf()`. | render2d / particulas_nav |
| SHD-01 | **`MODULATE` não existe em `canvas_item`** (só em `texture_blit`); faltam `REGION_RECT`, `NORMAL_MAP`, `POINT_COORD`, matrizes, `INSTANCE_CUSTOM`, `AT_LIGHT_PASS`; a tela exige `hint_screen_texture`. | render2d |
| SHD-03 | A "textura da tela" é **uma cópia** do framebuffer, cacheada, que encerra o draw list; precisa de `BackBufferCopy`. | render2d |
| SHD-05 | `CanvasItemMaterial`: 6 blend modes, `light_mode`, e a animação de partículas (`particles_anim_*`) só vale para partículas. | render2d |
| SHD-06 | Não há cadeia de passes 2D nativa; "quad de tela inteira" é um padrão de uso. Cadeia = extensão do Forge. | render2d |
| TIL-01 | `layout` tem 6 valores; iso/half-offset/hex compartilham a mesma matemática parametrizada (~230 linhas). | tilemap |
| TIL-02 | `use_texture_padding` é da textura de runtime; tiles maiores que 1 célula (`size_in_atlas`); ids de fonte esparsos; na coleção de cenas o id da cena é o `alternative_tile`. | tilemap |
| TIL-03 | Os flips de `TileData` (alternativo) são diferentes dos **bits de transformação da célula** (`FLIP_H=1<<12`…). | tilemap |
| TIL-04 | **`TileData.layers` não existe**: as camadas são definidas no **TileSet**; atrito/quique vêm do `PhysicsMaterial` da camada. | tilemap |
| TIL-05 | **Não existe `TileAnimation`**: a animação é por tile base no atlas e roda **no renderer** (`canvas_item_add_animation_slice`), sem rebuild. | tilemap |
| TIL-07 | O solver está em **`TileMapLayer`**, é **guloso e dependente de ordem**, sem backtracking; 16 vizinhos; 3 modos de pintura (Connect, Path, Pattern); `set_cell` não reavalia terrenos. | tilemap |
| TIL-11 | Os padrões ficam no `TileSet`; `map_pattern` corrige a paridade de linhas em hex/iso. | tilemap |
| TIL-12 | Assinatura real sem argumento `layer`; **duplica o `TileData` inteiro por célula**; faltam `notify_runtime_tile_data_update`, `_update_cells`. | tilemap |
| TIL-13 | "Poucos draw calls" é falso: um `CanvasItem` por quadrante (e novo item a cada mudança de material/z), um comando por tile; sem culling por tile; com y-sort o quadrante é **um por linha Y**. | tilemap |
| TIL-14 | Colisores são corpos por quadrante e por chave `(camada, velocidade, one-way, margem)`, com polígonos **fundidos (Clipper) e re-decompostos**. | tilemap |
| TIL-17 | `TileMapLayer` usa `self_modulate` (não `modulate`). | tilemap |
| TIL-19 | Falta o **editor de TileSet**, maior que o de mapa (≈ 16,9 mil linhas no total). | tilemap / editor |
| PTC-01 | Faltam `amount_ratio`, `seed`, `interp_to_end`, `collision_base_size`, `lifetime_randomness`; `fixed_fps` GPU=30 × CPU=0; `interpolate` só na GPU; `draw_order` padrão GPU=lifetime × CPU=index. | particulas_nav |
| PTC-02 | 2D usa `POINT, SPHERE(círculo), SPHERE_SURFACE, RECTANGLE/BOX, POINTS, DIRECTED_POINTS, RING`; faltam `emission_shape_offset/scale`, texturas de emissão. | particulas_nav |
| PTC-03 | `direction`/`gravity` são **Vector3** na GPU (gravidade (0, −9.8, 0)) e **Vector2 (0,980)** na CPU; faltam `radial/directional_velocity`, `inherit_velocity_ratio`, `damping_as_friction`. | particulas_nav |
| PTC-06 | Turbulência é ruído simplex **dentro do shader** (só GPU). | particulas_nav |
| PTC-07 | O colisor 2D é o **SDF do render target** gerado de `LightOccluder2D`, com um único colisor; não há colisão contra corpos de física. | particulas_nav |
| PTC-08 | O enum tem também `AT_START`; em 2D o `sub_emitter` é outro `GPUParticles2D` com 1 quadro de latência; `CPUParticles2D` não tem sub-emissores. | particulas_nav |
| PTC-09 | Faltam `emit_particle`, `request_particles_process`, `capture_rect`, `convert_from_particles`; `finished` só com `one_shot`. | particulas_nav |
| PHY-01 | `jitter_fix` não é da física; solver padrão 16 iterações; a ordem do passo é o que importa (ver `REVISAO_GODOT.md`). | fisica2d |
| PHY-02 | **`KinematicBody` não existe**: modos do servidor `STATIC, KINEMATIC, RIGID, RIGID_LINEAR`; `AnimatableBody2D.sync_to_physics` é incompatível com `move_and_collide`. | fisica2d |
| PHY-03 | Damping **não** é exponencial: `v *= max(0, 1 − dt·d)`; faltam `custom_integrator`, `center_of_mass`, `get_colliding_bodies`; CCD só para `RigidBody` com cast ray/shape. | fisica2d |
| PHY-05 | `body_entered/exited` só com `contact_monitor` **e** `max_contacts_reported > 0`. | fisica2d |
| PHY-06 | Defaults que definem o feel: `safe_margin` 0,08, `max_slides` 4, `floor_max_angle` 45°, `floor_snap_length` 1, `wall_min_slide_angle` 15°, `up_direction` (0,−1). | fisica2d |
| PHY-08 | `platform_floor_layers/wall_layers` são máscaras que **excluem** plataformas. | fisica2d |
| PHY-09 | Falta o parâmetro interno `cancel_sliding`; `KinematicCollision2D` tem mais campos; falta `test_move`. | fisica2d |
| PHY-10 | **Não existe um `space_override`**: são três independentes (gravidade, damping linear, damping angular); faltam `gravity_point_center`, `audio_bus_name`; `monitoring` × `monitorable`. | fisica2d |
| PHY-11 | `CapsuleShape2D` tem `mid_height`; `ConcavePolygon` como segmentos; falta `custom_solver_bias`; `WorldBoundary` e `SeparationRay` são casos especiais do solver. | fisica2d |
| PHY-12 | Falta `one_way_collision_direction` (a direção é configurável, não só "para cima"). | fisica2d |
| PHY-13 | A regra de máscara é **assimétrica** (`godot_body_pair_2d.cpp:259`); faltam `collision_priority` e `disable_mode`. | fisica2d |
| PHY-14 | Faltam `add_exception_rid`, `clear_exceptions`, `get_collider_shape/rid`, `force_raycast_update`. | fisica2d |
| PHY-17 | `DampedSpringJoint2D` tem `length`; `GrooveJoint2D` tem `length` e `initial_offset`; junta só liga `PhysicsBody2D`. | fisica2d |
| PHY-18 | `rough` **nega** o atrito e `absorbent` **nega** o quique; combinação: atrito `abs(min)`, quique **soma** limitada a 0..1. | fisica2d |
| PHY-19 | Lista real de 13 configurações em `physics_server_2d.cpp:354-368` (gravidade 980, damp 0,1/1,0, sono, 16 iterações, `contact_bias` 0,8…). | fisica2d |
| PHY-21 | Interpolação (`SceneTreeFTI`, 984 linhas) e CCD são assuntos separados; CharacterBody não tunela porque `body_test_motion` varre o movimento todo. | fisica2d |
| PHY-23 | O picking vive no **`Viewport`** (`viewport.cpp` ~790-1010), não em `CollisionObject2D`. | fisica2d |
| PHY-24 | `PhysicsServer2D` é a fronteira arquitetural (RIDs, `_wrap_mt`, `_dummy`, `_extension`), não um extra P3. | fisica2d |
| NAV-01 | Faltam `cell_shape`, `jumping_enabled` (JPS), `offset`, 4 heurísticas, 4 modos de diagonal; `AStarGrid2D` é autocontido (793 linhas). | particulas_nav |
| NAV-02 | O bake usa Clipper2 (4,8 mil linhas) e polypartition e percorre a árvore de nós. | particulas_nav |
| NAV-03 | `time_horizon` **não existe**: são `time_horizon_agents/obstacles`; faltam `target_reached`, `path_changed`, camadas/prioridade de avoidance, `path_postprocessing`. | particulas_nav |
| NAV-04 | `NavigationObstacle2D` tem modo círculo e modo polígono; `carve_navigation_mesh` exige novo bake. | particulas_nav |
| NAV-05 | `NavigationServer2D` (137 métodos) é a **base** de regiões/agentes/links, não um extra P3. | particulas_nav |
| INP-01 | Faltam `key_label`/`location`, `global_position`/`button_mask`, `screen_relative/velocity`, `pen_inverted/tilt`, `canceled`, `command_or_control_autoremap`, `InputEventMIDI`; só existem gestos `Magnify` e `Pan`. | input_plataforma |
| INP-02 | `get_vector` com deadzone `-1` usa a média das deadzones e zona morta circular; `just_pressed` depende da **fase** (físico × quadro) e um evento no meio do passo só vale no próximo passo físico. | input_plataforma |
| INP-03 | Deadzone padrão 0,2; estado por dispositivo; faltam as ações `ui_*` padrão; "salvar bindings" não é nativo. | input_plataforma |
| INP-04 | A ordem está certa, mas o **estado de polling é atualizado antes do dispatch**: a UI e `set_input_as_handled` nunca bloqueiam `is_action_pressed`; nós são chamados em ordem inversa da árvore; o picking é adiado para o tick de física. | input_plataforma |
| INP-05 | São 5 modos (`CONFINED_HIDDEN`) + `mouse_mode_override`. | input_plataforma |
| INP-06 | No iOS **não há** `UIGestureRecognizer`: pinça/pan por toque é do jogo; até 32 toques. | input_plataforma |
| INP-07 | **`VirtualJoystick` já existe** (`scene/gui/virtual_joystick.cpp`); `TouchScreenButton` está em `scene/2d/physics`. | input_plataforma / fisica2d |
| INP-08 | **O Godot não usa GCController**: usa SDL3 (`drivers/sdl/joypad_sdl.cpp` + `SDL_mfijoystick.m`); o SDL entrega calibração de giroscópio, touchpad, LED e rumble de 2 motores. | input_plataforma |
| INP-09 | `vibrate_handheld` usa CoreHaptics (1 evento contínuo); vibração de controle usa `SDL_RumbleJoystick`. | input_plataforma |
| INP-10 | Sensores por polling por quadro, girando pela orientação da **interface**. | input_plataforma |
| INP-11 | Faltam IME (`NSTextInputClient`), `UIKeyInput` do iOS, layouts de teclado. | input_plataforma |
| INP-15 | **O Godot não tem tvOS**: não é paridade. | input_plataforma |
| PLT-03 | `scenePhase` não equivale ao ciclo de vida do Godot (foco→para display link e áudio; `memory warning` é notificação própria). | input_plataforma |
| PLT-10 | O Godot não tem Game Mode: extensão. | input_plataforma |
| PLT-13 | O Godot tem API de HDR/EDR e verifica o headroom a cada quadro no iOS. | input_plataforma |
| PLT-15 | O Godot tem `platform/visionos/` e um módulo XR; a janela 2D segue o mesmo caminho do iOS. | input_plataforma |
| AUD-01 | Faltam `playback_type`, `volume_linear`; `max_polyphony` padrão 1 e estourar **mata o mais antigo**; `finished` sai no polling do quadro, uma vez por lote; a pausa segue a árvore. | audio |
| AUD-02 | `area_mask` **não** mexe na atenuação: serve para achar `Area2D` com `audio_bus_override`; falta `attenuation` (`pow(1−d/max, att)`); pan linear pela **largura do viewport**; sem Doppler. | audio |
| AUD-03 | O ouvinte padrão é o **centro do viewport**, não a câmera. | audio |
| AUD-04 | QOA é formato interno do WAV; o Godot só lê WAV, OGG e MP3 (AAC/CAF/M4A é extensão do Forge). | audio |
| AUD-05 | `AudioStreamPolyphonic` ausente; o Interactive é máquina de transições sincronizadas ao beat (1.052 linhas) e exige `bpm/beat_count/bar_beats`. | audio |
| AUD-06 | Solo propaga pelos `send`s; limites `MAX_BUSES_PER_PLAYBACK=6`; desligamento de bus silencioso; mix em blocos de 512. | audio |
| AUD-07 | `Limiter` está deprecated (usar `HardLimiter`); faltam `Capture`, `BandLimit`; só ≈ 6 dos 17 efeitos existem como `AVAudioUnit`. | audio |
| AUD-08 | Trim/normalize só no WAV; OGG/MP3 têm `loop`, `bpm`, `beat_count`, `bar_beats`. | audio |
| AUD-09 | A referência de paridade é `AudioStreamPolyphonic.play_stream(…, bus)`; o `playOneShot` do Forge precisa aceitar `bus:`. | audio |
| AUD-10 | Não é helper: é um módulo com máquina de estados na thread de áudio. | audio |
| AUD-12 | O Godot só configura categoria/mix e trata interrupção no iOS; não trata mudança de rota. | audio |
| ANI-01 | `step` só é usado pelo editor; faltam `markers`. | animacao |
| ANI-02 | **7 modos de interpolação** (`MAKIMA`, `MAKIMA_ANGLE`); **easing por chave** (`Math::ease`); `UPDATE_CAPTURE` é só uma flag; não interpoláveis viram discretos. | animacao |
| ANI-03 | Trilha Bézier anima **um float**; as trilhas 3D ficam fora; áudio usa `AudioStreamPolyphonic` (32 vozes). | animacao |
| ANI-04 | `playback_process_mode` e `root_node` migraram para `AnimationMixer`; `callback_mode_discrete` tem 3 valores; **não existe** `animation_looped`; `RESET` é uma animação com esse nome. | animacao |
| ANI-05 | É `NodePath` com subcaminho (`Nó:prop:sub`), resolvido uma vez e cacheado; aplica com `set_indexed`. | animacao |
| ANI-06 | Movimento de raiz é 3D; faltam `Sub2` e os Observers. | animacao |
| ANI-07 | `from/from_current/as_relative/set_delay/set_custom_interpolator` são do `PropertyTweener`; `set_loops(0)` = infinito; faltam `SubtweenTweener`, `AwaitTweener`, `custom_step`. | animacao |
| ANI-08 | A ordem numérica do enum difere da listada; `Math::ease` é um segundo sistema de easing; **não há testes de Tween** no Godot (valores de referência vêm de `easing_equations.h`). | animacao |
| ANI-09 | `Curve` só tem `TANGENT_FREE/LINEAR`; `Gradient` tem `interpolation_color_space` (OKLAB). | animacao |
| ANI-10 | Falta `cubic_interp`. | animacao |
| ANI-12 | **Não existe trilha de sinal**: eventos são trilhas de método, com regras de disparo (`DEFERRED`/`IMMEDIATE`, flags de loop). | animacao |
| ANI-13 | O editor de animação tem ≈ 24,9 mil linhas (XL). | animacao / editor |
| RES-01 | O cache é **fraco**; faltam `duplicate_deep` e flags de duplicação. | recursos_texto |
| RES-02 | `preload` é do GDScript; faltam `list_directory`, `has_cached`, `get_dependencies`; 7 flags do `ResourceSaver`. | recursos_texto |
| RES-03 | `.tscn` e `.tres` são o mesmo formato com cabeçalhos diferentes. | recursos_texto |
| RES-04 | O UID vive em 3 lugares (cabeçalho, `.import`, `.uid` lateral); inteiro de 63 bits em base 34; referência = UID **e** caminho. | recursos_texto |
| RES-05 | **Não existe preset "2D pixel"**: pixel art é `default_texture_filter` do projeto + `texture_filter` por nó; presets reais: Auto-Detect/2D/3D; `fix_alpha_border`, `premult_alpha`. | recursos_texto |
| RES-07 | Mover/renomear sem quebrar é trabalho do editor (`rename_dependencies`); fora dele só o UID salva. | recursos_texto |
| RES-08 | O Godot **não usa observador de arquivos**: varre por mtime/md5 ao ganhar foco e recarrega no lugar (`copy_from`). | recursos_texto |
| RES-10 | 2D é `Lossless` por padrão; VRAM só no preset 3D. | recursos_texto |
| DAT-02 | `ConfigFile` é INI em caminho arbitrário; `UserDefaults` é outra coisa; `ProjectSettings` = `project.godot`. | recursos_texto |
| DAT-03 | O JSON do Godot lê todo número como `double` (inteiros > 2⁵³ corrompem); `var_to_str` não é JSON. | recursos_texto |
| TXT-01 | `Label` é um `Control`; `line_spacing` não é propriedade do Label (vem de `LabelSettings`); faltam `autowrap_trim_flags`, `justification_flags`, `uppercase`, `resize_font_to_fit`… | recursos_texto |
| TXT-02 | Faltam `line_spacing`, `paragraph_spacing` e os efeitos empilhados de contorno/sombra. | recursos_texto |
| TXT-03 | A semântica depende de `visible_characters_behavior` (5 modos); em ligaduras/RTL "caractere" ≠ "glifo". | recursos_texto |
| TXT-04 | Só existe **MSDF** (não SDF simples); formatos: ttf/ttc/otf/otc/woff/woff2/pfb; BMFont **e** ImageFont; Core Text só enumera fontes. | recursos_texto |
| TXT-05 | Há dois `TextServer` (Advanced = HarfBuzz+ICU; Fallback sem bidi); a paridade é do Advanced. | recursos_texto |
| TXT-06 | Efeitos incluem `pulse`; ~30 tags; `rich_text_label.cpp` tem 8.745 linhas. | recursos_texto |
| TXT-07 | `draw_string` depende de um cache LRU de layout. | recursos_texto |
| I18N-01 | Tradução automática por `auto_translate_mode`; CSV com `?context/?plural/?pluralrule`; o Xcode **não** extrai strings de `.forge.json`. | recursos_texto |
| I18N-03 | O Godot recarrega os recursos remapeados ao mudar o locale. | recursos_texto |
| EDT-01 | "Travar" e "grupo de edição" são metadados `_edit_lock_`/`_edit_group_` (não os grupos de nós). | editor |
| EDT-02 | O mecanismo real é `PropertyInfo{type, hint, hint_string, usage}` (~45 hints, ~30 `usage`); o inspetor precisa de valor padrão e `usage`. | editor |
| EDT-03 | "Área segura" não existe no editor 2D; faltam lista de seleção, pintura de cena, snap a nós/pai, passos de rotação/escala. | editor |
| EDT-05 | "Pausar" é mensagem do depurador, não do executor; o jogo embutido na janela do editor é uma feature própria. | editor |
| EDT-06 | Sincronizar cena e sincronizar **script** são mecanismos distintos; hot reload de script não tem equivalente em Swift compilado. | editor |
| EDT-07 | O live edit é um fluxo de mensagens **por operação** (não diff de cena), gerado pelo undo/redo, sem versão de protocolo; é o item mais caro da trilha. | editor |
| EDT-08 | Misturava árvore/inspetor remoto (barato, reusa o protocolo) com profilers (viram Instruments). | editor |
| EDT-10 | Mover/renomear corrigindo dependências só funciona por causa dos UIDs. | editor |
| EDT-12 | Sem sinais por string no Forge, este item não existe (vira canais tipados). | editor |
| EDT-13 | Há um histórico por cena, um global e um remoto. | editor |
| EDT-16 | Editor de mapa e **editor de TileSet** são duas ferramentas de tamanhos muito diferentes. | editor / tilemap |
| EDT-21 | Com editor baseado em documentos, um gerenciador de projetos talvez seja desnecessário. | editor |
| EDT-23 | `EditorPlugin` é a base do próprio editor; o protocolo de plugin é necessário internamente desde o primeiro gizmo. | editor |
| EDT-28 | Não existe recuperação de cena após crash no Godot (só salvar antes de executar e "Recovery Mode"). | editor |
| DBG-01 | `breakpoint` é palavra-chave do GDScript. | editor |
| DBG-02 | Os flags de depuração passam no lançamento e também mudam em runtime; faltam "canvas item redraw" e "avoidance". | editor |
| DBG-05 | Overdraw/wireframe são do 3D. | editor |
| DBG-09 | Movie Maker é parte do executor e é barato com passo fixo e render offscreen (sugiro P2). | editor |

## 28. Itens adicionados pela revisão

Features reais do Godot (ou decisões necessárias ao Forge) que o catálogo não tinha.

| ID | Feature | Detalhes | Forge | Pri | Fonte no Godot |
|---|---|---|---|---|---|
| CORE-17 | Contrato do quadro | ordem fixa (física → nós → servidor de física → process → troca de cena → timers → `queue_free` → render); `MessageQueue` drenada 4–5× por quadro | "o quadro do Forge" em `ECS.md`; pontos de flush de `Commands` | MVP | `main/main.cpp:4948-5200` |
| CORE-18 | Descarte acima de `max_physics_steps`, `jitter_fix`, suavização de delta | estabilidade do passo fixo; o tempo excedente é perdido de propósito | `FixedStepClock` | MVP | `main_timer_sync.cpp:349-460` |
| CORE-19 | `SceneTree.set_suspend` e congelar o tempo | congela o jogo independente de `paused`; usado pelo depurador/editor | `World.suspend` | P2 | `scene_tree.cpp:1142-1190` |
| CORE-20 | Sinais globais da árvore | `process_frame`, `physics_frame`, `node_added/removed/renamed`, `tree_changed`, `scene_changed` | eventos do `World` | P1 | `SceneTree.xml:305-355` |
| CORE-21 | `process_thread_group` | processar nós em subthreads | sistemas em paralelo | P3 | `scene_tree.cpp:1254-1330` |
| SCN-16 | Ordem de irmãos (`move_child`, `get_index`) | define desenho, processamento e resultados de grupos | `ChildOrder` | MVP | `node.cpp` |
| SCN-17 | Mutação de hierarquia bloqueada durante a propagação | `add_child` no `_ready` do pai é erro | regra do `World` | MVP | `node.cpp:1721,1750` |
| SCN-18 | Renomeação automática de irmãos | colisão de nomes | regra de nome | MVP | `node.cpp:1539-1570` |
| SCN-19 | `MissingNode` / `MissingResource` | placeholder que **preserva** as propriedades e as regrava no save | `MissingEntity/Component/Prefab/Asset` | P1 | `scene/main/missing_node.cpp`, `core/io/missing_resource.cpp` |
| SCN-20 | `InstancePlaceholder` | adia a carga de sub-cenas até `create_instance` | prefab lazy | P2 | `instance_placeholder.cpp` |
| SCN-21 | Filhos internos | nós que o tipo cria e não aparecem a quem itera filhos | componentes auxiliares não listados | P2 | `node.cpp:1664-1689` |
| SCN-22 | ID estável do nó-base (`unique_scene_id`) | o override sobrevive a renomear/mover o nó-base | ID próprio da entidade (ADR 5) | MVP | `packed_scene.cpp:349-375` |
| SCN-23 | Autoload como entidade persistente | roda lógica, participa do `process_mode`, sobrevive à troca de cena | entidades persistentes do `SceneManager` | P1 | `main.cpp:4526-4583` |
| XFM-18 | `show_behind_parent`, `move_to_front` | desenha o filho antes do pai sem mexer no z | flag de ordem | P1 | `CanvasItem.xml:679` |
| XFM-19 | Notificações de transform | `TRANSFORM_CHANGED`, `set_notify_transform` | `didMutate` do registro | P1 | `canvas_item.h:235-241` |
| XFM-20 | Culling por retângulo global e corte de alfa | descarta itens fora da tela e com `modulate.a < 0,007` | culling no `cull` | MVP | `renderer_canvas_cull.cpp` |
| XFM-21 | `clip_children` | máscara por alfa dos filhos (`ONLY`, `AND_DRAW`) | modo do `RenderGroup` | P2 | `CanvasItem.xml` |
| XFM-22 | Scissor por item (`final_clip_rect`) | recorte retangular | `ClipRect` | P1 | `renderer_canvas_cull.cpp` |
| XFM-23 | Repeat no renderer (`repeat_size`, `repeat_times`) | tiling sem duplicar entidades; base do Parallax | `Repeat` | P1 | `renderer_canvas_cull.cpp` |
| XFM-24 | Interpolação de física por item | `prev/curr` local; modo por nó; reset automático | `PhysicsInterpolation` | P1 | `renderer_canvas_cull.cpp:2757` |
| SPR-17 | `DrawableTexture2D` / `BlitMaterial` | blit de texturas numa textura desenhável (novo no 4.8-dev) | `ImageBuffer` | P2 | `drawable_texture_2d.cpp` |
| SPR-18 | `BitMap` | máscara de bits → polígonos (oclusor/colisão a partir de sprite) | `BitMask` | P2 | `bit_map.cpp` |
| CAM-14 | `BackBufferCopy` | define região/modo da cópia da tela para shaders | `BackBufferCopy` | P1 | `scene/2d/back_buffer_copy.cpp` |
| CAM-15 | `canvas_cull_mask` do viewport | máscara de visibilidade por viewport (minimapa sem HUD) | `RenderLayers` do `RenderTarget` | P1 | `Viewport.xml` |
| SHD-10 | Uniformes globais e por instância | `ShaderGlobalsOverride`; `instance_uniforms_ofs` no `InstanceData` | parâmetros globais/por instância | P1 | `renderer_canvas_render_rd.h` |
| SHD-11 | Fallback em erro de shader | a compilação falha → o material usa o shader padrão | fallback do `Material` | MVP | `shader_data = default_version_data` |
| SHD-12 | Chave de pipeline, ubershader e compilação assíncrona | 6 variantes × blend × framebuffer; evita stutter | `MTLFunctionConstantValues` + cache | P1 | `_get_pipeline_specialization_or_ubershader` |
| SHD-13 | `group_uniforms`, `hint_default_*`, funções `texture_sdf*` | extras da linguagem de shader | anotações MSL | P2 | `shader_language.cpp` |
| LIT-08 | Limites de luz | 16 luzes/item, 256/render, 8 direcionais, sombra polar 2048×512 | limites do design | P1 | `renderer_canvas_render_rd.h:108` |
| PTC-13 | Trails | rastro em fita por partícula | Metal compute | P3 | `gpu_particles_2d.cpp` |
| PTC-14 | `amount_ratio`, `seed`, `use_fixed_seed`, `interp_to_end` | quantidade sem realocar; determinismo | `ParticleParams` | P1 (seed) | `gpu_particles_2d.h` |
| PTC-15 | Dados `CUSTOM` por partícula | `custom[4]` (vida, ângulo, frame, seed) lido pelo shader de desenho | campos custom | P2 | `particles_storage.h:66` |
| PTC-16 | `inherit_velocity_ratio` | herda a velocidade do emissor com `local_coords = false` | `ParticleParams` | P2 | `particle_process_material.cpp:2607` |
| PTC-17 | `emit_particle`, `request_particles_process`, `capture_rect` | emissão manual e pré-simulação | API do emissor | P2 | `gpu_particles_2d.cpp:894` |
| PTC-18 | `shader_type particles` | `process_material` como shader com `start()/process()` | shader de partículas | P3 | `particles_storage.cpp:107` |
| PTC-19 | Texturas de emissão | emitir a partir de pontos de uma imagem | `EmissionTexture` | P3 | `particle_process_material.*` |
| PHY-25 | `body_test_motion` e parâmetros/resultado | `PhysicsTestMotionParameters2D/Result2D`: margem, `recovery_as_collision`, `max_collisions`, exclusões | `testMotion` | P1 | `godot_space_2d.cpp:527` |
| PHY-26 | Recuperação de penetração e `rest_info` | 4 tentativas, fator 0,4, `min_contact_depth = margin·0,05` | parte de `testMotion` | P1 | `godot_space_2d.cpp` |
| PHY-27 | Exceções de colisão por corpo | ignora pares específicos (projéteis, ataques) | `CollisionException` | P1 | `physics_body_2d.cpp:164` |
| PHY-28 | `collision_priority` | peso na recuperação | campo do colisor | P2 | `collision_object_2d.cpp:671` |
| PHY-29 | `disable_mode` | Remove / MakeStatic / KeepActive | campo | P2 | `collision_object_2d.cpp:666` |
| PHY-30 | `one_way_collision_direction` | one-way em qualquer direção | campo do colisor | P1 | `collision_shape_2d.cpp:320` |
| PHY-31 | `custom_integrator` e `_integrate_forces` | desliga gravidade/damping do servidor | hook | P1 | `rigid_body_2d.cpp:767` |
| PHY-32 | Modo `RIGID_LINEAR` | rigid sem rotação (`lock_rotation`) | modo do corpo | P1 | `physics_server_2d_enums.h:92` |
| PHY-33 | Regra de máscara assimétrica e combinação de material | `A` só é empurrado se `A.mask ∋ B.layer`; atrito `abs(min)`, quique soma | regras do par | P1 | `godot_body_pair_2d.cpp:243-260` |
| PHY-34 | Esqueleto do passo | integrate forces → broadphase → setup de constraints (narrowphase) → pre-solve → solve ×16 → integrate velocities → sono | `PhysicsStep` | P1 | `godot_step_2d.cpp:130-299` |
| PHY-35 | Sono por ilha | `time_before_sleep`, limiares, ilhas | `Island` | P1 | `godot_step_2d.cpp:106-128` |
| PHY-36 | Fronteira `PhysicsBackend` | handles/RIDs com backend trocável | protocolo | P1 | `physics_server_2d.h` |
| PHY-37 | `Shape2D.custom_solver_bias` | ajusta a correção de penetração | campo | P3 | `shape_2d.cpp:110` |
| PHY-38 | `PhysicalBone2D` | corpo ligado a osso 2D | — | P3 | `physical_bone_2d.cpp` |
| NAV-06 | Servidor de navegação (mapa, região, agente) | sincronização por quadro com iteração imutável | `NavMap` | P1 (base) | `nav_map_2d.cpp:374` |
| NAV-07 | `NavigationPathQueryParameters2D/Result2D` | consulta explícita com `metadata_flags`, regiões incluídas/excluídas | `NavQuery` | P2 | `navigation_path_query_*_2d.h` |
| NAV-08 | Bake automático | Clipper2 + polypartition a partir de tilemap/colisão | `NavBake` | P3 | `nav_mesh_generator_2d.cpp` |
| NAV-09 | `PolygonPathFinder` | caminho sobre polígono arbitrário | — | P3 | `PolygonPathFinder.xml` |
| INP-16 | Acúmulo e flush de eventos | `use_accumulated_input`, `agile_input_event_flushing` | buffer de eventos por passo | P1 | `input.cpp:1624-1700` |
| INP-17 | `release_pressed_events` | solta teclas/botões ao perder foco/abrir menu | no `ForgeView` | MVP | `input.cpp:1705` |
| INP-18 | `ignore_joypad_on_unfocused_application` | ignora controle em segundo plano | flag | MVP | `Input.xml` |
| INP-19 | `InputEventMIDI` | CoreMIDI | — | P3 | `InputEventMIDI.xml` |
| INP-20 | Trackpad macOS | `magnify`, `pan` com fases, swipe→botões X1/X2 | gestos | P1 | `godot_content_view.mm:606` |
| INP-21 | Caneta / tablet | pressão, inclinação, `pen_inverted` | eventos | P2 | `godot_content_view.mm:539` |
| INP-22 | Sensores e touchpad do controle | gyro/accel por gamepad, calibração, touchpad, LED | `GCDeviceMotion/Light` | P2 | `input.cpp:1169-1390` |
| INP-23 | Teclado virtual do iOS | `virtual_keyboard_show/hide/get_height` | `UIKeyInput` | P1 | `godot_keyboard_input_view.mm` |
| INP-24 | `key_label`, `location`, layouts de teclado | independência de layout | campos de evento | P1 | `DisplayServer.xml` |
| INP-25 | `command_or_control_autoremap` | Cmd no Mac, Ctrl nos outros | flag | MVP | `InputEventWithModifiers` |
| INP-26 | `VirtualJoystick` nativo | modos fixed/dynamic/following | overlay SwiftUI | P1 | `scene/gui/virtual_joystick.cpp` |
| INP-27 | Contrato polling × UI | o polling é atualizado antes do dispatch; a UI não o bloqueia | política explícita | MVP | `input.cpp:883-1130` |
| INP-28 | Ações `ui_*` padrão | `ui_accept`, `ui_cancel`, `ui_up`… sustentam o foco por gamepad | ações padrão | P1 | `input_map.cpp` |
| AUD-13 | `AudioStreamPolyphonic` | N vozes com ID; volume/pitch/bus por voz; base do "tocar e esquecer" | `playOneShot(bus:)` | MVP | `audio_stream_polyphonic.cpp` |
| AUD-14 | `HardLimiter`, `Capture`, `BandLimit` | efeitos ausentes | — | P2 | `servers/audio/effects/` |
| AUD-15 | Metadados `bpm`, `beat_count`, `bar_beats` | necessários à música interativa | importador | P2 | `audio_stream.h:188` |
| AUD-16 | `playback_speed_scale`, latência de saída | slow-mo; compensação para jogos de ritmo | `AudioServer` | P1 | `audio_server.cpp:1033,1516` |
| AUD-17 | Fade-out curto (64 frames) | evita estalo ao parar/pausar | rampa | P1 | `audio_server.cpp:189-230` |
| AUD-18 | `AudioBusLayout` | layout de buses como asset | asset | P1 | `audio_bus_layout.cpp` |
| AUD-19 | Dispositivos de áudio | listar/trocar saída e entrada | `AVAudioEngine` | P2 | `AudioServer.xml` |
| AUD-20 | Modelo de voz | `AVAudioPlayerNode` por voz × `AVAudioSourceNode` com mixer próprio (decisão S9) | ADR | MVP | — |
| AUD-21 | Texto para fala | `AVSpeechSynthesizer` | — | P3 | `DisplayServer` |
| ANI-15 | Easing por chave (`Math.ease`) | expoente único, segundo sistema de easing | `KeyEasing` | P1 | `animation.cpp:2763` |
| ANI-16 | Interpolação Makima | sem overshoot | modo | P2 | `animation.h` |
| ANI-17 | Captura / auto-capture | crossfade a partir do valor **atual** | `capture` | P2 | `animation_mixer.cpp:2355` |
| ANI-18 | `callback_mode_discrete` | DOMINANT / RECESSIVE / FORCE_CONTINUOUS | modo | P2 | `animation_mixer.h` |
| ANI-19 | Markers e `play_section` | tocar trecho nomeado | markers | P2 | `animation.h` |
| ANI-20 | `AnimationLibrary` | dicionário nome→animação, chave `lib/anim` | biblioteca | P1 | `animation_library.cpp` |
| ANI-21 | `SubtweenTweener`, `AwaitTweener` | compor tweens; esperar evento | tweeners | P1 | `tween.h` |
| ANI-22 | `PropertyTweener.set_custom_interpolator` | substitui o easing | closure | P2 | `tween.h` |
| ANI-23 | Blend por soma de deltas, `deterministic` | valor = RESET + Σ peso·(v−RESET), normalizado por trilha | mixer | P1 | `animation_mixer.cpp:1281` |
| ANI-24 | Protocolo de álgebra de valores | `add/subtract/blend/interpolate` compartilhado por Tween e Animation | `BlendableValue` | MVP | `Animation::add_variant…` |
| ANI-25 | Separar `AnimationMixer` de `AnimationPlayer` | o mixer é a base também do AnimationTree | dois sistemas | P1 | `animation_mixer.cpp` |
| ANI-26 | `Gradient.interpolation_color_space` | SRGB / LINEAR_SRGB / OKLAB | campo | P2 | `gradient.cpp` |
| ANI-27 | `Curve2D.tessellate_even_length`, `sample_baked_with_rotation` | pontos uniformes; posição+ângulo | API | P1 | `curve.cpp` |
| TIL-20 | Formato serializado da camada | 12 bytes/célula com `int16`; no Forge, ids de 32 bits e diff legível | `.forge.json` | MVP | `tile_map_layer.cpp:3207` |
| TIL-21 | Tiles multi-célula (`size_in_atlas`), `texture_offset` | árvores, sprites grandes | `TileSet` | MVP | `tile_set.h` |
| TIL-22 | Padding da textura do atlas | evita sangria de borda | `use_texture_padding` | MVP | `tile_set.h` |
| TIL-23 | Bits de transformação da célula | flip/transpose dentro do `alternative_tile` | bits | MVP | `tile_set.h:TransformBits` |
| TIL-24 | Fusão/decomposição de polígonos de colisão | Clipper por quadrante | `Geometry2D` | P1 | `tile_map_layer.cpp:929` |
| TIL-25 | Proxies de tile | redireciona ids antigos ao reorganizar atlas | proxy | P2 | `tile_set.h` |
| TIL-26 | `get_cell_tile_data` com dados customizados | o uso mais comum em jogos | consulta | MVP | `TileMapLayer.xml` |
| TIL-27 | Modo "Pattern" de terreno | pintar um padrão específico | API | P1 | `tile_map_layer.cpp:2595` |
| TIL-28 | RNG com semente na escolha de tile | o Godot usa `Math::random` | `Random` | P1 | `tile_set.cpp:1434` |
| TIL-29 | `get_coords_for_body_rid` | mapeia corpo colidido → célula | consulta | P1 | `tile_map_layer.cpp` |
| RES-12 | `MissingResource` | classe desconhecida preserva propriedades | `Missing*` | P1 | `missing_resource.cpp` |
| RES-13 | Arquivo `.uid` lateral e UID duplicado | UID para arquivos sem cabeçalho | sidecar | P1 | `resource_loader.cpp:123` |
| RES-14 | IDs locais de sub-recursos persistidos | salvar de novo não gera diff | ids locais | P1 | `resource_format_text.cpp:1925` |
| RES-15 | Omissão de valores padrão | diff mínimo e compatibilidade | ADR 9 | P1 | `resource_format_text.cpp:2105` |
| RES-16 | Normalização numérica | `-0`→`0`; float32 como float32; ida e volta exata | ADR 9 | P1 | `variant_parser.cpp:1853` |
| RES-17 | Carregador em threads com dependências | `ext_resource` no topo, cargas em paralelo | `AssetStore` | P1 | `resource_format_text.cpp:505` |
| RES-18 | Formato binário no export | runtime não parseia texto | `forge pack` | P2 | `resource_format_binary.cpp` |
| RES-19 | Grupo de importação (`group_file`) | vários fontes num só destino (atlas) | importador | P1 | `resource_importer.cpp` |
| RES-20 | `importer_version` e `valid=false` | forçar reimportação | sidecar | P1 | `editor_file_system.cpp:646` |
| RES-21 | Escrita atômica | arquivo temporário + rename | `SaveStore` | P1 | `file_access_unix.cpp:118` |
| RES-22 | Pacotes de recursos (PCK) | DLC/mods | — | P3 | `pck_packer.cpp` |
| RES-23 | `override.cfg` e overrides por feature | `setting.ios=…` | config | P2 | `project_settings.cpp:317` |
| RES-24 | `config_version` do projeto | migração | config | P1 | `project_settings.h:164` |
| TXT-09 | `TextLine` / `TextParagraph` | layout reutilizável (medir, quebrar, hit-test) | layout | P1 | `text_line.cpp` |
| TXT-10 | Medição de texto | `get_string_size`, `get_wordwrap_string_size`, ascent/descent | API | P1 | `font.cpp` |
| TXT-11 | Oversampling de fonte | fator vem do viewport (não do zoom da câmera) | política | P1 | `text_server_adv.cpp:4254` |
| TXT-12 | Contorno e sombra de texto | `FT_Stroker`; sombra = segundo desenho | rasterização | P1 | `text_server_adv.cpp:1517` |
| TXT-13 | Glifos coloridos (emoji) | ignoram a cor do texto por padrão | `modulate_color_glyphs` | P1 | `text_server_adv.cpp:4319` |
| TXT-14 | Cache LRU de layout em `draw_string` | sem ele re-shapeia todo quadro | cache | P1 | `font.h:48` |
| TXT-15 | ImageFont / BMFont | fonte bitmap | importador | P1 | `resource_importer_imagefont.cpp` |
| I18N-07 | Extração de strings de cenas | POT a partir de cenas | extrator | P1 | `editor_translation_parser.cpp` |
| I18N-08 | `auto_translate_mode` | tradução automática herdável | flag | P1 | `node.h:131` |
| EDT-31 | Jogo embutido no editor | processo separado embutido; editar o jogo em execução | `GameView` | P1 | `game_view_plugin.cpp` |
| EDT-32 | `CanvasItemManipulator` compartilhado | a lógica de manipulação independe do modelo | callbacks de transform | P1 | `canvas_item_manipulator.cpp` |
| EDT-33 | Protocolo `_edit_*` por tipo | `_edit_get_state/_set_state/_set_rect/_use_pivot` | `EditableComponent` | P1 | `canvas_item.h:248-280` |
| EDT-34 | Protocolo de live edit por operação | `live_node_prop`, `live_create_node`, `live_reparent_node`… | mensagens versionadas | P1 | `scene_debugger.cpp` |
| EDT-35 | Undo/redo como fonte do live edit | `set_property_notify_callback` retransmite toda operação | `EditCommand` | P1 | `editor_debugger_node.cpp:257` |
| EDT-36 | Avisos de configuração | `get_configuration_warnings()` | triângulo na árvore | P1 | `node.h:798` |
| EDT-37 | `MultiNodeEdit` | edição de N objetos de uma vez | fan-out | P1 | `multi_node_edit.cpp` |
| EDT-38 | `usage` e `hint` por propriedade | persistir × mostrar × só leitura | registro | P1 | `core/object/property_info.h` |
| EDT-39 | Editor de TileSet | atlas, polígonos por tile, terrenos, dados customizados | Fase 6 | P1 | `modules/tilemap/editor` |
| EDT-40 | Esquema de componentes do usuário para o editor | o editor é outro app e não conhece os tipos do jogo | `forge export-schema` + schema host | MVP | — (específico do Forge) |
| PLT-19 | Manter a tela ligada | `screen_set_keep_on` | `isIdleTimerDisabled` | P1 | `DisplayServer.xml` |
| PLT-20 | Tema escuro, reduzir movimento/contraste | preferências do sistema | traits | P1 | `DisplayServer.xml` |
| PLT-21 | Dois modos de fullscreen no macOS | Space nativo × exclusivo | `NSWindow` | P1 | `display_server_macos.mm:2296` |
| PLT-22 | HDR/EDR dinâmico | headroom muda com o brilho | `CAMetalLayer` | P3 | `godot_view_apple_embedded.mm:256` |
| PLT-23 | Resize ao vivo e escala Retina | renderizar durante o resize; escala por janela (o Godot usa a maior entre as telas) | `ForgeView` | MVP | `godot_content_view.mm:61` |
| PLT-24 | Ciclo de vida da view | perder foco invalida o display link, para o áudio e solta teclas | `ForgeView` | MVP | `os_apple_embedded.mm:795` |

---

## Resumo quantitativo

308 itens originais + 137 adicionados pela revisão = **445** itens.

| Prioridade | Originais | Adicionados |
|---|---|---|
| MVP | 69 | 23 |
| P1 | 143 | 75 |
| P2 | 56 | 27 |
| P3 | 25 | 12 |
| APPLE | 14 | 0 |
| FORA | 1 | 0 |

Errata: 175 linhas de correção cobrindo 175 IDs. O status de cada ID (feito, em andamento, a fazer) é acompanhado no `ROADMAP_POS_MVP.md`.
