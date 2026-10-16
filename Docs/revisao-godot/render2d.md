# Revisão técnica: renderização 2D, câmera/viewport, luz 2D, shaders/materiais

Godot conferido: 4.8-dev (master, commit c016f22009, `version.py` = 4.8.0 dev). Forge: Docs/GODOT_PARITY.md, ROADMAP_POS_MVP.md, PLANO.md.
Legenda: **[V]** = verificado lendo o código/doc do Godot; **[I]** = inferência minha (sem prova direta no código).
Caminhos do Godot abaixo são relativos a `/Users/luan/Documents/GitHub/godot`.

---

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**SHD-01 (erro)** Lista `MODULATE` como variável embutida do `canvas_item`. **[V]** Não existe em `canvas_item` no Godot 4: a lista em `servers/rendering/shader_types.cpp` (bloco `SHADER_CANVAS_ITEM`) tem VERTEX, UV, COLOR, POINT_SIZE, MODEL_MATRIX, CANVAS_MATRIX, SCREEN_MATRIX, INSTANCE_CUSTOM, INSTANCE_ID, VERTEX_ID, AT_LIGHT_PASS, TEXTURE_PIXEL_SIZE (vertex); SHADOW_VERTEX, LIGHT_VERTEX, FRAGCOORD, NORMAL, NORMAL_MAP, NORMAL_MAP_DEPTH, TEXTURE, NORMAL_TEXTURE, SPECULAR_SHININESS(_TEXTURE), SCREEN_UV, REGION_RECT, SCREEN_PIXEL_SIZE, POINT_COORD (fragment); LIGHT_COLOR/POSITION/DIRECTION/ENERGY/IS_DIRECTIONAL, LIGHT, SHADOW_MODULATE (light). `MODULATE` só existe em `SHADER_TEXTURE_BLIT` (linha ~538), que é do `BlitMaterial`/`DrawableTexture2D`. Faltam no catálogo: `REGION_RECT`, `NORMAL_MAP(_DEPTH)`, `POINT_COORD`, `MODEL_MATRIX/CANVAS_MATRIX/SCREEN_MATRIX`, `INSTANCE_CUSTOM`, `AT_LIGHT_PASS`, e as funções `texture_sdf`, `texture_sdf_normal`, `sdf_to_screen_uv`, `screen_uv_to_sdf`.

**SHD-01 (impreciso)** "`render_mode (blend_*, …)`": os valores reais são `blend_mix/add/sub/mul/premul_alpha/disabled`, `unshaded`, `light_only`, `skip_vertex_transform`, `world_vertex_coords` **[V]** (`shader_types.cpp`). A tela não é embutida: exige `uniform sampler2D x : hint_screen_texture` **[V]** (`shader_language.cpp` TK_HINT_SCREEN_TEXTURE).

**SHD-02 (impreciso)** "uniform por instância, uniform global" está certo, mas o canvas suporta via `instance_uniforms_ofs` no `InstanceData` **[V]** (`renderer_canvas_render_rd.h`), API `CanvasItem.set_instance_shader_parameter` **[V]** (CanvasItem.xml). Falta citar `group_uniforms`, `hint_default_white/black/transparent` (ver `shader_language.cpp`, inferência de lista completa: [I]).

**SHD-03/06 (impreciso, importante)** A "textura da tela" NÃO é "o que foi desenhado até agora" por item. No RD, a cópia é feita uma vez e reutilizada: "After a backbuffer copy, screen texture makes no further copies" **[V]** (`renderer_rd/renderer_canvas_render_rd.cpp`, `canvas_render_items`, flag `material_screen_texture_cached`). A cópia acontece na primeira item/material que usa a tela ou num `BackBufferCopy`, e força terminar o draw list e abrir outro. O catálogo descreve como "quad de tela inteira com hint_screen_texture" (SHD-06): no Godot esse é um padrão de uso, não uma passada de pós-processo real; não há cadeia de passes 2D nativa.

**SHD-05 (impreciso)** CanvasItemMaterial: `blend_mode` tem 6 valores (MIX, ADD, SUB, MUL, PREMULT_ALPHA, DISABLED) **[V]** (`scene/resources/canvas_item_material.h`); `light_mode` NORMAL/UNSHADED/LIGHT_ONLY; e os campos de animação de partículas são `particles_animation`, `particles_anim_h_frames/v_frames/loop` **[V]** (CanvasItemMaterial.xml). Isso vale só para partículas, não "por sprite sheet" em geral.

**SPR-05 (ok, com nota)** Lista Mix/Add/Subtract/Multiply/Premultiplied/Disabled: confere com `CanvasItemMaterial::BlendMode` **[V]**. Mas a conversão para estado de blend é feita no pipeline (`blend_mode_to_blend_attachment`), ou seja, blend mode é parte da **chave do pipeline**, não de um uniforme **[V]** (`CanvasShaderData::_create_pipeline`).

**SPR-02 (impreciso)** SpriteFrames tem `loop_mode` de 3 valores: `LOOP_NONE/LINEAR/PINGPONG` **[V]** (`scene/resources/sprite_frames.h`); o catálogo só diz "loop". Métodos reais de AnimatedSprite2D: `play`, `play_backwards`, `pause`, `stop`, `set_frame_and_progress`, `get_playing_speed`; sinais: `animation_changed`, `animation_finished`, `animation_looped`, `frame_changed`, `sprite_frames_changed` **[V]** (AnimatedSprite2D.xml). O catálogo omite `animation_changed`, `sprite_frames_changed`, `centered/offset/flip_*`.

**SPR-03 (impreciso)** AtlasTexture tem `atlas`, `region`, `margin`, `filter_clip` **[V]**; o catálogo não cita `margin` nem `filter_clip`. "Fatiamento de sprite sheet em grade" e "empacotamento automático" são editor/importador (`ResourceImporterTextureAtlas`), não runtime **[V]** (doc/classes/ResourceImporterTextureAtlas.xml existe).

**SPR-04 (impreciso)** Rasterização SVG em escala em runtime é `DPITexture` (novo, experimental) **[V]** (DPITexture.xml); também há `StreamedTexture2D` (streaming de mipmaps) e `PortableCompressedTexture2D`, nenhum no catálogo.

**SPR-07 Line2D (incompleto)** Propriedades reais: `points, width, width_curve, default_color, gradient, texture, texture_mode, joint_mode, begin_cap_mode, end_cap_mode, sharp_limit, round_precision, antialiased, closed` **[V]** (Line2D.xml). Faltam `closed` e `default_color`. `texture_mode` tem NONE/TILE/STRETCH; joint SHARP/BEVEL/ROUND; cap NONE/BOX/ROUND. **[V]** `line_builder.cpp` tem 598 linhas; a geometria sai como triângulos (polígono) e **não entra no batch de quads** (ver seção 3).

**SPR-08 Polygon2D (impreciso)** `invert` na verdade é `invert_enabled` + `invert_border`; faltam `antialiased`, `color`, `vertex_colors`, `offset`, `texture_offset/scale/rotation`, `skeleton` **[V]** (Polygon2D.xml). Triangulação é `Geometry2D::triangulate_polygon` (`polygon_2d.cpp:326,345`) **[V]**: depende de F10.02 (ver seção 4).

**SPR-09 Parallax2D (ok, com nota)** Propriedades: `scroll_scale, scroll_offset, screen_offset, repeat_size, repeat_times, autoscroll, limit_begin/end, ignore_camera_scroll, follow_viewport` **[V]**. O catálogo chama "limites" sem dizer que são `limit_begin/limit_end` em coordenadas de tela de câmera, e omite `screen_offset`/`follow_viewport`. A repetição é feita **no renderer** (`canvas_item_set_repeat_size/times`, `repeat_source`), não clonando nós **[V]** (`renderer_canvas_cull.cpp` em `_cull_canvas_item` e `_render_batch_items`).

