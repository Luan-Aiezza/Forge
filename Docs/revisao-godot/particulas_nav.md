# Revisão: Partículas 2D (PTC) e Navegação 2D (NAV)

Legenda: [V] = verificado no código/doc do Godot (caminhos relativos a /Users/luan/Documents/GitHub/godot); [I] = inferência minha. Não li o código do Forge além dos três documentos.

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**PTC-01 (Emissor)**
- [V] Faltam campos reais de GPUParticles2D (`doc/classes/GPUParticles2D.xml`): `amount_ratio`, `seed`/`use_fixed_seed`, `interp_to_end`, `collision_base_size`, `sub_emitter`, `trail_*` (ver seção 2) e `lifetime_randomness` (só CPUParticles2D). O catálogo só lista `randomness`, que é outra coisa.
- [V] `draw_order` em 2D tem 3 valores (`DRAW_ORDER_INDEX/LIFETIME/REVERSE_LIFETIME`, `scene/2d/gpu_particles_2d.h:40`). O "VIEW_DEPTH" existe só no RenderingServer/3D. Está correto no catálogo, mas o default difere: GPU = `lifetime` (1), CPU = `index` (0) [V, XML].
- [V] Defaults divergentes GPU x CPU que afetam paridade: `fixed_fps` GPU=30, CPU=0; `interpolate` existe só na GPU (CPUParticles2D não tem); `amount` 8 nos dois.
- [V] `preprocess`, `speed_scale`, `explosiveness`, `randomness` existem nos dois; `fract_delta` nos dois (default true).
- [I] `visibility_rect` é só da GPU (CPU calcula o AABB).

**PTC-02 (Formas de emissão)**
- [V] Erro de nomenclatura/2D: no `ParticleProcessMaterial` (GPU) o enum é `EMISSION_SHAPE_POINT, SPHERE, SPHERE_SURFACE, BOX, POINTS, DIRECTED_POINTS, RING` (`scene/resources/particle_process_material.h:84`), e em `CPUParticles2D` é `POINT, SPHERE, SPHERE_SURFACE, RECTANGLE, POINTS, DIRECTED_POINTS, RING` (`scene/2d/cpu_particles_2d.h:72`). No 2D "esfera" é na prática um círculo; "caixa" é retângulo (`emission_rect_extents`). O catálogo lista "caixa", mas o nome 2D é retângulo.
- [V] Faltam parâmetros: `emission_shape_offset`, `emission_shape_scale` (GPU), `emission_point_texture`/`emission_normal_texture`/`emission_color_texture` + `emission_point_count` (GPU usa texturas; CPU usa PackedVector2Array `emission_points/normals/colors`), `emission_ring_inner_radius`, `emission_ring_radius`, `emission_ring_height/axis` (ignorados em 2D), e `emission_box_extents`.

**PTC-03 (Velocidade e aceleração)**
- [V] `direction` e `gravity` no `ParticleProcessMaterial` são **Vector3** (gravidade default `(0,-9.8,0)` na GPU, `doc/classes/ParticleProcessMaterial.xml:239`), enquanto `CPUParticles2D` tem `Vector2` com default `(0,980)`. Ou seja, o mesmo "default" não dá o mesmo resultado entre GPU e CPU; o Forge deve definir um único `ParticleParams` 2D (Vector2) e decidir o default (recomendo 980 px/s², o da CPU/2D).
- [V] Faltam parâmetros do enum `Parameter` (`particle_process_material.h:50`): `PARAM_RADIAL_VELOCITY`, `PARAM_DIRECTIONAL_VELOCITY`, `PARAM_SCALE_OVER_VELOCITY`, `velocity_pivot`, `velocity_limit_curve`, `inherit_velocity_ratio`, `flatness` (3D), `damping_as_friction` (flag).
- [V] "gravity" e "damping" têm versões min/max + curva ao longo da vida (cada `PARAM_*` tem min, max e textura de curva).

**PTC-04 (Aparência)**
- [V] `alpha_curve` e `emission_curve` são campos do material (CurveTexture); `scale_curve` existe como `scale_curve` (CurveTexture ou CurveXYZTexture) no material e como `scale_curve_x/y` + `split_scale` na CPU. O catálogo não distingue.
- [V] `color_ramp` = cor ao longo da vida, `color_initial_ramp` = cor sorteada no nascimento; ok. `hue_variation` min/max + curva ok.
- [V] Falta `PARTICLE_FLAG_PRESERVE_COLOR`, `PARTICLE_FLAG_INHERIT_EMITTER_SCALE`, `PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY` (`particle_flag_align_y` na CPU), `PARTICLE_FLAG_DISABLE_Z`, `ROTATE_Y` (os dois últimos 3D).

**PTC-05**: [V] correto (`anim_speed`, `anim_offset` com min/max/curva). Falta `CanvasItemMaterial.particles_animation`, `particles_anim_h_frames`, `v_frames`, `loop` — é no material do canvas item, não no emissor; o catálogo (e F4.03) não menciona essa dependência de `CanvasItemMaterial`.

**PTC-06 (Turbulência)**
- [V] Não é "ruído genérico (4.x)": grupo `turbulence_*` com `noise_strength`, `noise_scale`, `noise_speed` (Vector3), `noise_speed_random`, `influence` (min/max), `initial_displacement` (min/max), `influence_over_life` (`particle_process_material.cpp:2679`). É ruído simplex calculado **dentro do shader de partículas** (GPU only). [V] CPUParticles2D não tem turbulência.
- [V] Prioridade P3 ok, mas não depende de SubViewport/SDF.

**PTC-07 (Colisão)**
- [V] Mecanismo real: `collision_mode` (DISABLED/RIGID/HIDE_ON_CONTACT), `collision_friction`, `collision_bounce`, `collision_use_scale` + `GPUParticles2D.collision_base_size`. O colisor 2D **é o SDF do render target** (`COLLIDER_TYPE_2D_SDF`, `particles.glsl:46,502`; `renderer_canvas_render_rd.cpp:2827` exige `render_target_is_sdf_enabled`), gerado a partir de `LightOccluder2D` (`scene/2d/light_occluder_2d.*`). Não existe colisão de partícula contra corpos de física 2D. O catálogo diz "colisão por SDF 2D" (correto) mas o roadmap coloca em "adiado" junto com LIT-06; o vínculo é real e **só há 1 colisor (`collider_count == 1`)** em 2D [V].
- [V] Só GPU. CPUParticles2D não tem colisão.

**PTC-08 (Sub-emissores)**
- [V] Enum real: `DISABLED, CONSTANT, AT_END, AT_COLLISION, AT_START` (`particle_process_material.h:96`). O catálogo omite **AT_START**. Parâmetros: `sub_emitter_frequency`, `amount_at_end`, `amount_at_collision`, `amount_at_start`, `keep_velocity`.
- [V] Em GPUParticles2D o sub-emissor é um `NodePath` para outro GPUParticles2D (`sub_emitter`, `gpu_particles_2d.h:81`), implementado por um buffer de emissão (`emission_storage_buffer`, `particles_storage.cpp:824–829,1147`) com latência de um quadro. [V] CPUParticles2D não tem sub-emissores. Em ECS, o "NodePath" vira referência de entidade.

**PTC-09 (Controle)**
- [V] `restart(keep_seed)`, `emit_particle(xform, velocity, color, custom, flags)` (com `EMIT_FLAG_POSITION/ROTATION_SCALE/VELOCITY/COLOR/CUSTOM`, `gpu_particles_2d.h:186`), sinal `finished`, `request_particles_process`, `capture_rect()`, `convert_from_particles()`. O catálogo cita só os três primeiros.
- [V] `finished` só dispara em `one_shot` (`signal_canceled` em `gpu_particles_2d.h:51`).

**PTC-10 (Blend)**: [V] blend é do `CanvasItemMaterial` (`blend_mode`), ok. Falta mencionar `light_mode`.

**PTC-11**: [I] Não existe no Godot (é feature do Forge). Nota: SKEmitterNode tem semântica diferente (birthRate, lifetime, alpha speed); mapear para `ParticleParams` exige conversão de unidades. Sem impacto no catálogo Godot.

**PTC-12 (Presets)**: [V] Godot não traz presets de partículas 2D; é feature própria, ok.