**SPR-10** `clear_color` é setting de projeto (`rendering/environment/defaults/default_clear_color`) e `SubViewport.render_target_clear_mode`; no 4.8 a opção de `transparent_bg` está em `Viewport` **[V]** (Viewport.xml).

**SPR-14 (impreciso)** Glow/ajustes no 2D só funcionam quando o canvas é renderizado como fundo do pipeline 3D (`Environment.background_mode = BG_CANVAS`) **[V]** (`renderer_viewport.cpp:356-372,678-732`, `render_empty_scene`; `forward_clustered/render_forward_clustered.cpp:2132`). Não existe passada de glow 2D própria. Também depende de `use_hdr_2d` (Viewport.xml) **[V]**. O catálogo sugere "pós-processamento" genérico; a lição é que o Godot reaproveita o pipeline 3D, o que o Forge não deve copiar.

**XFM-03 (ok, com nota)** Faixa -4096..4096 está correta **[V]** (`rendering_server_enums.h:40-41`). Mas a doc diz: "Nodes sort relative to each other only if they are on the same z_index" (CanvasItem.xml, `y_sort_enabled`) e o z NÃO cruza `CanvasLayer`: cada CanvasLayer é um `Canvas` separado, renderizado em ordem de camada (`renderer_viewport.cpp:690-722`, `canvas_map` por `CanvasKey(layer, sublayer)`) **[V]**.

**XFM-04 (impreciso)** "modo YSort no `Layer`": não existe "Layer" no Godot nesse sentido. `y_sort_enabled` é por item e **ordena apenas os filhos/descendentes do item com a flag**, usando o `y` da posição **relativa ao dono do sort** (`ysort_xform.columns[2].y`), não o Y global **[V]** (`renderer_canvas_cull.cpp:117-127`, `_collect_ysort_children`). Empate de Y desempata pelo índice de DFS (`ysort_index`). `y_sort_origin` é do `TileData`/TileMapLayer (fora desta área) [I].

**XFM-06 (ok, com nota)** modulate herda multiplicando, e um item com `modulate.a < 0.007` **é cortado (nem os filhos são desenhados)** **[V]** (`_cull_canvas_item`, `if (modulate.a < 0.007) return;`). Vale replicar: é uma otimização observável.

**XFM-07 (ERRO)** "`visibility_layer` (câmeras)": `CanvasItem.visibility_layer` é comparado com `Viewport.canvas_cull_mask`, não com câmera **[V]** (CanvasItem.xml `visibility_layer`; `Viewport.xml canvas_cull_mask`; `_cull_canvas_item` `ci->visibility_layer & p_canvas_cull_mask`). `Camera2D` não tem cull mask (Camera2D.xml: nenhuma). Também: a camada **não é herdada** pelos filhos; pai sem a camada esconde o filho (CanvasItem.xml). `light_mask` é outro conceito (máscara de luz).

**XFM-08** `texture_filter` tem 7 valores: PARENT_NODE, NEAREST, LINEAR, NEAREST_WITH_MIPMAPS, LINEAR_WITH_MIPMAPS, e as duas `_ANISOTROPIC`; `texture_repeat` PARENT_NODE/DISABLED/ENABLED/MIRROR **[V]** (CanvasItem.xml). O default do viewport vem de `Viewport.canvas_item_default_texture_filter/repeat`. Na prática ele participa da chave de batch (`TextureState`: filtro+repeat+is_data+linear) **[V]**.

**XFM-09 (incompleto)** `use_parent_material` tem semântica específica: o material do dono se propaga na subárvore até quebrar a cadeia (`material_owner`) **[V]** (`_cull_canvas_item`). `clip_children` tem modos DISABLED/ONLY/AND_DRAW e é implementado com cópia para backbuffer (ver XFM-11) **[V]**. Faltam `show_behind_parent` e `move_to_front` (CanvasItem.xml) **[V]**.

**XFM-10 CanvasLayer (impreciso)** Propriedades: `layer, offset, rotation, scale, transform, visible, follow_viewport_enabled, follow_viewport_scale, custom_viewport` **[V]**. O catálogo diz `follow_viewport` (nome real: `follow_viewport_enabled`) e não cita `transform`/`custom_viewport`. CanvasLayer **não** faz parte do z-sort global (seção 1 XFM-03).

**XFM-11 CanvasGroup (incompleto)** Propriedades: `fit_margin, clear_margin, use_mipmaps` **[V]** (CanvasGroup.xml); falta `use_mipmaps`. Implementação: lê do backbuffer com shader próprio (`default_canvas_group_material`) e usa `canvas_item_set_canvas_group_mode` (`CLIP_ONLY`, `CLIP_AND_DRAW`, `TRANSPARENT`) **[V]** (`renderer_rd/renderer_canvas_render_rd.cpp`, bloco `canvas_group_owner`). Não é "render para textura" separada: é cópia de retângulo do framebuffer atual.

**XFM-12 CanvasModulate (ok, com nota)** É por `Canvas` (ou seja, por CanvasLayer): `canvas_set_modulate(get_canvas(), color)` **[V]** (`scene/2d/canvas_modulate.cpp:38-59`). Só um ativo por canvas (grupo `_canvas_modulate_<canvas_id>`). No shader: `color *= canvas_data.canvas_modulation` aplicado antes do laço de luzes, exceto em `MODE_UNSHADED` e `MODE_LIGHT_ONLY` **[V]** (`shaders/canvas.glsl:716-721`). Ou seja, é "ambiente" só porque o laço de luz soma/mistura depois. Não afeta itens `unshaded`.

**XFM-15** A detecção de "na tela" é efeito colateral do culling do renderer: `visibility_notifier->visible_in_frame = frame_number` em `_attach_canvas_item_for_draw` **[V]**. Portanto `screen_entered/exited` só muda quando o renderer processa aquele canvas.

**XFM-16** Faltam `draw_dashed_line`, `draw_ellipse`, `draw_ellipse_arc` (novos), `draw_lcd_texture_rect_region`, `draw_msdf_texture_rect_region`, `draw_style_box`, `draw_animation_slice`, `draw_set_transform_matrix`, `draw_multiline_colors`, `draw_polyline_colors` **[V]** (lista extraída de CanvasItem.xml). Além disso, `_draw` do Godot é modo **retido** (lista de comandos cacheada por item até `queue_redraw`), não imediato **[V]** (`servers/rendering/renderer_canvas_cull.h`, `Item::commands`).

**XFM-17 (impreciso)** Existem dois ajustes distintos e com semânticas específicas. `snap_2d_transforms_to_pixel`: no cull, arredonda `(pos + 0.5).floor()` separadamente para o `xform` do item e do pai, antes de multiplicar **[V]** (`_cull_canvas_item`). `snap_2d_vertices_to_pixel` é passado ao shader (`use_pixel_snap`). Ambos são propriedades do `Viewport` **[V]**.

**CAM-01 (impreciso)** `anchor_mode` são `ANCHOR_MODE_FIXED_TOP_LEFT` e `ANCHOR_MODE_DRAG_CENTER` (não "fixa no canto/centro" simples) **[V]** (`camera_2d.h`). Falta `custom_viewport`. Vale `enabled`; `make_current()` existe como método.