**NAV-01 (AStar2D / AStarGrid2D)**
- [V] Faltam em AStarGrid2D (`doc/classes/AStarGrid2D.xml`): `cell_shape` (SQUARE, ISOMETRIC_RIGHT, ISOMETRIC_DOWN), `jumping_enabled` (Jump Point Search, `a_star_grid_2d.cpp:273`), `offset`, `default_compute_heuristic` e `default_estimate_heuristic` separados, 4 heurísticas (EUCLIDEAN, MANHATTAN, OCTILE, CHEBYSHEV), 4 `DiagonalMode` (ALWAYS, NEVER, AT_LEAST_ONE_WALKABLE, ONLY_IF_NO_OBSTACLES), `size` deprecated em favor de `region`, `fill_solid_region`, `fill_weight_scale_region`, `update()`, `is_dirty`, e métodos virtuais `_compute_cost/_estimate_cost`.
- [V] `AStar2D` (`core/math/a_star.cpp`, compartilha a base de AStar3D) tem `allow_partial_path`, pontos desabilitados, `set_point_weight_scale`, `connect_points(bidirectional)`, `get_closest_point`, `get_closest_position_in_segment`. "weight_scale" do catálogo está certo para os dois.
- [V] Falta `PolygonPathFinder` (`doc/classes/PolygonPathFinder.xml`) como alternativa de caminho em polígono, no catálogo nem citada.

**NAV-02 (NavigationRegion2D)**
- [V] `enter_cost` e `travel_cost` existem na região; também `use_edge_connections` e `enabled`. OK.
- [V] "bake a partir de tilemap/colisão" é impreciso: o bake lê `NavigationPolygon.parsed_geometry_type` (MESH_INSTANCES/STATIC_COLLIDERS/BOTH), `parsed_collision_mask`, `source_geometry_mode` (ROOT_NODE_CHILDREN / GROUPS_WITH_CHILDREN / GROUPS_EXPLICIT), `agent_radius`, `border_size`, `cell_size`, `baking_rect`, `sample_partition_type` (CONVEX_PARTITION, TRIANGULATION). O parse percorre a árvore de nós e consulta TileMapLayer/CollisionPolygon2D/Polygon2D/MeshInstance2D (`modules/navigation_2d/2d/nav_mesh_generator_2d.cpp`, 531 linhas). Sem nós, o Forge precisa reescrever o "parser" sobre componentes ECS.
- [V] Bake é feito com **Clipper2** (offset/union, `thirdparty/clipper2`, 4,8 mil linhas em 3 arquivos) e **polypartition** (`thirdparty/misc/polypartition.cpp`) para triangular/convexar [V, includes em `nav_mesh_generator_2d.cpp:42–43`].

**NAV-03 (NavigationAgent2D)**
- [V] `time_horizon` **não existe**: são `time_horizon_agents` e `time_horizon_obstacles`. Faltam `avoidance_layers`, `avoidance_mask`, `avoidance_priority`, `navigation_layers`, `path_max_distance`, `path_postprocessing` (CORRIDORFUNNEL/EDGECENTERED/NONE), `path_metadata_flags`, `pathfinding_algorithm` (hoje só ASTAR), `path_return_max_length/radius`, `path_search_max_polygons/distance`, `simplify_epsilon`, `velocity`, `debug_*`.
- [V] Sinais reais: `path_changed`, `target_reached`, `waypoint_reached`, `link_reached`, `navigation_finished`, `velocity_computed`. O catálogo omite `path_changed` e `target_reached` (não é o mesmo que `navigation_finished`).
- [V] O fluxo é: usuário chama `set_velocity(v)` -> servidor computa RVO no sync do mapa -> `velocity_computed(safe_velocity)`. Não há "callbacks" por agente arbitrários: é só esse.

**NAV-04**: [V] `NavigationLink2D`: `bidirectional`, `enabled`, `start_position`/`end_position`, `enter_cost`, `travel_cost`, `navigation_layers`. `NavigationObstacle2D` tem **dois modos**: círculo (`radius`, só avoidance) e polígono (`vertices`); além disso `avoidance_enabled`, `avoidance_layers`, `velocity`, `affect_navigation_mesh` e `carve_navigation_mesh` (que alteram o bake, não só o desvio). O catálogo e F8.04 "obstáculo dinâmico" misturam os dois: obstáculos RVO são dinâmicos em runtime; os que afetam o bake exigem **re-bake**.

**NAV-05**: [V] `NavigationServer2D` tem 137 métodos (XML, 1118 linhas) incluindo `query_path`, `map_get_path`, `map_get_closest_point`, `map_get_random_point`, `region_get_connections`, `parse_source_geometry_data`, `bake_from_source_geometry_data(_async)`, `simplify_path`, `set_debug_enabled`, `get_process_info`. Marcar P3 "API de baixo nível" subestima: NAV-03 depende dela por completo (o nó só é fachada) [V: `navigation_agent_2d.cpp` chama o servidor].

## 2. ITENS FALTANDO

| Item | O que faz | Prior. | Fonte |
|---|---|---|---|
| Trails (`trail_enabled/lifetime/sections/section_subdivisions`) | Rastro em fita por partícula (histórico de posições, GPU). Em 2D usa `trail_size`, pass extra de compute | P3 | `gpu_particles_2d.cpp`, `particles.glsl:233–320` |
| Attractors | Em 2D **não existem** (`GPUParticlesAttractor*` são só 3D); `attractor_interaction_enabled` do material é inútil em 2D | — (não implementar) | `doc/classes/GPUParticlesAttractor3D.xml` |
| `shader_type particles` (process shader custom) | `process_material` pode ser ShaderMaterial com `start()`/`process()`; é a maneira de ter comportamento customizado. Relaciona-se a SHD-xx | P3 | `particles_storage.cpp:107`, `particles.glsl` |
| Dados custom por partícula (`CUSTOM`, `USERDATA1..6`) | Cada partícula tem `custom[4]` (vida, ângulo, frame, seed) que o shader de desenho lê (`INSTANCE_CUSTOM`) | P2 | `particles_storage.h:66` |
| `amount_ratio`, `use_fixed_seed`/`seed` | Variar quantidade sem realocar; determinismo | P2 (seed P1 para replays/testes) | `gpu_particles_2d.h` |
| `interp_to_end` | Acelera o fim da vida para apagar o emissor suavemente | P3 | `gpu_particles_2d.h:65` |
| `inherit_velocity_ratio` | Partícula herda a velocidade do nó (com `local_coords=false`) | P2 | `particle_process_material.cpp:2607` |
| `emit_particle`, `request_particles_process`, `capture_rect`, `convert_from_particles` | Emissão manual, pré-simulação, retângulo de captura, conversão GPU<->CPU | P2/P3 | `gpu_particles_2d.cpp:894–940` |
| Emission textures (`emission_point_texture`, `normal`, `color`) | Emitir a partir de pontos de uma imagem (vinda de malha/sprite) | P3 | `particle_process_material.*` |
| Velocidade: `radial_velocity`, `directional_velocity`, `scale_over_velocity`, `velocity_limit_curve`, `velocity_pivot`, `damping_as_friction` | Comportamentos extras | P3 | `particle_process_material.h:50–72` |
| Perfil de desenho do CanvasItemMaterial (`particles_animation` frames h/v) | Pré-requisito do PTC-05 | P2 | `scene/resources/canvas_item_material.cpp` |
| Física interpolada de partículas (`physics_interpolation_mode`) | Reflete o fixed timestep | P3 | `CPUParticles2D.xml:251` |
| `PolygonPathFinder` | Caminho sobre polígono arbitrário (sem mapa) | P3 | `scene/resources/2d/...`/`core/math/` (procurar `polygon_path_finder`) [I quanto ao caminho exato] |
| Pathfinding de nav: `NavigationPathQueryParameters2D/Result2D` | Consulta assíncrona/explícita com `metadata_flags`, `excluded_regions`, `included_regions`, `simplify_path`, `path_types/rids/owners` | P2 | `servers/navigation_2d/navigation_path_query_*_2d.h` |
| Parâmetros de mapa: `cell_size`, `edge_connection_margin`, `link_connection_radius`, `merge_rasterizer_cell_scale`, `use_async_iterations`, `use_edge_connections` | Regras de fusão de arestas entre regiões | P2 (dentro de F8.02) | `navigation_server_2d.h:73–102` |
| `NavigationMeshSourceGeometryData2D` + bake async | Separa parse (na árvore) do bake (thread) | P2 | `modules/navigation_2d/2d/nav_mesh_generator_2d.cpp` |
| Camadas de navegação/avoidance (bitmasks `navigation_layers`, `avoidance_layers/mask`) | Filtro por tipo de agente | P2 | `nav_agent_2d.cpp` |
| TileSet: camadas de navegação por tile | Já coberto em F5.10, mas o bake lê isso | P2 | `scene/resources/2d/tile_set.cpp` |
| Debug de navegação (`debug_enabled`, cores, `set_debug_navigation_*` no ProjectSettings) | Desenho de malha/caminho | P3 | `NavigationServer2D.xml` |