**CAM-02 limites**: ok; defaults ±10.000.000 [I, não conferi `camera_2d.cpp` por default literal]. A semântica importante: há **dois caminhos** de limite, conforme `limit_smoothed` (limita a posição alvo *antes* do smoothing) ou não (limita o retângulo de tela *depois*) **[V]** (`Camera2D::get_camera_transform`).

**CAM-03 (impreciso)** A suavização é `smoothed = lerp(smoothed, alvo, speed * delta)` sem clamp, ou seja, instável se `speed*delta > 1` e dependente de framerate **[V]** (`camera_2d.cpp` ~linha 211). O próprio código traz um FIXME admitindo bug ("smoothing is not applied only once per frame"). O Forge NÃO deve copiar literalmente; usar `1 - exp(-speed*dt)` e documentar a diferença de comportamento (paridade exata = fórmula do Godot sob flag).

**CAM-04** ok. Nota: o arrasto usa `drag_margin` por lado e `drag_*_offset` (mudança programática recentra) **[V]**.

**CAM-05** `process_callback` só IDLE/PHYSICS **[V]**. Existe também `get_screen_center_position`, `get_target_position`, `force_update_scroll`, `reset_smoothing`, `align`, `get_limit`… **[V]**.

**CAM-06 (ERRO)** "`Camera2D.priority`": **não existe** prioridade em Camera2D **[V]** (`scene/2d/camera_2d.h`, grep `priority` sem resultados; Camera2D.xml não tem). A câmera ativa é uma só por viewport (`viewport->_camera_2d_set`), definida por `enabled`/`make_current()`/`clear_current()` **[V]** (`camera_2d.cpp:550-620`). "Prioridade" é uma funcionalidade de **Phantom Camera**/Cinemachine, não do Godot. Reclassificar como extensão do Forge.

**CAM-08 (ok, com nota)** `content_scale_mode` = DISABLED/CANVAS_ITEMS/VIEWPORT; `aspect` = IGNORE/KEEP/KEEP_WIDTH/KEEP_HEIGHT/EXPAND; `stretch` = FRACTIONAL/INTEGER **[V]** (`scene/main/window.h:72-88`). Faltam `content_scale_size` e `content_scale_factor` (citados em CAM-11). Em CANVAS_ITEMS o Godot compõe `global_canvas_transform` e `oversampling` (fontes/DPITexture re-rasterizam) **[V]** (`window.cpp:1351-1492`), em VIEWPORT renderiza na resolução base e escala o resultado.

**CAM-09** `Camera2D.worldToScreen` não existe em Godot. As APIs são `CanvasItem.get_canvas_transform/get_viewport_transform/get_global_transform_with_canvas/get_screen_transform/get_global_mouse_position/make_canvas_position_local` **[V]** (CanvasItem.xml). A conversão real é `canvas_transform = inverse(xform da câmera)` escrito via `viewport->set_canvas_transform(xform)` **[V]** (`camera_2d.cpp:_update_scroll`).

**CAM-10 SubViewport (impreciso)** Propriedades do SubViewport: `size, size_2d_override(_stretch), render_target_clear_mode, render_target_update_mode, view_count`; `transparent_bg`, `msaa_2d`, `world_2d`, `canvas_cull_mask` são do **Viewport** **[V]**. `update_mode`: DISABLED/ONCE/WHEN_VISIBLE/WHEN_PARENT_VISIBLE/ALWAYS; WHEN_VISIBLE usa "foi usado no quadro anterior" (`render_target_was_used`), ou seja 1 quadro de atraso **[V]** (`renderer_viewport.cpp:820-860`). Dependência entre viewports é resolvida em `_sort_active_viewports` (ordem reversa de desenho) **[V]**.

**CAM-12 (impreciso)** Existem dois mecanismos: MSAA 2D (`Viewport.msaa_2d`) e o flag `antialiased` por desenho (`draw_line`, `draw_polyline`, Line2D, Polygon2D) implementado por *feathering* na geometria (`canvas_item_get_compensated_antialiasing_width`, `renderer_canvas_cull.cpp:724-800`) **[V]**. `screen_space_aa` (FXAA/SMAA) é do pipeline 3D [I; a doc não diz explicitamente "só 3D" para 2D]. Falta `use_debanding`, `use_hdr_2d`.

**LIT-01 PointLight2D (incompleto e com erro de modelo)** Propriedades reais: `enabled, editor_only, color, energy, blend_mode, range_z_min/max, range_layer_min/max, range_item_cull_mask, shadow_enabled, shadow_color, shadow_filter, shadow_filter_smooth, shadow_item_cull_mask` (Light2D) + `texture, texture_scale, offset, height` (PointLight2D) **[V]**. Faltam `shadow_item_cull_mask`, `offset`, `editor_only`. **Crítico:** a luz sem `texture` **não é renderizada** (`if (cl->enabled && cl->texture.is_valid())`, `renderer_viewport.cpp:478-480`) e o alcance é o tamanho da textura × escala **[V]**. Não existe raio analítico. `shadow_filter`: NONE/PCF5/PCF13 **[V]** (`canvas.glsl:505-536`).

**LIT-02 DirectionalLight2D (ERRO)** O catálogo cita `angle`/direção. DirectionalLight2D só tem `height` e `max_distance` **[V]** (DirectionalLight2D.xml). A direção vem da **rotação do nó** (eixo Y do transform: `xform_cache.columns[1]`), como em `renderer_rd/renderer_canvas_render_rd.cpp` e `renderer_viewport.cpp:595` **[V]**. Limite de 8 luzes direcionais (`MAX_2D_DIRECTIONAL_LIGHTS = 8`, `rendering_server_enums.h:46`) **[V]**.

**LIT-03 (impreciso)** `cull_mode` pertence a `OccluderPolygon2D` (`closed, cull_mode, polygon`), não ao `LightOccluder2D` (`occluder, sdf_collision, occluder_light_mask`) **[V]**. Há três `CULL_*` (DISABLED, CLOCKWISE, COUNTER_CLOCKWISE).

**LIT-04 (impreciso)** `CanvasTexture` é um **recurso de textura** (diffuse + normal + specular + `specular_color`, `specular_shininess`, `texture_filter`, `texture_repeat`) que qualquer desenho pode usar, não "por sprite" **[V]** (CanvasTexture.xml). Tratado no `TextureStorage::canvas_texture_get_info`.

**LIT-05** `light()` é função do shader, `unshaded`/`light_only` são `render_mode` **[V]**.

**LIT-06 SDF (impreciso)** O SDF 2D é gerado a partir de `LightOccluder2D` com `sdf_collision=true`; é consumido por colisão de GPUParticles2D e por `texture_sdf()` em shaders; controlado por `Viewport.sdf_oversize/sdf_scale` **[V]** (`renderer_viewport.cpp:425-462`, `canvas_sdf.glsl`, Viewport.xml).

**LIT-07** OK (ver XFM-12).

**SHD-04** `#include`/`#define`/`#if` existem (`servers/rendering/shader_preprocessor.cpp`) e `ShaderInclude`/`.gdshaderinc`/`ShaderIncludeDB` são classes reais **[V]** (doc/classes).

**Contagem (SPR 16, XFM 17, CAM 13, LIT 7, SHD 9)** confere com o "Resumo quantitativo" **[V]** (contei as linhas por prefixo).

---

## 2. ITENS FALTANDO (não estão no catálogo)