## 3. LIÇÕES DE ARQUITETURA

### Partículas
- [V] **Parâmetros compartilhados CPU/GPU**: NÃO compartilham classe. `GPUParticles2D` guarda só o emissor e um `process_material` (`ParticleProcessMaterial`); `CPUParticles2D` reimplementa todos os parâmetros como propriedades próprias (min/max/curva, 1.782 linhas) e tem `convert_from_particles()` para copiar. O material da GPU gera um **shader por combinação de flags** (chave de 64 bits `MaterialKey`, `particle_process_material.h:114`) e sobe as curvas como **texturas** (CurveTexture/GradientTexture). Lição: um só struct de parâmetros no Forge, e uma só simulação; não duplicar.
- [V] **Layout por partícula** (GPU): `ParticleData` = `xform[16]`, `velocity[3]`, `active`, `color[4]`, `custom[4]` (`particles_storage.h:66`) = 28 floats = 112 bytes. Em 2D a transformação só usa 2 linhas (`copy_mode_2d`, `xform_size = 2`, `particles_storage.cpp:1393`), ou seja, o layout é compartilhado com 3D e desperdiça espaço. O Forge pode usar ~48 bytes (pos.xy, vel.xy, rot, scale, color, custom, life, seed).
- [V] **Pipeline GPU**: 1) `particles.glsl` (678 linhas) é um compute que faz emissão + integração + colisão + sub-emissão + trail, com pass separado para trail; 2) `particles_copy.glsl` (354 linhas) converte para buffer de instâncias, com ordenação opcional (`SortEffects`, bitonic) por lifetime ou profundidade; 3) o canvas desenha o MultiMesh de instâncias (`renderer_canvas_render_rd.cpp:2805–3181`).
- [V] **fixed_fps + interpolate**: a simulação avança em passos de `1/fixed_fps` com `frame_remainder`; se `interpolate`, o shader de cópia interpola posição/rotação usando o resto (`particles_storage.cpp:1277–1296,1494–1700`). Com `fixed_fps=0` usa a taxa de refresh da tela (`screen_hz`). `fract_delta` distribui o nascimento dentro do quadro.
- [V] **local_coords**: muda o espaço em que o compute roda (transform do emissor aplicado no cópia/draw vs na emissão); com `false`, partículas ficam no mundo e a velocidade herdada é relevante.
- [V] **draw_order**: `INDEX` sem ordenação (barato), `LIFETIME`/`REVERSE_LIFETIME` exigem sort buffer (`order_by_lifetime`, `lifetime_reverse`, `particles_storage.cpp:1291–1293`). Em 2D o z-order entre emissores é por item de canvas.
- [V] **Variância e determinismo**: `seed`/`use_fixed_seed`, PRNG por partícula (hash do índice+seed+ciclo). Vital para testes golden do Forge.
- [V] **CPUParticles2D** (`cpu_particles_2d.cpp`): simula em loop, suporta fração de delta, usa MultiMesh; não tem turbulência, colisão, sub-emissores, trail.

### Decisão GPU x CPU para o Forge
- [I, recomendação] **Começar na CPU (Swift, SoA, SIMD, multithread), interface única `ParticleParams`, e desenhar via instancing no batch de sprites (3.5)**. Razões: (a) F4.01 depende só de 3.5; os benchmarks de "100 mil partículas" são viáveis na CPU com SoA+SIMD em Apple Silicon (eu não medi; é estimativa); (b) física de 2D e callbacks (`emit_particle`, eventos de fim) ficam triviais; (c) o teste golden determinístico exige PRNG previsível, mais fácil na CPU; (d) os itens que forçam a GPU no Godot (turbulência, colisão SDF, trails, attractors) são todos P3.
- Mas: **projetar o buffer de instância desde o início como `MTLBuffer` compartilhado (storage shared) com layout fixo**, para que a simulação migre para Metal compute sem mudar o desenho. Não copiar o design do Godot de 112 bytes.
- [I] Migrar para Metal compute quando: (1) passar de ~200–500 mil partículas, (2) entrar turbulência/colisão SDF/trail. Nesse ponto, a ordenação `LIFETIME` vira o maior custo (sort) na GPU; na CPU use ordem de ring buffer.
- [V] **Dependência de SubViewport/RenderTarget**: NÃO para partículas em si. Só a colisão (PTC-07) depende do SDF do render target (`render_target_is_sdf_enabled`), portanto de LIT-06 + oclusores + F4.08 [V quanto ao SDF por render target; I quanto a F4.08 como pré-requisito literal, pois o SDF é por target]. O roadmap já posterga PTC-06/07; ok.
- [V] **Dependência de colisão de física**: nenhuma. O colisor de partículas do Godot não usa os corpos de PHY; se o Forge quiser "partículas que colidem com o tilemap", terá de rasterizar um SDF/heightfield próprio ou consultar o broadphase na CPU (esta opção é mais simples e só é viável no modo CPU).