| Item | O que faz | Prio sugerida | Fonte Godot |
|---|---|---|---|
| **Ordem de desenho formal** (z bucket + DFS + `show_behind_parent`) | regra total: (camada CanvasLayer, z abs, ordem DFS pré-ordem com filhos `behind` antes) | **MVP** | `servers/rendering/renderer_canvas_cull.cpp` `_cull_canvas_item` |
| `show_behind_parent`, `move_to_front` | filho desenhado antes do pai | P1 | `CanvasItem.xml`, `_cull_canvas_item` |
| `CanvasItem.visibility_layer` + `Viewport.canvas_cull_mask` | máscara de visibilidade por viewport (minimapa sem HUD) | P1 (liga a SubViewport) | `CanvasItem.xml`, `Viewport.xml` |
| Culling por retângulo global + corte por `modulate.a < 0.007` | descarte de itens fora da tela e invisíveis | **MVP** | `renderer_canvas_cull.cpp` `_attach_canvas_item_for_draw` |
| `clip_children` (CLIP_ONLY / CLIP_AND_DRAW) | máscara por alfa dos filhos | P2 | `CanvasItem.xml`, `canvas_group` em `renderer_canvas_render_rd.cpp` |
| `BackBufferCopy` | define a região/modo da cópia da tela para shaders | P1 (necessário p/ SHD-03) | `scene/2d/back_buffer_copy.cpp` (116 linhas) |
| `CanvasGroup.use_mipmaps` | mipmaps do backbuffer para blur | P3 | `CanvasGroup.xml` |
| **Scissor/`clip_contents` do canvas (final_clip_rect)** | recorte retangular por item | P1 | `renderer_canvas_cull.cpp` `ci->clip`, `final_clip_rect` |
| **Repeat (`repeat_size`, `repeat_times`) no renderer** | tiling sem duplicar entidades (base do Parallax2D) | P1 (junto de Parallax) | `renderer_canvas_cull.cpp`, `_render_batch_items` |
| `physics_interpolation` por item | interpolação no cull (xform_prev/curr) | P1 (CORE-07 já existe) | `renderer_canvas_cull.cpp` `_interpolation_data` |
| `BlitMaterial` / `DrawableTexture2D` (novo no 4.8-dev) | blit de texturas numa textura desenhável, shader_type `texture_blit` | P2 (encaixa em SPR-15 e F4.12) | `scene/resources/drawable_texture_2d.cpp` (245 linhas), `doc/classes/BlitMaterial.xml` |
| `AnimatedTexture` | **obsoleto** ("não funciona direito"), não implementar | FORA | `doc/classes/AnimatedTexture.xml` (deprecated) |
| `MeshTexture`, `PlaceholderTexture2D`, `ExternalTexture`, `CameraTexture`, `Texture2DRD` | texturas por malha / placeholder / externas | P3 | `doc/classes/` |
| `BitMap` (`scene/resources/bit_map.cpp`, 730 linhas) | máscara de bits, conversão em polígonos (gera `LightOccluder2D`/`CollisionPolygon2D` a partir de sprite) | P2 | `bit_map.cpp` |
| `GradientTexture2D`, `CurveTexture`, `CurveXYZTexture`, `NoiseTexture2D` | texturas procedurais (`NoiseTexture2D` está em `modules/noise`, 401 linhas; precisa de FastNoiseLite) | P2 (SPR-16 só cita duas) | `scene/resources/gradient_texture.cpp`, `curve_texture.cpp`, `modules/noise/` |
| `ShaderGlobalsOverride` / `global uniform` | parâmetros globais de shader (tempo, vento) | P1 | `doc/classes/ShaderGlobalsOverride.xml` |
| `SetInstanceShaderParameter` | uniform por instância sem quebrar batch | P1 | `CanvasItem.xml`, `instance_uniforms_ofs` |
| `ViewportTexture` + `SubViewportContainer` | textura de viewport | P1 | `ViewportTexture.xml` |
| Oversampling (`Viewport.oversampling`, `CanvasItem.oversampling_with_scale`) | re-rasterização de fontes/SVG no zoom | P2 | `Viewport.xml` |
| `Viewport.use_hdr_2d` | render 2D em HDR linear (necessário p/ glow e, no Apple, EDR/PLT-13) | P2 | `Viewport.xml`, `renderer_canvas_render_rd.cpp` `use_linear_colors` |
| `use_debanding` | dithering para evitar banding | P3 | `Viewport.xml` |
| Pixel snap de vértices (`snap_2d_vertices_to_pixel`) | ver XFM-17 (já tem, detalhar) | P1 | `renderer_canvas_cull.cpp` |
| `LightOccluder2D.sdf_collision` + SDF global | SDF para partículas/shaders (LIT-06 citado, mas sem o pipeline) | P3 | `shaders/canvas_sdf.glsl` (179 linhas) |
| Limites de luz: 256 luzes/render, 16 por item, 8 direcionais | restrições reais do modelo | parte do design de F4.13 | `renderer_canvas_render_rd.h:108-109`, `rendering_server_enums.h:46` |
| `draw_ellipse(_arc)`, `draw_dashed_line`, `draw_lcd/msdf_texture_rect_region`, `draw_style_box` | API de desenho faltante | P2 | `CanvasItem.xml` |
| **9-slice no renderer** (`TYPE_NINEPATCH`, `USE_NINEPATCH` no shader) | NinePatchRect é um comando nativo do canvas, com modos Stretch/Tile/TileFit | P2 (SPR-06 já cita) | `renderer_canvas_render.h:184`, `canvas.glsl:map_ninepatch_axis` |
| `MultiMeshInstance2D` / `MeshInstance2D` | já citados (SPR-11, 12) mas Mesh/MultiMesh são comandos nativos sem batching | P3 | `scene/2d/*_instance_2d.cpp` |
| `Skeleton2D`+`Bone2D`+`Polygon2D.skeleton` e `SkeletonModification2D*` (CCDIK, FABRIK, TwoBoneIK, Jiggle, LookAt, PhysicalBones) | ~3.5k linhas em `scene/resources/2d/skeleton/`; `skeleton_2d.cpp` 846 linhas | P3 | ver caminhos |
| `CanvasTexture` com `texture_filter/repeat` próprios | override por textura | P2 | `CanvasTexture.xml` |
| `Light2D.editor_only`, `PointLight2D.offset`, `shadow_item_cull_mask` | ver LIT-01 | P2 | Light2D.xml |
| **Debug**: `Viewport.debug_draw`, `set_debug_redraw` (mostra regiões redesenhadas), estatísticas (`RenderInfo`) | ferramentas de depuração do renderer | P2 | `renderer_canvas_render_rd.cpp:set_debug_redraw`, `Viewport.xml` |

---

## 3. LIÇÕES DE ARQUITETURA

### 3.1 Pipeline real do canvas no Godot (verificado)
1. **Modelo retido.** `CanvasItem` escreve uma lista encadeada de **comandos** (`RECT`, `NINEPATCH`, `POLYGON`, `PRIMITIVE`, `MESH`, `MULTIMESH`, `PARTICLES`, `TRANSFORM`, `CLIP_IGNORE`, `ANIMATION_SLICE`; `renderer_canvas_render.h:183-192`) no `Item`. O comando só é regravado em `queue_redraw` **[V]**.
2. **Cull/ordenação** (`RendererCanvasCull::_render_canvas_item_tree`, `renderer_canvas_cull.cpp:71`): percorre a árvore em DFS, calcula `final_xform`, `modulate`, `z` absoluto, retângulo global; descarta o que não interseciona a tela; e anexa o item a **uma de 8193 listas por z** (`z_list[z - Z_MIN]`, `memset` a cada quadro). Depois concatena as listas em ordem de z: é um **counting sort** O(N + 8193), estável, sem comparação **[V]** (`z_range` em `renderer_canvas_cull.h:216`).
3. **Y-sort** não ordena globalmente: ao achar um item com `sort_y`, "achata" seus descendentes (incluindo os com `sort_y`) num array (`_collect_ysort_children`), ordena por `ysort_xform.y` (empate por DFS) e só então chama o cull de cada um com `p_is_already_y_sorted=true`. O z absoluto de cada filho é calculado na coleta (`ysort_parent_abs_z_index`) e por isso y-sort só compara itens do mesmo z **[V]**.
4. **Camadas**: cada `CanvasLayer` é um `Canvas` próprio; o viewport ordena por `CanvasKey(layer, sublayer)` e chama `render_canvas` uma vez por camada, com sua própria transformada e listas de luz filtradas por `layer_min/max` **[V]** (`renderer_viewport.cpp:690-722`).
5. **Lista plana → batches** (`RendererCanvasRenderRD::_render_batch_items`, `renderer_canvas_render_rd.cpp:2187`): percorre a lista z-ordenada e **só junta itens consecutivos**. Quebra de batch ao mudar: clip (scissor), material, `use_lighting`, tipo de comando, blend LCD/modulate, MSDF, LCD, **textura/filtro/repeat** (`TextureState`), buffer cheio (`max_instances_per_buffer = 16384`). Nunca reordena por textura **[V]** (`_record_item_commands`, `_new_batch`, `_add_to_batch`).
6. **Dados por instância**: `InstanceData` fixo de **128 bytes** (`static_assert`): `world[6]` (mat2x3), `modulation`, `dst_rect`, `src_rect`, `ninepatch_margins`, `flags`, `instance_uniforms_ofs`, `lights[4]` (16 índices de luz de 8 bits empacotados). Os quads **não usam vertex buffer**: o vertex shader reconstrói os 4 cantos a partir de `dst_rect`/`src_rect` (variante `SHADER_VARIANT_QUAD`); uma instância = um sprite; um `draw(instance_count)` por batch **[V]** (`renderer_canvas_render_rd.h:355-385`, `shaders/canvas.glsl`). O buffer é UMA (Unified Memory, escrita direta `map_raw_for_upload`), com "intermediary_instance_data" para evitar ler memória write-combined **[V]**.
7. **Polígonos, meshes, multimeshes e partículas NÃO entram em batch**: "Polygon's can't be batched, so always create a new batch", "Mesh's can't be batched" **[V]** (`renderer_canvas_render_rd.cpp:2613-2625,2742-2748`). Isso inclui **Line2D e Polygon2D** (desenhados via `canvas_item_add_triangle_array`/polygon). Só `RECT`, `NINEPATCH` e `PRIMITIVE` (triângulos/linhas de `draw_line` e afins, com até 4 pontos) são instanciados **[V]** (`_add_to_batch` DEV_ASSERT).
8. **Textura**: UM uniform set de textura por batch (não bindless, não array de texturas). Atlas é responsabilidade do usuário/importador. Cache LRU de uniform sets por `(textura, filtro, repeat)` **[V]** (`rid_set_to_uniform_set`, `canvas_texture_to_uniform_set`).
9. **Shaders do usuário**: Godot Shading Language → `ShaderCompiler` (`shader_compiler.cpp`, 1702 linhas) gera GLSL que é injetado nos ganchos `#CODE : VERTEX/FRAGMENT/LIGHT` do template `canvas.glsl` (860 linhas) → SPIR-V → (Metal) MSL via SPIRV-Cross (`drivers/metal/rendering_shader_container_metal.cpp`, usa `CompilerMSL` e `xcrun metal`) **[V]**. Cada shader tem 6 variantes (`QUAD, NINEPATCH, PRIMITIVE, PRIMITIVE_POINTS, ATTRIBUTES, ATTRIBUTES_POINTS`) **[V]** e pipelines por chave `(variante, framebuffer, vertex format, primitive, specialization, lcd_blend)`, com **ubershader + specialization constants** para evitar stutter de compilação (`_get_pipeline_specialization_or_ubershader`, `pipeline_hash_map`) **[V]**.
10. **Materiais/uniformes**: `CanvasShaderData::set_code` gera `ubo_size`, `ubo_offsets`, `texture_uniforms`; `CanvasMaterialData::update_parameters` preenche UBO std140 + texturas; um uniform set por material ligado em `MATERIAL_UNIFORM_SET` (duas versões: sRGB e HDR/linear) **[V]**. Muda material → novo batch.
11. **Luz 2D é forward por fragmento**, sem passe de luz: cada item recebe até 16 luzes (`MAX_LIGHTS_PER_ITEM=16`, embutidas em `InstanceData.lights`), selecionadas no CPU por `light_mask & item_mask`, faixa de z (`z_min/z_max`) e interseção de retângulos (`global_rect_cache.intersects(light->rect_cache)`); máximo 256 luzes por render **[V]** (`_record_item_commands`). O fragment shader faz `for (i < light_count)`: amostra a textura da luz (num atlas de "decals") com `tex_uv` em espaço local da luz, aplica normal/specular (Blinn) se o item tem normal map, aplica sombra e mistura (ADD/SUB/MIX) **[V]** (`canvas.glsl:725-855`). Diretoriais: até 8 no buffer de luz. `use_lighting` entra na chave do batch.
12. **Sombra 2D**: por luz com sombra, renderiza os oclusores numa **textura de sombra de 2048 × (256·2)**, uma linha de 2 pixels por luz, em **4 quadrantes** (4 passes de draw por luz, um draw por oclusor dentro de cada quadrante): mapa de profundidade "polar"/1D **[V]** (`light_update_shadow`, linhas 1028-1131; comentário no código: "The slowest part about this whole function is that we have to draw the occluders one by one, 4 times"). O shader amostra com NEAREST/PCF5/PCF13 **[V]**. Direcionais têm caminho próprio (`light_update_directional_shadow`, `renderer_viewport.cpp:591-672`) com recorte do polígono de corte. SDF (opcional): `render_sdf` desenha os oclusores triangulados num SDF e `canvas_sdf.glsl` faz jump-flood **[V]**. Total do subsistema de luz: ≈ 514 (`light_2d.cpp`) + 317 (`light_occluder_2d.cpp`) + ~550 (`renderer_canvas_render_rd.cpp:933-1483`) + ~130 (`canvas_occlusion.glsl`) + 179 (`canvas_sdf.glsl`) + ~260 (`renderer_viewport.cpp:419-680`) + ~300 de laço de luz em `canvas.glsl` ≈ **2.2 mil linhas** [cálculo meu].
13. **Câmera**: `Camera2D::get_camera_transform` (`camera_2d.cpp:120-270`) calcula: (a) ancora (drag center/top-left) → (b) **drag** com margens em fração da meia tela × zoom → (c) limite+smoothing opcional (`limit_smoothed`) → (d) smoothing posicional por `lerp` com `speed*delta` → (e) rotação com `lerp_angle` → (f) limite do retângulo final → (g) `offset`; resultado = `inverse(xform)`, atribuído ao `viewport->set_canvas_transform`. É mutável por chamada (estado `camera_pos`, `smoothed_camera_pos`, `camera_angle`), com comentário FIXME que diz que pode ser chamado várias vezes/quadro **[V]**.
14. **Transformada final**: `canvas_transform` (câmera) × `global_canvas_transform` (stretch/oversampling, `window.cpp`) × `CanvasLayer.transform` (com `follow_viewport`) **[V]** (`renderer_viewport.cpp:_canvas_get_transform`, [I] no nome, [V] no uso em 700). O cull trabalha em espaço de tela (`global_rect` é somado a `clip_rect.position`), e normais/luzes são convertidos para "canvas coordinates" para evitar perda de precisão **[V]** (comentário em `canvas_render_items`).
15. **Parallax2D** é um `Node2D` que se reposiciona a cada `_camera_moved` (chamado via `call_group` da Camera2D); a repetição usa `repeat_size/times` do renderer **[V]** (`parallax_2d.cpp:40-130`, `camera_2d.cpp:_update_scroll`).
16. **Metal no Godot**: driver RenderingDevice (API Vulkan-like) traduzido para Metal: `drivers/metal/` tem **14.133 linhas** (cpp+h), padrão em macOS/iOS/visionOS (`main/main.cpp:2378-2380`: `driver.macos/ios/visionos = metal`), usa metal-cpp (`NS::SharedPtr<MTL::...>`), Metal 3 explícito (`metal3_objects.*`, `rendering_device_driver_metal3.*`), argument buffers (tier 1/2), heaps, SPIRV-Cross para MSL, e o README lista "placement heaps, hazard tracking, MetalFX" como trabalho futuro **[V]**. Há `renderer_rd/effects/metal_fx.cpp` (216 linhas). Tradução = camada de abstração grande, que o Forge não precisa.