### Navegação
- [V] **Arquitetura em 3 camadas**: nós (`scene/2d/navigation/*`, 2.767 linhas) -> `NavigationServer2D` (fachada com RIDs, 137 métodos) -> implementação `GodotNavigationServer2D` + `NavMap2D/NavRegion2D/NavAgent2D/NavLink2D/NavObstacle2D` (`modules/navigation_2d`, ~6,4 mil linhas somando 2d/). Os nós só espelham propriedades no servidor; nada de lógica no nó exceto o `NavigationAgent2D` (seguimento de caminho, 1.142 linhas).
- [V] **Sincronização por quadro**: as mudanças são enfileiradas (dirty flags) e aplicadas em `NavMap2D::sync()` (`nav_map_2d.cpp:374`): `_build_iteration()` (opcionalmente em thread, `use_async_iterations`) -> `_sync_iteration()` -> `_sync_avoidance()` (`:405,418`). O servidor roda em `physics_process` (`godot_navigation_server_2d.cpp:1311`) depois dos scripts e antes da física. Resultado: mudanças só valem no próximo passo de física; o mapa é imutável (iteração) durante as consultas. Lição para ECS: um sistema "NavSync" explícito no fim do tick fixo, com iteração imutável trocável (double buffer).
- [V] **Merge de arestas**: `nav_map_builder_2d.cpp` (430 linhas) une regiões por aresta compartilhada dentro de `edge_connection_margin` e por rasterização com `merge_rasterizer_cell_scale`; links conectam por `link_connection_radius`. Essa é a parte difícil do mapa.
- [V] **Busca**: A* sobre polígonos (`nav_mesh_queries_2d.cpp`, 1.226 linhas) + funnel (`CORRIDORFUNNEL`) ou `EDGECENTERED`. `PATHFINDING_ALGORITHM_ASTAR` é o único hoje.
- [V] **Avoidance**: RVO2 (`thirdparty/rvo2/rvo2_2d`, ~1,35 mil linhas) com KdTree; `NavAgent2D` preenche `rvo_agent` (`nav_agent_2d.cpp:40–46`); a saída volta por `velocity_computed`. Obstáculos estáticos entram como polígonos RVO (`_update_rvo_obstacles_tree`).
- [V] **Bake**: parse (árvore) -> `NavigationMeshSourceGeometryData2D` -> Clipper2 (union/offset por `agent_radius`) -> polypartition -> `NavigationPolygon`. Portanto o bake 2D exige dois ports de terceiros: Clipper2 (C++, dá para linkar via Swift C++ interop) e polypartition.
- [I] O Forge deve: (a) manter servidor com IDs/handles e dados imutáveis por iteração; (b) **usar o mapa como dados ECS (componentes `NavRegion`, `NavAgent`, `NavLink`, `NavObstacle`)** com um sistema sincronizador; (c) evitar o "parse da árvore de cena" — definir as fontes de geometria como componentes explícitos (`NavSource` + tilemap + formas de colisão); (d) adiar o bake automático e começar com polígono desenhado à mão/importado; (e) considerar RVO2 via ORCA próprio em Swift (~1,3 mil linhas) ou linkar o C++.