### 3.2 O que o Forge deve ADOTAR
- **Chave de ordenação única e explícita**: `(camadaCanvas, zAbsoluto, ordemDFS)`. Como o Forge não tem árvore de nós, é preciso um `SiblingIndex` (ou `DrawOrder`) determinístico e serializado em `.forge.json`; ordem de entidade/criação do ECS não é estável. **Sem isso a paridade de z/y-sort fica irreproduzível** (PLANO 3.5 só diz "ordenação por z e textura").
- **Counting sort por z** (8193 buckets) em vez de sort por comparação, e y-sort apenas por subárvore com `ysort_index` como desempate estável.
- **Batch = corrida de itens consecutivos com o mesmo estado** (material, textura, filtro/repeat, clip, lighting). Manter comandos de desenho como **dados** (enum/struct): `Quad`, `NineSlice`, `Primitive`, `Mesh`, `Transform`, `ClipIgnore`.
- **Instância de 128 bytes** sem vertex buffer para quads: `MTLBuffer` compartilhado (UMA do Apple Silicon), `drawPrimitives(instanceCount:)`, com triple buffering. Isso é diretamente portável e ideal em Metal.
- **Dois tipos de chave de pipeline** (variante × blend × formato de framebuffer × lighting) e **pré-aquecimento/ubershader** para evitar stutter: no Metal equivalente a `MTLFunctionConstantValues` + compilação assíncrona (`makeRenderPipelineState(descriptor:completionHandler:)`) e `MTLBinaryArchive`. [I: adaptação ao Metal, o Godot usa specialization constants do Vulkan].
- **Luz 2D como loop por fragmento com lista por item** (até N luzes, N=16) e textura de luz; é muito mais simples que um passe de acumulação e combina com instancing. Shadow map polar 1D em atlas.
- **Culling** por retângulo global no mesmo passe da ordenação; **corte de alfa 0.007**.
- **Repeat no renderer** (Parallax, fundos repetidos) em vez de duplicar entidades.
- **Depender de uma camada de "canvas" por `RenderLayer`** com z próprio (o que o PLANO chama de `RenderLayer`).
- **Dependência entre viewports** por ordenação reversa (SubViewport) e `update_mode`.

### 3.3 O que o Forge deve EVITAR
- **Ordenar por textura** (PLANO 3.5): o Godot nunca reordena por textura, pois alfa com sobreposição depende da ordem. Se o Forge quiser otimizar, só pode trocar ordem entre itens que não se sobrepõem (custoso); recomendo: NÃO ordenar por textura, usar atlas (3.4) e aceitar quebras de batch.
- **Copiar o smoothing de câmera** (lerp com `speed*delta`, bug conhecido). Oferecer paridade opcional e comportamento estável por padrão.
- **Copiar a dupla via de estado da câmera** (mutação dentro de um getter). Usar um sistema que roda uma vez por quadro.
- **Pipeline 3D para glow 2D** (`BG_CANVAS` + `render_empty_scene`).
- **GLSL→SPIR-V→MSL**: o Forge já decidiu por MSL direto (3.10); a lição é que precisa de um **prelúdio MSL com built-ins** (`UV`, `COLOR`, `TEXTURE`, `TEXTURE_PIXEL_SIZE`, `SCREEN_UV`, `TIME`…) e **pontos de gancho** (vertex/fragment/light) para que o shader do usuário seja um trecho, não um programa completo. Sem isso, "Material com função Metal própria" (PLANO 3.10) vira um sistema diferente do Godot (o usuário teria que reescrever todo o pipeline de sprites). [I: a sugestão é minha; o Godot usa template + `#CODE`].
- **Comandos não-batcháveis para tudo que não é quad**: para `Line`/`Polygon`, aceitar (igual ao Godot) mas documentar o custo; 10 mil `Line` = 10 mil draws. Vale prever um "batch de malhas" (vértices em buffer compartilhado) no Forge, pois o Metal comporta bem (o Godot não faz).

### 3.4 Ordem de implementação do renderer no PLANO.md (3.0–3.14) à luz do Godot
Ordem atual: 3.0 Math → 3.1 Transform → 3.2 núcleo renderer → 3.3 loop/ForgeView → 3.4 texturas/atlas → 3.5 sprite em batch → 3.6 câmera/camadas → 3.7 cena → 3.8 tilemap → 3.9 texto → **3.10 materiais/shaders** → 3.11 input → 3.12 áudio → 3.13 SwiftUI → 3.14 desempenho.

Problemas/observações, com a evidência do Godot:
1. **Material/shader base antes do batch (mover 3.10 para antes de 3.5, pelo menos o "material padrão" e o modelo de pipeline-key).** No Godot a chave do batch e a chave do pipeline dependem de material, blend e variante; `Batch` tem `material`, `material_data`, `shader_variant`. Fazer o batch sem o conceito de material obriga a refatorar o batch depois (3.5 → 3.10). O tilemap (3.8) e o texto (3.9) também usam o material (MSDF é variante de shader) **[V]**.
2. **Abstração de comandos de desenho antes de 3.5.** Tilemap (3.8), texto (3.9), Line/Polygon (F2.12/P2), `DebugDraw` (F1.19) e particles (F4.01) todos geram **comandos** do mesmo tipo que o sprite. Definir `DrawCommand` (Quad/NineSlice/Primitive/Mesh/Transform/ClipIgnore) e o `Item` (lista + transform + modulate + z + material + clip + luz-mask) em 3.5 evita que cada feature invente sua rota. Hoje o roadmap trata `DebugDraw` (XFM-16) como feature de depuração (F1.19) depois do tilemap; no Godot `_draw` é a API principal de desenho.
3. **Câmera (3.6) e transformada de viewport antes do culling.** O cull do Godot usa `clip_rect`/`canvas_transform`. O PLANO põe câmera depois do sprite em batch (3.5), mas o teste de "10 mil sprites" (Gate 3) e o culling dependem da câmera. Recomendo: câmera mínima (posição+zoom+rotação+viewport policy) junto de 3.5.
4. **`RenderLayer` (CanvasLayer) decide a ordenação.** Como z não cruza camadas (seção 1), precisa ser decidido em 3.5, não 3.6.
5. **Texturas/atlas (3.4) incluem `TextureState`** (filtro, repeat, is_data, linear): ok antes; mas falta decidir espaço de cor (linear vs sRGB) cedo: o Godot carrega `use_linear_colors` em todo caminho (`modulate.srgb_to_linear()`), e `use_hdr_2d` muda formatos **[V]**. Decidir pixel format do alvo em 3.2 (BGRA8 sRGB vs RGBA16F) é difícil de reverter.
6. **Alvo de render offscreen (3.2) já previsto**: bom. O resto do SubViewport (F4.08) é só world/câmera/canvas próprios + dependência de viewports (`_sort_active_viewports`) + `update_mode` **[V]**.
7. **Depuração e benchmark (3.14) tarde demais**: o Godot tem `set_debug_redraw`, `RenderInfo` (draw calls/objetos) e timestamps por etapa (`RENDER_TIMESTAMP`) dentro do renderer **[V]**. O Gate 3 pede desempenho (10 mil sprites, 60/120 fps) mas a instrumentação só existe em 3.14. Mover um contador de draw calls/batches/instâncias para 3.5.
8. **Golden images desde 3.5** está certo; mas devem incluir casos de ordem: z, mesmo z com DFS, `show_behind_parent`, y-sort com z diferente, `modulate` alfa<0.007, clip, repeat, pixel snap. (Godot não tem testes de golden 2D públicos [I].)
9. **Depth/tilemap em 3.8**: o Godot renderiza o TileMapLayer como vários `RECT` no mesmo item (um item por chunk), batchável como qualquer quad, com y-sort opcional por tile **[I, não li tile_map_layer.cpp]**. Isso reforça a necessidade de a pipeline de batch (3.5) aceitar "muitos quads por item".

---

## 4. PROBLEMAS DE ORDEM / DEPENDÊNCIA

- **F4.13 (luz) depende de F4.08 (SubViewport)**: desnecessário. O Godot não usa Viewport para luz; usa um atlas de sombras e um buffer de luzes no canvas **[V]**. F4.13 depende de: batch (3.5), material padrão com `lighting` na chave (3.10), atlas de texturas de luz (3.4), oclusores (polígonos), e alvo de render offscreen (3.2) para o shadow map. Além disso deve depender de **F2.13 AmbientTint** (CanvasModulate: `color *= canvas_modulation` antes das luzes) e da noção de `light_mask`/`range_z`/`range_layer` (não existe nenhum item no roadmap para `light_mask`, XFM-07 P2 sem data).
- **F4.14 (`unshaded`, `light_only`, LIT-05) depois de F4.13**: ok, mas SHD-05 (CanvasItemMaterial, MVP) já lista `light_mode`; portanto o MVP precisa aceitar o campo e ignorá-lo, ou F4.14 vira dependência de 3.10.
- **F4.07 (pós-processamento, `hint_screen_texture`) depende só de F4.08**: no Godot a textura de tela não é um RT separado; é uma cópia do framebuffer mid-frame (`render_target_copy_to_back_buffer`), com quebra do draw list. Logo F4.07 depende também de **BackBufferCopy** (ausente do catálogo) e da definição da **semântica** (uma cópia por canvas, cacheada) **[V]**. A "cadeia de passes" (F4.07) é um recurso **do Forge**, não paridade Godot: marcar como extensão.
- **F4.09 (RenderGroup/CanvasGroup) depende de F4.08**: o Godot usa cópia de retângulo do framebuffer (sem SubViewport) **[V]**; a dependência real é o mesmo mecanismo de F4.07 (cópia de backbuffer) e `clip_children`.
- **F2.09 (câmera: limites, suavização, arrasto, prioridade, tremor)**: "prioridade" não existe no Godot (CAM-06). Separar: F2.09 (CAM-02…05) e "Câmera avançada" (prioridade+transições, extensão do Forge). Também depende de **F1.01 (passo fixo/interpolação)** pois `process_callback` PHYSICS e interpolação de física afetam a suavização **[V]** (`camera_2d.cpp` usa `is_physics_interpolated_and_enabled`). Hoje F2.09 depende só de 3.6.
- **F2.11 (Parallax) depende de 3.6 mas precisa de `repeat_size/times` no renderer (seção 2)**: incluir essa capacidade em 3.5/3.6 ou como F2.11a. Também precisa de F2.09 (ordem: a câmera atualiza antes do parallax; no Godot é via `call_group` `_camera_moved`) → **F2.11 deveria depender de F2.09**.
- **F2.12 (Line) depende de 3.5**: na verdade depende de "comando Polygon/Mesh" (não batcheável) e, para juntas arredondadas/`sharp_limit`, de `Geometry2D::segment_intersects_segment` (`line_builder.cpp:224`) **[V]**. Sem `F10.02 Geometry2D`.
- **SPR-08 Polygon2D (P2) e `draw_colored_polygon` (XFM-16, F1.19)** exigem `triangulate_polygon` (ear clipping; `core/math/triangulate.cpp`, 203 linhas) **[V]**, mas `Geometry2D` está em **F10.02 (Onda 10, L)**. Deslocar a triangulação (pequena) para 3.0/F1.19. Também é usada por `occluder_polygon_set_shape` (SDF, `renderer_canvas_render_rd.cpp:1403`) e por `canvas_item_add_polygon` (`renderer_canvas_cull.cpp:1769`) **[V]**, e o `BitMap`.
- **F1.19 (`DebugDraw`) marcado como debug, mas XFM-16 é API de jogo P1**: `_draw`/`draw_*` é o caminho oficial para HUD no mundo, debug de física e formas; sem "modo retido" o `DebugDraw` precisa recriar a lista por quadro. Decidir se o Forge expõe modo retido (componente `Drawing` com lista de comandos e dirty) ou imediato.
- **SPR-05 (blend modes, MVP) e SHD-05 (MVP) não têm etapa**: 3.5 só diz "blending alpha". A etapa 3.10 (Material) é o lugar, e precisa estar antes de 3.8/3.9 (ver 3.4).
- **XFM-09 (`use_parent_material`, `clip_children`), XFM-08 (filtro/repeat por item), SPR-10 (clear color)**: catalogados MVP, sem etapa explícita em 3.x (3.4 cita "opções de amostragem", mas só por textura; o Godot tem por item e por viewport, e isso entra na chave do batch).
- **Itens P2/P3 sem agendamento no ROADMAP nem no backlog da seção 5**: SPR-06 (9-slice), SPR-08 (Polygon2D), XFM-07 (máscaras), XFM-14 (RemoteTransform), CAM-12 (AA 2D), CAM-13 (zoom por gesto). Só `SPR-11/12/13/14` e `LIT-06` estão na lista "Backlog sem data". Incluí-los ou marcar como backlog.
- **CAM-08/CAM-09 (MVP) só aparecem no MVP via "políticas de aspecto/viewport" em 3.6**: `global_canvas_transform` e `oversampling` (necessários para canvas_items) não estão descritos; `F7.08 (janela, HiDPI)` vem na Onda 7, mas a política de stretch (CAM-08) precisa do fator de escala do `CAMetalLayer` já em 3.3/3.6.
- **F4.06 (reflexão MSL → parâmetros, `#include`)** depois de 3.10: ok, porém o Godot faz **reflexão por compilação do próprio shader** (`ShaderCompiler` gera `uniforms`, `ubo_offsets`); MSL não traz dicas (`source_color`, `hint_range`) a não ser por comentários/atributos. Definir sintaxe de anotação antes (SHD-02 MVP "reflexão do MSL" é P1 na prática) [I].
- **F4.10/SHD-07 (erros e hot reload)**: no Godot, falha de compilação invalida a versão (`version_free`) e o material cai no shader padrão (`shader_data = shader.default_version_data`) **[V]**; definir esse fallback em 3.10 (não só em F4.10).