### A navegação é mesmo P2?
- [V/I] O **AStarGrid2D** (793 linhas .cpp + 231 .h, autocontido em `core/math`, zero dependência de cena) **sobe**: é a navegação que jogos 2D de tiles, roguelikes e tower-defense usam de fato, exige só TileMap (ou grade crua) e não depende de nada. Recomendo mover F8.01 para junto de F5.10 (Onda 5), ou pelo menos tirar a dependência de F5.10 (pode-se usar grade crua) e deixar P1/P2. Entregar antes `AStar2D` (grafo, 942 linhas compartilhado com 3D).
- O restante (NavRegion + mapa + RVO + bake) é grande (~9 mil linhas + Clipper2) e tem valor menor para jogos tile-based; P2 (ou P3 para o bake) é adequado.

## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA NO ROADMAP_POS_MVP.md

- **F4.01 (depende de 3.5)**: [I] OK como dependência, mas o "100 mil partículas no benchmark" + "L" assume o design. Curve/Gradient vêm de F2.01 e F4.02 já depende dele (verificado no roadmap, linhas 98 e 141); sem problema aí.
- **F4.01 inclui `fixed_fps`, `interpolate`, `local_coords`, `preprocess`, `fract_delta`, `draw_order` em um único L**; [V] esses são o núcleo do shader de cópia e da ordenação; subestimado se GPU. Sugiro dividir: F4.01a (emissão/ciclo de vida/one_shot/restart, S-M) e F4.01b (fixed_fps/interpolate/draw_order/determinismo via seed, M).
- **F4.03 (PTC-05, 10) "S"**: [V] depende de `CanvasItemMaterial.particles_animation` (h/v frames) e de blend por material, que podem ainda não existir nesse ponto (SHD/Material em F4.06, F4.11). Blend aditivo em F4.03 (S) antes de materiais é possível só se o material do batch já tiver `blend` (3.5 cita "blending alpha"). Confirmar; senão F4.03 fica depois de F4.06.
- **F4.04 Sub-emissores (M)**: [V] exige o modelo de buffer de emissão (`emission_storage_buffer`) e "colisão" como gatilho (AT_COLLISION) que só existe com PTC-07, que está no backlog. Portanto F4.04 só entrega CONSTANT/AT_START/AT_END; a saída verificável "no fim da vida e na colisão" é **impossível** sem colisão. Remover "e na colisão" ou criar dependência de PTC-07.
- **F4.05 Presets (S)**: [I] depende de F4.02 apenas; porém fogo e fumaça pedem `hue_variation`, `color_initial_ramp` e animação de frames (F4.03) e turbulência (PTC-06) para boa qualidade. Mover para depois de F4.03.
- **F4.07 depende de F4.08 (ordem)**: F4.07 (pós-processamento) vem antes de F4.08 na numeração, apesar de depender dele. [V no texto: linhas 146–147]. Renumerar ou reordenar dentro da onda; a onda tem ordem aparente que contradiz as dependências.
- **F4.13/F4.14 (luz 2D) vs PTC-07/LIT-06**: colisão de partículas precisa do SDF de oclusores (F4.13 traz oclusores); se o SDF for feito depois, PTC-07 deve ficar numa onda posterior a F4.13. [I] Acrescentar um item "SDF 2D (LIT-06) + colisão de partículas" como F4.15 explícito.
- **F8.01 depende de F5.10**: [V] AStarGrid2D não precisa de tilemap (ver seção 3); dependência artificial. Trocar por "F5.10 opcional, para integração com tiles".
- **F8.02 (NavRegion) depende de F5.10** mas também de **camadas de colisão/formas** (Onda 1) para o bake e de recurso de polígono (Clipper2). Declarar dependência de F1.xx (colisão) ou do 3.x de formas; e de um item que trate `Polygon`/triangulação (F2.xx?). [I]
- **F8.03 Agent + RVO (L)**: [V] inclui RVO (1,35 mil linhas de código de terceiros) mais seguimento de caminho (1.142 linhas) mais o servidor de mapa. Separar: F8.03a seguimento de caminho (sem RVO), F8.03b avoidance (RVO). Outra dependência faltante: F8.03 precisa dos "corpos cinemáticos" (Onda 1) para aplicar `velocity_computed`, mas não a declara.
- **F8.04 Links e obstáculos (M)**: [V] obstáculos com `carve_navigation_mesh` exigem re-bake do F8.02 (Clipper2 em runtime); isso é M -> L. Se só RVO, M está certo.
- **Onda 8 "≈ 4–5 semanas" / NAV-05 fora do roadmap**: [V] NAV-05 (servidor) está no "adiado", mas é a base de F8.02–04. Listar como F8.00 (interno).
- **Ponto de dependência da Onda 4 em 3.5 vs Fase 3 do Plano**: [I] F4.01 "3.5" é o batch de sprites; é a única dependência correta se CPU. Se GPU-compute, vira dependência de 3.2 (núcleo do renderer, compute pipelines) e 3.10 (shaders).