---

## 5. ESFORÇO (evidência `wc -l`, Godot 4.8-dev) e onde o Forge subestimou

| Área (arquivos) | Linhas (Godot) |
|---|---|
| Cull/ordem/y-sort (`servers/rendering/renderer_canvas_cull.cpp` + `.h`) | 2842 + 418 |
| Interface de render do canvas (`renderer_canvas_render.h`) | 560 |
| Render RD do canvas (`renderer_rd/renderer_canvas_render_rd.cpp` + `.h`) | 3411 + 724 |
| Shaders do canvas (`canvas.glsl` 860, `canvas_uniforms_inc.glsl` 203, `canvas_occlusion.glsl` 130, `canvas_sdf.glsl` 179) | 1372 |
| Viewport servidor (`renderer_viewport.cpp`) | 1751 |
| Viewport de cena (`scene/main/viewport.cpp`, mistura GUI/input/3D) / `window.cpp` / `canvas_item.cpp` | 5951 / 3876 / 2085 |
| Linguagem de shader (`shader_language.cpp` 12328, `shader_compiler.cpp` 1702, `shader_types.cpp` 564) | ≈ 14.6 mil |
| Materiais (`material_storage.cpp` 2802, `material.cpp` 4143 [inclui 3D], `canvas_item_material.cpp` 310, `shader.cpp` 307) | ≈ 7.5 mil |
| Storage de textura (`texture_storage.cpp` 5509, `texture.cpp` 294, `image_texture.cpp` 574, `atlas_texture.cpp` 259, `gradient_texture.cpp` 465, `curve_texture.cpp` 370, `image.cpp` 5017) | ≈ 12.5 mil |
| Luz 2D (ver seção 3.1 item 12) + `light_storage.cpp` 2922 (parte 3D) | ≈ 2.2 mil (2D) |
| Câmera (`camera_2d.cpp` 1011) + Parallax (312) | 1323 |
| Line2D (426 + `line_builder.cpp` 598) | 1024 |
| Polygon2D (765) / Skeleton2D (846) / `skeleton` modifiers (≈ 3.5 mil) | 765 / 846 / ≈ 3.5 mil |
| AnimatedSprite2D (703) + SpriteFrames (309) | 1012 |
| Sprite2D (557) | 557 |
| `canvas_layer.cpp` 366, `canvas_group.cpp` 123, `canvas_modulate.cpp` 138, `back_buffer_copy.cpp` 116, `visible_on_screen_notifier_2d.cpp` 253 | ≈ 1 mil |
| Driver Metal (`drivers/metal`, cpp+h) | 14.133 |

### Onde o Forge subestimou
- **F4.13 Luz 2D, marcado XL**: o Godot gasta ≈ 2.2 mil linhas, divididas em 7 lugares. XL é razoável em tamanho absoluto, mas **a dependência está errada** (F4.08), e a estimativa parece ignorar (a) o **atlas de texturas de luz**, (b) o **shadow map polar em 4 quadrantes com até 256 linhas**, (c) **normal/specular** (depende de `CanvasTexture` e do pipeline de textura por slot: diffuse+normal+specular), (d) listas de luz por item no CPU, (e) PCF5/PCF13, (f) oclusores com `cull_mode`, (g) luz direcional com corte de polígono (ver `renderer_viewport.cpp:596-660`), e (h) SDF. Com a feature partida como no roadmap (ponto+oclusor+normal map em F4.13, direcional e modos em F4.14) e com "benchmark com 8 luzes", **o tamanho é defensável como XL, mas deveria ser dividida**: (1) luz pontual sem sombra + ambiente, (2) sombra, (3) normal map/specular, (4) direcional, (5) SDF. Risco maior: o loop por fragmento com 16 luzes em sprite grande (tilemaps/fundos) é caro em GPUs móveis **[I: não medi]**.
- **F4.07 + F4.08 (SubViewport/pós-processamento), L cada**: em Godot a cópia de tela é simples (≈ 150 linhas de controle em `canvas_render_items` + `render_target_copy_to_back_buffer`), mas o **SubViewport inteiro** envolve `viewport.cpp` (5951 linhas, maioria GUI/3D), `renderer_viewport.cpp` (1751), `SubViewportContainer`, `ViewportTexture`, world_2d compartilhado, `canvas_cull_mask`, picking/input roteado para dentro do viewport. O Forge trata como L; o trabalho de **input/picking em SubViewport** e **ordem de atualização** (WHEN_VISIBLE com atraso de 1 quadro) não está no escopo do item. Recomendo subdividir: (a) alvo offscreen + ViewportTexture (M), (b) `update_mode` e ordenação (S), (c) câmera/mundo próprios (M), (d) cópia de tela mid-frame + BackBufferCopy (M), (e) cadeia de pós-processamento do Forge (M, extensão).
- **3.10 Materiais e shaders (sem tamanho no PLANO)**: o Godot gasta ≈ 14.6 mil linhas em linguagem + compilador e ≈ 7.5 mil em materiais. O Forge economiza ao usar MSL direto, mas precisa de: template com ganchos, reflexão de uniformes (SHD-02), ciclo de vida de pipeline (chave, cache, fallback), suporte a 6 variantes, texturas por material, uniform global/por instância. Sugiro **L** (não M). O catálogo marca SHD-01/02 como MVP "M".
- **F2.09 câmera (M)**: o Godot tem 1011 linhas, com muitos casos de borda (drag, limites duplos, rotação, interpolação). Com testes de borda, M–L. Porém o item mistura CAM-02…07 (tremor e prioridade são extensões).
- **F2.12 Line (M)**: `line_builder.cpp` tem 598 linhas, mais Line2D 426. Juntas/pontas/UV/`sharp_limit`/width_curve: M–L. Dependência de triangulação/`Geometry2D` (seção 4).
- **F2.13 (YSort, AmbientTint, OnScreen, pixel snap) agrupados como M**: cada um tem semântica fina (y-sort por subárvore, snap em dois lugares, notifier dependente do renderer). Dividir em dois: YSort+snap (M, acoplado ao cull) e AmbientTint+OnScreen (S).
- **3.5 Sprite em batch**: inclui `Visibility` e `Tint`, mas não cobre blend modes, clip, repeat, `show_behind_parent`, y-sort, culling, camadas (todos influenciam a estrutura do batch). O plano dá 8–10 semanas para toda a Fase 3; o núcleo "cull + ordenação + batch + material" sozinho equivale a ≈ 2.8 + 3.4 + 1.4 mil linhas no Godot [cálculo meu] e já é uma etapa L, não M/S.
- **Metal**: ao escrever direto em Metal o Forge evita as ≈ 14 mil linhas do driver, mas o ganho real é limitado ao necessário para 2D (buffers, pipeline states, encoders, texturas). [I]

### Verificado vs. inferência (resumo)
- **Verificado por leitura de código/doc:** todos os pontos marcados [V] acima (ordenação por z/DFS/y-sort, batches, InstanceData, luz por fragmento, sombra polar, canvas layers, câmera, built-ins de shader, blend modes, propriedades das classes, Metal no Godot).
- **Inferência minha:** marcadas [I] (comportamento do tilemap, custo em GPU móvel, sugestões de adaptação ao Metal, prazo relativo). Não li `tile_map_layer.cpp`, `material_storage.cpp` em detalhe, nem `texture_storage.cpp`; os números de linhas vêm de `wc -l`.