## 5. ESFORÇO (evidência `wc -l`, Godot master)

| Área | Arquivos (linhas) | Total |
|---|---|---|
| GPUParticles2D | `gpu_particles_2d.cpp` 1.032 + `.h` 205 | 1.237 |
| CPUParticles2D | `cpu_particles_2d.cpp` 1.782 | 1.782 |
| ParticleProcessMaterial | `.cpp` 2.856 + `.h` 576 | 3.432 |
| Backend RD de partículas | `particles_storage.cpp` 2.077 + `particles.glsl` 678 + `particles_copy.glsl` 354 | 3.109 |
| **Partículas 2D (sem canvas RD/GLES3)** | | **≈ 9.560** (medido pelo `wc` da soma dos 8 arquivos) |
| Nós de navegação 2D | agent 1.142 + region 671 + obstacle 517 + link 437 | 2.767 |
| Servidor/API | `navigation_server_2d.h` 437 + dummy 195 + manager 160 + constantes 84 + query params 130 + result 76 | ≈ 1.080 |
| Módulo `navigation_2d` | `godot_navigation_server_2d.cpp` 1.441, `nav_map_2d.cpp` 798, `nav_mesh_queries_2d.cpp` 1.226, `nav_mesh_generator_2d.cpp` 531, `nav_map_builder_2d.cpp` 430, `nav_region_builder_2d.cpp` 261, `nav_region_2d.cpp` 364, `nav_agent_2d.cpp` 315, `nav_obstacle_2d.cpp` 222, `nav_link_2d.cpp` 214, outros | ≈ 5.800 |
| `NavigationPolygon` | `.cpp` 638 + `.h` 172 | 810 |
| A* | `a_star.cpp` 942 (+226 .h), `a_star_grid_2d.cpp` 793 (+231 .h) | ≈ 2.190 |
| Terceiros | RVO2 2D ≈ 1.350; Clipper2 (3 .cpp) 4.849; polypartition 1.851 | ≈ 8.050 |

Onde o Forge subestimou (minha avaliação; o tamanho real do port é menor que o do Godot porque o Forge não precisa de RIDs, multi-renderer, nós, nem editor):
- **F4.01 "L"** com 100 mil partículas, `fixed_fps`, `interpolate`, `draw_order`, `local_coords`: na CPU é L (3–4 sem.) correto; na GPU é XL (compute + cópia + sort). Decisão CPU-primeiro mantém L. **F4.02 "M"** ok. **F4.04 "M"** -> L se GPU, M se CPU; sem colisão vira M.
- **F4.03 "S"**: ok só se CanvasItemMaterial de frames existir; senão M.
- **F8.01 "M"**: AStarGrid completo (diagonais, 4 heurísticas, 3 formas de célula, JPS, regiões, pesos) é ~1.000 linhas; "M" é razoável. AStar de grafo é mais S.
- **F8.02 "L"** -> **XL**: mapa + merge de arestas (430), queries com funnel (1.226), bake com Clipper2 (531 + port de terceiro). Pelo menos XL se incluir bake automático.
- **F8.03 "L"** -> **L+** (RVO2 ≈ 1,3 mil + seguimento de caminho 1,1 mil); separar em dois itens.
- **F8.04 "M"**: ok para links; obstáculos com carve = L.
- **Onda 8 "4–5 semanas"**: curta para F8.01–F8.04 somados (I); 6–8 semanas é mais realista.
- **Presets (F4.05) "S"**: ok só com parâmetros maduros (F4.02–F4.03).

## Resumo do que foi verificado e inferido
[V]: enums, parâmetros, defaults, sinais, layouts, caminhos e contagens de linhas citados (grep/wc no repositório do Godot). [I]: recomendações para o Forge (CPU-primeiro, layout de 48 bytes, estimativas de esforço e de semanas, dependências do roadmap do Forge), que não foram medidas. Não li código do Forge, só os três documentos.
