# Revisão técnica: TILEMAP e TILESET (TIL-01…19, F1.17, F5.10–13/17, 3.8, 6.8, 2.6)

Legenda: **[V]** = verificado lendo o código/XML do Godot; **[I]** = inferência minha (não verificada).

## 0. Fato prévio que o catálogo não registra [V]
Em 4.8-dev o tilemap **não está mais em `scene/`**. Está no módulo opcional `modules/tilemap/` (`tile_map_layer.cpp/.h`, `tile_set.cpp/.h`, `tile_map.cpp/.h`, `editor/`, `doc_classes/`). Os caminhos `scene/2d/tile_map_layer.cpp` e `scene/resources/2d/tile_set.cpp` **não existem**. `TileMap` (nó com várias camadas) está marcado `deprecated` em `doc_classes/TileMap.xml` e sobrevive só por compatibilidade (`tile_map.cpp`, 1071 linhas; `TileMapLayer` guarda `tile_map_node` e `layer_index_in_tile_map_node` "for compatibility"). A nota do catálogo (linha 109) "4.3+ substituiu o nó TileMap por vários TileMapLayer" está correta no espírito, mas "substituiu" é forte: o nó ainda existe, só é obsoleto. O Forge deve ignorar `TileMap` e `CompatibilityTileData` (conversão do 3.x), que ocupam boa parte de `tile_set.cpp`.

---
## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

- **Cabeçalho (aviso de fidelidade) / seção TIL:** o aviso diz "sem conferência"; aqui as conferências pontuais abaixo. Os nomes da coluna "Godot" de TIL-04, 05, 07 e 11 são do Forge, não do Godot (ver cada item).
- **TIL-01 (TileSet: formas/layout):** correto na lista de formas (`TileSet::TileShape`: SQUARE, ISOMETRIC, HALF_OFFSET_SQUARE, HEXAGON) e em `tile_offset_axis`, `tile_size`, `uv_clipping`. Impreciso: "layout" tem **6 valores** (`TileLayout`: STACKED, STACKED_OFFSET, STAIRS_RIGHT, STAIRS_DOWN, DIAMOND_RIGHT, DIAMOND_DOWN) e só vale para as 3 formas "half-offset" (HALF_OFFSET_SQUARE, HEXAGON, ISOMETRIC). Em `TileSet::map_to_local` / `local_to_map` (`tile_set.cpp` l.1547/1620) as três formas são a **mesma matemática** com razão de sobreposição diferente (quadrado 1.0, hexágono 0.75, isométrico 0.5) × 2 eixos × 6 layouts = 12 ramos, mais o caso SQUARE. Isso é compacto (~230 linhas) e deve ser implementado como uma única função parametrizada, não como 4 formas.
- **TIL-02 (fontes):** `TileSetAtlasSource` tem `margins`, `separation`, `texture_region_size`, `use_texture_padding` (default true; cria uma textura com borda replicada, `padded_texture`/`_create_padded_image_texture`, para evitar sangramento ao amostrar). O catálogo diz "padding" sem distinguir: o padding é da textura de runtime, não um campo de layout. Faltam: tiles maiores que 1 célula (`size_in_atlas`), `texture_offset` por tile base, `get_runtime_texture`. IDs de fonte são inteiros esparsos (`next_source_id`, `source_ids`), não índices. `TileSetScenesCollectionSource` usa o **id da cena** como `alternative_tile` (`get_scene_tile_scene(c.alternative_tile)` em `_scenes_update_cell`), não como coordenada de atlas.
- **TIL-03 (dados por tile):** faltam `terrain_set`, `terrain`, peering bits (estão em TIL-07) e `probability` (presente). `flip_h/flip_v/transpose` de `TileData` são **propriedades do alternativo** e são diferentes dos *bits de transformação da célula* (`TileSetAtlasSource::TRANSFORM_FLIP_H = 1<<12`, `FLIP_V = 1<<13`, `TRANSPOSE = 1<<14`, armazenados dentro do `alternative_tile` da célula; `UNTRANSFORM_MASK`). O catálogo mistura os dois; são dois mecanismos combinados (XOR) em `TileMapLayer::compute_transformed_tile_dest_rect`. Consequência: id de alternativo útil < 4096.
- **TIL-04 ("TileData.layers"):** não existe `TileData.layers`. As *camadas* são definidas no **TileSet** (`add_physics_layer`, `add_navigation_layer`, `add_occlusion_layer`, `add_custom_data_layer`; structs `PhysicsLayer`, `NavigationLayer`, `OcclusionLayer`, `CustomDataLayer` em `tile_set.h`) e o **TileData** guarda os valores por índice de camada. Atrito/quique **não são do TileData**: vêm de `PhysicsMaterial` da camada de física do TileSet (`set_physics_layer_physics_material`). Faltam: `collision_layer`, `collision_mask`, `collision_priority` por camada; `constant_linear_velocity`/`constant_angular_velocity` por tile e camada; one-way **por polígono** com `one_way_margin`; múltiplos polígonos por camada; tipo (`Variant.Type`) e nome das camadas de dados customizados, com busca por nome (`get_custom_data`, `get_custom_data_by_layer_id`); `sdf_collision` e `light_mask` nas camadas de oclusão; `layers` (bitmask) nas camadas de navegação. Precisa ser dividido: definição de camada (TileSet) vs valor (TileData).
- **TIL-05 (`TileAnimation`):** não existe classe `TileAnimation`. A animação é por **tile base** em `TileSetAtlasSource` (`TileAlternativesData`: `animation_columns`, `animation_separation`, `animation_speed`, `animation_mode`, `animation_frames_durations`; API `set_tile_animation_*`). Modos: só `DEFAULT` e `RANDOM_START_TIMES`. Importante: a animação **não é avançada por CPU** nem causa rebuild; `TileMapLayer::draw_tile` emite um comando por quadro com `canvas_item_add_animation_slice(duration, slice_start, slice_end, offset)` e o renderer escolhe o quadro por tempo. O offset aleatório é um hash de `(posição local, instance_id)` (`RandomPCG`) calculado uma vez na construção do quadrante. O catálogo não diz isso e o F5.10 sugere tratar como feature de CPU.
- **TIL-06 (alternativos):** o id `0` é o tile base; alternativos criados têm `next_alternative_id` a partir de 1 (`TileAlternativesData`). Flips/transposição *por célula* não são alternativos criados: são bits do id. "cor, dados" OK (cada alternativo é um `TileData` completo).
- **TIL-07 (terrenos):** "TerrainSet + solver" sugere o solver no TileSet. Verificado: o solver está em **`TileMapLayer`** (`terrain_fill_constraints/connect/path/pattern`, `_get_best_terrain_pattern_for_constraints`, `TerrainConstraint`, `tile_map_layer.cpp` l.1841–2660); o TileSet só mantém o cache `per_terrain_pattern_tiles` (`_update_terrains_cache`, `tile_set.cpp` l.397) e `get_random_tile_from_terrains_pattern` (l.1412). Modos corretos (`TerrainMode`: MATCH_CORNERS_AND_SIDES, MATCH_CORNERS, MATCH_SIDES). O catálogo omite que são **16 vizinhos** (`CellNeighbor`, 8 lados + 8 cantos, válidos conforme forma e modo: `is_valid_terrain_peering_bit`) e os **3 modos de pintura do editor**: Connect, Path e **Pattern** (`SelectedType` em `tile_map_layer_editor.h` l.330; `terrain_fill_pattern`). TIL-10 só lista connect/path (correto para a API pública).
- **TIL-07/10 (não é um "solver"):** o algoritmo é **guloso e dependente de ordem**, sem backtracking: para cada célula de `p_to_replace`, pontua todos os `TerrainsPattern` do conjunto, `score += prioridade` de cada restrição violada, descarta padrões que alterariam bits sem restrição, escolhe o de menor pontuação e insere as restrições do padrão escolhido (prioridade 5) antes de seguir (`terrain_fill_constraints` l.2373). Prioridade 10 para o caminho pintado, 1 por padrão. Chamar de "solver que confere com casos conhecidos" (F5.11) é otimista: não há oráculo externo; o único oráculo é o próprio Godot.
- **TIL-08 (API de células):** OK. Faltam `get_cell_tile_data`, `is_cell_flipped_h/v`, `is_cell_transposed`, `fix_invalid_tiles`, `update_internals`, `tile_map_data` (ver §2). `get_used_cells_by_id` tem 3 filtros opcionais. Nota: `set_cell` com 2 de 3 argumentos inválidos é normalizado para "apagar" (`tile_map_layer.cpp` l.2769), e célula vazia some do mapa só após a atualização (`_internal_update` apaga `INVALID_SOURCE` da `dirty.cell_list`).
- **TIL-09 (coordenadas):** `map_to_local` devolve o **centro** da célula; `local_to_map` faz "smart floor" e testa dois triângulos de canto. `get_neighbor_cell`, `get_surrounding_cells` existem em `TileSet` *e* repassados em `TileMapLayer`. Faltam `map_pattern`/`get_pattern`/`set_pattern` (estão em TIL-11). Coordenadas serializadas são `int16` (ver §3).
- **TIL-11 (padrões):** `TileMapPattern` é `HashMap<Vector2i, TileMapCell>` + `size`; os padrões ficam guardados **no TileSet** (`add_pattern/get_pattern/remove_pattern`, `LocalVector<Ref<TileMapPattern>> patterns`), não só no mapa. `map_pattern` existe no TileSet porque colar em grades hex/half-offset precisa corrigir a paridade das linhas (`tile_set.cpp` l.2182). "Carimbo" ingênuo (deslocar por offset) **erra em mapas hexagonais e isométricos**.
- **TIL-12 (runtime update):** assinatura real em `TileMapLayer`: `_use_tile_data_runtime_update(coords) -> bool` e `_tile_data_runtime_update(coords, tile_data)` (sem argumento `layer`; a versão com `layer` é do `TileMap` legado). O mecanismo **duplica o `TileData` inteiro por célula** (`tile_data->duplicate()` em `_build_runtime_update_tile_data_for_cell`, l.1763) e o descarta no fim do ciclo. Faltam `notify_runtime_tile_data_update()` (reavalia tudo) e o virtual `_update_cells(coords, forced_cleanup)` (ponto de extensão de subsistemas). Prioridade P2 do catálogo é razoável, mas a implementação não deve copiar a cópia-por-célula.
- **TIL-13 (renderização):** três imprecisões.
  1. "uma camada = poucos draw calls": falso como regra. O Godot cria **um `CanvasItem` por quadrante** e **um novo `CanvasItem` a cada mudança de `material` ou `z_index`** dentro do quadrante (`_rendering_update`, l.329–356). Dentro de cada item, **cada tile é um comando** `draw_rect_region`; o batching de draw calls é feito pelo renderer de canvas, não pelo tilemap.
  2. "culling": o tilemap **não faz culling por tile**. O culling é do renderer sobre o retângulo do `CanvasItem` do quadrante. Daí o tamanho do quadrante importar.
  3. `rendering_quadrant_size` default **16** células e é **ignorado com `y_sort_enabled`**: com y-sort, o quadrante é definido por `quadrant_coords = Vector2i(canvas_items_position * 100)` com `canvas_items_position = (0, map_to_local(coords).y + tile.y_sort_origin + layer.y_sort_origin)`, ou seja, **um quadrante por linha Y distinta**, para intercalar a ordem com nós irmãos (l.526–560). Também existem `x_draw_order_reversed` e `y_sort_origin` na camada.
- **TIL-14 (física):** nomes dos campos corretos (`collision_enabled`, `collision_visibility_mode`, `use_kinematic_bodies`). Falta `physics_quadrant_size` (default 16) e o fato central: colisores são **corpos estáticos (ou cinemáticos) por quadrante e por "chave de corpo"** `(camada de física, velocidade linear, velocidade angular, one_way, margem, y_origin se one-way)` (`PhysicsQuadrant::PhysicsBodyKey`), com os polígonos das células **unidos (`Geometry2D::merge_many_polygons`, Clipper) e re-decompostos em convexos (`decompose_many_polygons_in_convex`)** (`_physics_update` l.929–936). Não é "um collider por tile" nem "um por chunk" simples. O corpo recebe a transformação global da camada e a segue. `get_coords_for_body_rid`/`has_body_rid` mapeiam o RID do corpo de volta à célula.
- **TIL-15 (navegação):** regiões de navegação são por **célula** (`CellData::navigation_regions`), não fundidas por quadrante; `navigation_enabled`, `navigation_visibility_mode`, `set_navigation_map` existem. P2 ok.
- **TIL-16 (oclusão):** por célula e por polígono (`CellData::occluders`), `canvas_light_occluder`. P3 ok. Depende de luz 2D (LIT) que o Forge adiou.
- **TIL-17 (camadas):** `TileMapLayer` usa **`self_modulate`** (não `modulate`) para aplicar a cor aos quadrantes (`rs->canvas_item_set_self_modulate(ci, layer_modulate)`); `modulate` do pai se propaga pelo canvas. `z_index`/`y_sort_enabled` vêm de `CanvasItem`. Também há `enabled`, `light_mask`, `texture_filter/repeat` por camada, `highlight_mode` (editor).
- **TIL-18 (Tiled/LDtk):** correto que não é nativo (não há importador no módulo). Nenhuma objeção; mas ver §4 (dependências).
- **TIL-19 (editor):** lista razoável para o modo Tiles (verificado em `tile_map_layer_editor.h`: `DRAG_TYPE_SELECT/MOVE/PAINT/LINE/RECT/BUCKET/PICK/CLIPBOARD_PASTE`, rotações/flip `TRANSFORM_ROTATE_LEFT/RIGHT/FLIP_H/FLIP_V`). O modo Terrenos tem PAINT/LINE/RECT/BUCKET/PICK. Falta: **o editor de TileSet** (que é maior que o de mapa): editor de fonte de atlas (criar tiles, redimensionar, animação, alternativos), editores de dados por tile (`tile_data_editors.cpp`, 3068 linhas: polígonos de colisão/navegação/oclusão, bits de terreno, dados customizados), fusão de atlas, gerenciador de proxies. Veja §5.
- **EDT-16:** idem; "Editor de TileSet e TileMap" é tratado como um item só, quando são duas ferramentas de tamanhos muito diferentes.

---
## 2. ITENS FALTANDO (features reais do tilemap que o catálogo não tem)

Caminhos relativos a `/Users/luan/Documents/GitHub/godot/modules/tilemap/`.

| Nome | O que faz | Prio. sugerida | Fonte |
|---|---|---|---|
| Formato de serialização da camada (`tile_map_data`) | 2 bytes de versão + 12 bytes/célula (x,y,source,atlas_x,atlas_y,alternativo em `int16`). Limita coordenadas e ids a 16 bits | **MVP** (decidir o formato do `.forge.json`: ver §3) | `tile_map_layer.cpp` l.3207–3290; `TileMapLayerDataFormat` |
| Tiles multi-célula no atlas (`size_in_atlas`) e `texture_offset` | Tile que ocupa NxM células do atlas; `_coords_mapping_cache` resolve qualquer célula para o tile dono | MVP (sprites grandes, árvores) | `tile_set.h` `TileAlternativesData`, `TileSetAtlasSource` |
| Padding de textura do atlas (`use_texture_padding`) | Evita sangria de borda ao filtrar/escalar; textura extra em runtime | MVP (bug visual clássico, no Metal também) | `tile_set.h` `padded_texture`; `TileSetAtlasSource.xml` |
| Bits de transformação de célula (flip/transpose no `alternative_tile`) | Girar/espelhar por célula sem criar alternativo; vale para física também (`transformed_shapes`) | **MVP** | `tile_set.h` `TransformBits`, `UNTRANSFORM_MASK`; `compute_transformed_tile_dest_rect` |
| `y_sort_origin` (camada e tile) e `x_draw_order_reversed` | Ordem de desenho para top-down/isométrico; quadrante por linha | P1 (acompanha XFM-04) | `tile_map_layer.cpp` l.526; `TileMapLayer.xml` |
| `Material` e `z_index` por tile dividem o `CanvasItem` | Custo real de ter material/z por tile; precisa de "runs" na ordem de desenho | P1 | `_rendering_update` l.329 |
| `physics_quadrant_size`, fusão/decomposição de polígonos, `PhysicsBodyKey` | Ver TIL-14 | P1 | `tile_map_layer.h` l.206–260 |
| `collision_priority`, velocidades constantes, one-way margin | Plataformas rolantes (esteira) e one-way por polígono | P1 | `TileData.xml`, `TileSet.xml` |
| Proxies de tile (`source/coords/alternative_level_tile_proxy`, `map_tile_proxy`, `cleanup_invalid_tile_proxies`) | Redirecionam ids antigos para novos ao reorganizar atlas, sem reescrever mapas | P2 (quase indispensável para evolução do formato) | `tile_set.h` l.~`source_level_proxies`; `TileSet.xml` |
| Padrões guardados no TileSet + `map_pattern` | Ver TIL-11 | P2 | `tile_set.cpp` l.1380, 2182 |
| `get_cell_tile_data`, `is_cell_flipped_*`, `fix_invalid_tiles` | Consultas usadas por todo jogo com tilemap (ex.: ler dado customizado do chão) | **MVP** (`get_cell_tile_data` com custom data é o uso mais comum) | `TileMapLayer.xml` |
| `get_coords_for_body_rid` / `has_body_rid` | Dado o corpo colidido, descobrir a célula atingida (ler dado do tile atingido) | P1 | `tile_map_layer.cpp` (`bodies_coords`) |
| `update_internals`, atualização adiada | Todas as mudanças são agrupadas e aplicadas no fim do quadro (`call_deferred`); `update_internals` força | MVP (como conceito: "sujo então reconstrói no fim do quadro") | `_queue_internal_update`, l.2028 |
| `notify_runtime_tile_data_update`, `_update_cells` | Ver TIL-12 | P2 | `tile_map_layer.cpp` l.1725–1840 |
| Cenas-tile com transformação por alternativo | Flip/rotação aplicados à cena instanciada (`_set_scene_transform_with_alternative`) e a cena é filha da camada, não do mundo | P2 | l.1700–1720 |
| Modos de visibilidade de debug e `highlight_mode` | `collision_visibility_mode`/`navigation_visibility_mode` (DEFAULT/FORCE_SHOW/FORCE_HIDE), realce de camadas acima/abaixo no editor | P2 | `tile_map_layer.h` `DebugVisibilityMode`, `HighlightMode` |
| Editor de TileSet (atlas, dados por tile, fusão de atlas, proxies) | Ver §5 | P1 (sem ele não há como autoria) | `editor/*` |
| Terreno no modo "Pattern" (`terrain_fill_pattern`) | Pintar um padrão de terreno específico (escolhido no painel) | P1 (com TIL-07) | `tile_map_layer.cpp` l.2595 |
| Semente determinística para escolha aleatória de tile de terreno | O Godot usa `Math::random` (não determinístico) em `get_random_tile_from_terrains_pattern`; o Forge deve usar RNG com semente | P1 (requisito do Forge, não do Godot) | `tile_set.cpp` l.1434 |
| Conversão de TileMap/TileSet do 3.x | Legado | FORA | `tile_set.compat.inc`, `CompatibilityTileData` |

---
## 3. LIÇÕES DE ARQUITETURA

### 3.1 Estrutura de dados [V]
- **TileSet** (`Resource`): `sources: HashMap<int, Ref<TileSetSource>>` (ids esparsos), listas de camadas (física, navegação, oclusão, dados customizados), `terrain_sets` (modo + terrenos nomeados/coloridos), `patterns`, proxies, e tamanho/forma/layout. Toda mudança de camada é propagada a todas as fontes (`add_physics_layer` etc. são virtuais em `TileSetSource`) porque **cada `TileData` guarda vetores indexados pelo índice de camada** (`physics`, `occluders`, `navigation`, `custom_data`).
- **TileSetAtlasSource**: `HashMap<Vector2i, TileAlternativesData>`; cada tile base tem animação + `HashMap<int, TileData*> alternatives`. `TileData` (`tile_set.h` l.849+) é um objeto pesado (polígonos, materiais, `Variant`s) **por alternativo**, no heap.
- **Célula**: `union TileMapCell { int16 source_id, coord_x, coord_y, alternative_tile }` = **8 bytes** (`_u64t`). O mapa é `HashMap<Vector2i, CellData>` em `TileMapLayer` (**esparso, sem chunks de dados**). `CellData` é muito maior que a célula: coords(8) + célula(8) + 5 `SelfList` (debug, rendering, physics, dirty, …) + `Ref<RenderingQuadrant>`/`Ref<PhysicsQuadrant>` + `LocalVector` de occluders e de regiões de navegação + `String scene` + ponteiro de runtime data. **[I]** Estimo 200+ bytes por célula no heap, mais overhead do HashMap; é a estrutura mais cara do módulo e explica por que mapas enormes consomem muita RAM no Godot. Em disco são 12 bytes/célula.
- **Quadrantes são índices sobre células, não contêineres de dados.** `RenderingQuadrant`/`PhysicsQuadrant` guardam `SelfList<CellData>::List` (lista intrusiva), `canvas_items`/`bodies`. Há **três partições independentes** da mesma camada: renderização (16, ou por linha Y com y-sort), física (16) e debug (16, constante `TILE_MAP_DEBUG_QUADRANT_SIZE`).

### 3.2 Invalidação e atualização incremental [V]
- `set_cell` grava a célula, a coloca na **`dirty.cell_list`** (lista intrusiva, sem duplicar) e chama `_queue_internal_update()` (`call_deferred`, uma vez por quadro). Nada é reconstruído na hora.
- `_internal_update` executa, em ordem: `_build_runtime_update_tile_data` → `_update_cells_callback` → `_rendering_update` → `_physics_update` → `_navigation_update` → `_scenes_update` → `_debug_update` → `_clear_runtime_update_tile_data`; depois zera os `dirty.flags[]` e remove da ttabela as células `INVALID_SOURCE` da lista suja.
- **Dois níveis de sujeira:** (a) `dirty.flags[DIRTY_FLAGS_*]` (~28 flags de camada: tile_set, y_sort, quadrant_size, collision_enabled, modulate, visibility, in_tree…), (b) `dirty.cell_list` (células). Cada subsistema decide: se mudou algo que altera a **forma** dos quadrantes (`DIRTY_FLAGS_TILE_SET`, y-sort, tamanho do quadrante) → libera e refaz **tudo**; se não → para cada célula suja, `_*_quadrants_update_cell` move a célula para o quadrante certo e põe o(s) quadrante(s) (antigo e novo) na lista de quadrantes sujos; só esses quadrantes são refeitos **do zero** (liberam os `CanvasItem`s, reordenam as células e redesenham todos os tiles do quadrante). Ou seja: **granularidade de reconstrução = quadrante inteiro**, não célula.
- Depois de reconstruir, reatribui `canvas_item_set_draw_index` ordenando os quadrantes por posição local (y, depois x decrescente) para manter a ordem global.
- Limpeza forçada (`_rendering_was_cleaned_up` etc.) ao sair da árvore/ficar invisível: libera tudo e refaz na volta. O Forge deve evitar esse padrão "destrói ao esconder" se tiver custo de rebuild alto.

### 3.3 Solver de terrenos [V]
- Dados: cada `TileData` com `terrain_set >= 0` define um `TerrainsPattern` = `{terrain central, bits[16]}`. O `TileSet` indexa `padrão → conjunto de células-tile` (com o padrão "vazio" incluído) em `per_terrain_pattern_tiles`.
- Restrições (`TerrainConstraint`): (célula base, bit de vizinhança 0..15 ou centro, terreno, prioridade). Cantos e lados são **compartilhados entre células vizinhas** (`get_overlapping_coords_and_peering_bits`), o que permite comparar bits de células diferentes por igualdade de restrição (`operator<` ordena por célula base e bit).
- `connect`: células pintadas + vizinhos ("podem ser modificadas"), restrições prio 10 para centro e bits que conectam, mais restrições extraídas das células existentes fora do conjunto (`_get_terrain_constraints_from_painted_cells_list`); depois o preenchimento guloso acima. `path` é semelhante com conexão só entre células consecutivas do caminho. O resultado é um mapa `coords → padrão`; só depois `set_cells_terrain_*` escolhe um tile aleatório ponderado por `probability` e chama `set_cell`.
- **Importante:** `set_cell` **não** reavalia terrenos; o auto-ajuste dos vizinhos só acontece via `set_cells_terrain_connect/path` (e no editor). Portanto autotile em runtime é chamada explícita.
- Adotar: TerrainsPattern como chave hashável (16 inteiros pequenos), restrições como estrutura ordenada, pontuação com prioridades. Evitar: `RBSet` de pares de padrão (lento), aleatoriedade global. Como é guloso e dependente de ordem, **a ordem de `p_to_replace` precisa ser idêntica à do Godot** (lista `can_modify_list` construída na ordem inversa do array pintado + vizinhos) para resultados iguais. **[I]** Para "paridade", a única forma de testar é gerar fixtures rodando o Godot (headless) e comparar o mapa `coords → (source, atlas, alt)` para cenários pequenos.

### 3.4 Interação com o renderer [V]
Godot não tem um "tilemap renderer": só produz `CanvasItem`s com comandos `draw_rect_region`. Isso significa que no Forge+Metal há **liberdade** (e obrigação) de desenhar melhor: por exemplo, **um buffer de instâncias por chunk** (posição, região do atlas, cor, flags) e um draw instanciado por (textura, material, z), em vez de replicar o modelo do Godot.

### 3.5 O que o Forge (ECS + Swift + Metal) deve adotar / evitar
**Adotar**
1. `TileMapCell` de 8 bytes (ou 8+ bytes com ids maiores). Guardar células em **chunks densos** (ex.: 16×16 ou 32×32 células, arrays planos) com `HashMap<ChunkCoord, Chunk>` externo, em vez de hash por célula: muito menos memória e cache melhor (**[I]** design recomendado, não existe no Godot).
2. Sujeira em dois níveis (flags de camada + lista/conjunto de chunks sujos) e **reconstrução por chunk** no fim do quadro, como o Godot faz por quadrante. O Forge pode usar um componente marcador `TilemapDirty` + sistema.
3. Separar **definição** (TileSet, imutável em runtime, compartilhado por muitas camadas) de **instância** (camada = componente com células). ECS natural: `TileSet` como recurso/asset, `TileMapLayer` como componente.
4. Partições independentes de renderização e física (tamanhos próprios), como o Godot.
5. Animação de tile no GPU (tempo + índice do primeiro quadro + nº de quadros + duração por instância), sem rebuild.
6. Transformações por bits no id da célula.
7. Mesma função de conversão hex/iso parametrizada por (overlap, eixo, layout).
8. Física: fundir retângulos/polígonos adjacentes por (camada, one-way, velocidade); ver riscos em §4.

**Evitar**
- Objeto `TileData` por alternativo com `Variant`s e `Ref`s (custo e complexidade). Preferir structs `Sendable` imutáveis em arrays contíguos e uma tabela de "custom data" tipada.
- Cópia de `TileData` por célula para runtime update: preferir uma tabela de **override por célula** (dicionário `coords → TileOverride`) consultada no desenho/física.
- Cena-como-filha-da-camada para tiles-cena (nós); no Forge é entidade com `Parent` apontando para a camada.
- `TileMap` multicamada, proxies de compat 3.x, `CompatibilityTileData`.
- Serializar células com `int16` sem necessidade: o limite ±32767 do Godot é um artefato do formato. No `.forge.json`, usar diffs legíveis (ex.: por chunk, linhas de células) e ids de 32 bits; isso afeta o diff no git (requisito do PLANO 1.2).

### 3.6 Menor fatia de tilemap para o MVP (3.8) [opinião baseada em complexidade medida]
**Entra no 3.8:**
- TileSet com **uma ou mais fontes de atlas em grade** (`margins`, `separation`, `texture_region_size`, padding da textura), tile base + flips de célula; sem alternativos criados.
- Forma **SQUARE** (e a função `map_to_local/local_to_map` já parametrizada; iso/half-offset/hex só com testes, se o sprint permitir — custo pequeno: ~230 linhas do Godot). `get_neighbor_cell`/`get_surrounding_cells` para SQUARE.
- Camada: `set_cell/erase_cell/clear/get_cell_*/get_used_cells/get_used_rect`, `modulate`, `z_index`, chunk de renderização, atualização suja por chunk, culling por chunk pela câmera, ordem de camadas.
- `get_cell_tile_data` com **custom data tipado** (dado customizado é o uso #1 em jogos reais; é só uma tabela por tile).
- `tile_map_data` no `.forge.json` e importação do `SKTileMapNode` (2.6) sobre o mesmo modelo.
**Fica para depois (ordem sugerida):** colisão (polígonos por tile + fusão) → animação de tile (GPU) → alternativos → y-sort de tiles (depende de XFM-04) → terrenos (tabela de padrões + solver guloso) → importador Tiled → padrões → tiles-cena → navegação → oclusão → runtime update hook. Iso/hex: baixo custo matemático, mas exigem desenho na ordem correta (iso: y-sort obrigatório na prática) e terrenos para hex têm polígonos de bits próprios (`_get_half_offset_*_terrain_peering_bit_polygon`), portanto hex/iso completos ficam para junto do editor.

---
## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA

- **F1.17 (colisão de tilemap, Onda 1) depende de dados que só nascem em F5.10 (Onda 5).** F1.17 diz "TIL-14, parte de TIL-04", mas TIL-04 (polígonos de colisão por tile, camadas de física no TileSet) só é entregue em F5.10, cujo "depende de" é apenas `3.8`. 3.8 não tem dados de colisão por tile. Logo F1.17 precisa de um **modelo de TileSet com camadas de física e polígonos** que nenhuma feature anterior cria. Correção: puxar a parte "camada de física + polígonos no TileData + PhysicsMaterial" de F5.10 para uma feature nova (F1.17a) antes de F1.17, ou mover F1.17 para depois de F5.10. Justificativa [V]: `_physics_update` lê `tile_data->get_collision_polygons_count(layer)` etc.
- **F1.17 subestima a fusão de polígonos.** O Godot une polígonos por quadrante com Clipper e re-decompõe em convexos (`Geometry2D::merge_many_polygons`, `decompose_many_polygons_in_convex`). Isso não está em F1.08 (formas) nem no PLANO. Sem fusão, pisos de tiles produzem **"ghost collisions"** nas emendas (**[I]**: problema conhecido em motores de física com vários retângulos alinhados; relevante para `move_and_slide`). Precisa de uma feature de geometria (união/decomposição) com dependência explícita, ou de uma estratégia alternativa (fusão de retângulos em varredura, suficiente para tiles quadrados), decidida no spike S6 (Box2D vs própria).
- **F1.17 e Box2D (nota do roadmap, l.64):** se o motor for Box2D, chain shapes podem servir para contornos; deve constar no F1.17.
- **F5.10 (L) agrupa três coisas independentes** (TIL-04 dados/camadas; TIL-05 animação; TIL-06 alternativos) e é pré-requisito de F5.11, F5.12, F5.13, F5.17 e F8.02. **F5.11 (terrenos) não precisa de física, navegação nem animação**; só de `terrain_set/terrain/peering bits` e `probability` e de alternativos (o cache de terrenos indexa alternativos). Sugestão: F5.10a = modelo TileSet completo (camadas + dados customizados + alternativos), F5.10b = animação GPU, F5.10c = navegação. F5.11 depende só de F5.10a; F8.02 depende de F5.10c.
- **F5.13 (Tiled/LDtk) está mal posicionada.** Depende de F5.10, mas um importador Tiled útil precisa também de: (a) flips/transposição em bits de célula, (b) animação de tile (F5.10), (c) **camadas de objetos** e colisões definidas no editor Tiled → F1.17/F1.13 (StaticBody) e, dependendo da forma do mapa, (d) iso/hex/staggered (TIL-09 completo, que o catálogo marca MVP mas o 3.8 não cita), (e) mapas "infinitos" em chunks (espera-se formato de camada que suporte coordenadas grandes), (f) `AssetID`/importador (F5.08, protocolo de importadores; F5.13 não depende dele!). Falta `F5.08` em "depende de". Também concorre com **2.6 (SKTileMapNode)**, que é a primeira produtora de dados de tilemap.
- **PLANO 2.6 (importador SKTileMapNode, Fase 2) precede 3.8 (Tilemap, Fase 3) e o schema de componente `Tilemap` não é definido em nenhuma etapa da Fase 1** (1.3 define o registro; nada lista `Tilemap`/`TileSet`). O importador 2.6 e as fixtures de 2.0 ("tilemap") precisam do schema do componente/asset de TileSet antes. Correção: definir o schema `Tilemap`/`TileSet` (dados, não runtime) na Fase 1 ou mover 2.6 para depois de 3.8. Também: SKTileMapNode tem `SKTileGroup`/regras de adjacência (autotile) que mapeiam para TIL-07; sem terrenos (F5.11), 2.6 só pode converter células já resolvidas.
- **3.8 "um draw call por camada" é inatingível como requisito.** Com várias fontes (texturas), material/z por tile ou y-sort haverá mais de um. Reescrever como "nº de draw calls = nº de (textura, material, z) por camada visível; benchmark com N mil células". **[V]** no Godot os itens se dividem por material/z_index.
- **Y-sort de tiles não está atribuído.** XFM-04 vira F2.13 (depende de 3.5) e trata sprites; TIL-13 cita y-sort de tiles, mas 3.8 e F2.13 não o ligam. O y-sort do Godot exige que tiles de uma linha Y sejam ordenados **junto com os sprites** (quadrante por linha). O 3.5 ordena "por z e textura", o que conflita com a ordenação por Y entre tiles e sprites. Precisa de chave de ordenação única (z, y-sort, textura) no renderer; definir em 3.5/3.8 e não em F2.13.
- **6.8 (editor de tilemap, "pincel, balde, camadas") vs trilha de editor (ROADMAP §4: depende de F5.10 e F5.11).** Duas datas conflitantes. Além disso 6.8 não inclui **autoria de TileSet** (fatiar atlas, polígonos, custom data, terrenos). Sem isso o MVP só funcionaria com TileSets escritos à mão em JSON. Sugestão: 6.8a = editor de mapa (pincel/retângulo/balde/conta-gotas/borracha + seleção/copiar), 6.8b = editor de TileSet básico (grade do atlas), 6.8c = terrenos/dados avançados após F5.11.
- **F5.12 (padrões + runtime update)** mistura duas features sem relação; padrões (P2) dependem só de 3.8 + hex/iso `map_pattern`; o hook de runtime (P2) depende de um mecanismo de override por célula. Separar.
- **F5.17 (tiles como cenas, M)** depende de 1.5 (prefab) mas também de alternativos (id da cena = alternativo) e de uma política de ciclo de vida (instanciar/destruir por célula suja). OK como P2, mas o estimado M é curto se forem muitas instâncias (**[I]**).
- **TIL-09 "MVP" vs 3.8:** o catálogo marca `TIL-09` (incluindo "formas iso/hex") como MVP, mas o PLANO 3.8 não cita; definir explicitamente se iso/hex entram no MVP.
- **Nenhuma etapa cobre `TIL-01` layout/`uv_clipping` nem `TIL-02` padding**, ambos marcados MVP.

---
## 5. ESFORÇO (evidência de tamanho)

`wc -l` em `/Users/luan/Documents/GitHub/godot/modules/tilemap/` [V]:

| Arquivo | Linhas |
|---|---|
| `tile_set.cpp` | 7200 |
| `tile_set.h` | 1044 |
| `tile_map_layer.cpp` | 3917 |
| `tile_map_layer.h` | 661 |
| `tile_map.cpp` (legado, não portar) | 1071 |
| `tile_map.h` (legado) | 267 |
| **Runtime (sem legado)** | **~12 800** (12 822 = 7200+1044+3917+661) |
| `editor/tile_map_layer_editor.cpp` | 4712 |
| `editor/tile_set_atlas_source_editor.cpp` | 3073 |
| `editor/tile_data_editors.cpp` | 3068 |
| `editor/tile_set_editor.cpp` | 1077 |
| `editor/tile_atlas_view.cpp` | 805 |
| `editor/tile_set_scenes_collection_source_editor.cpp` | 593 |
| `editor/tiles_editor_plugin.cpp` | 580 |
| `editor/tile_proxies_manager_dialog.cpp` | 502 |
| `editor/atlas_merging_dialog.cpp` | 424 |
| **Editor (.cpp)** | **~14 800** |
| `doc_classes/*.xml` (8 classes) | ~2 650 |

Trechos relevantes dentro do runtime [V, por intervalos de linha]: conversão de coordenadas iso/hex/half-offset ~`tile_set.cpp` l.1547–1780 (~230 linhas); vizinhança (`get_neighbor_cell`, l.1820–2150, ~330 linhas); solver de terrenos em `tile_map_layer.cpp` ~l.1841–2000 e 2373–2660 (~450 linhas) + cache no TileSet; subsistema de renderização ~l.229–710 (~480), física ~l.755–1290 (~530, mais ~250 só para debug), navegação ~l.1292–1565, cenas ~l.1568–1720.

**Onde o Forge subestimou** (tamanhos S≤3 dias, M≤1 semana, L 2–3 semanas, XL>3 semanas, conforme ROADMAP §1):

| Item | Forge | Minha estimativa | Motivo |
|---|---|---|---|
| 3.8 Tilemap (PLANO) | sem tamanho (uma linha) | **L** para a fatia mínima de §3.6 | chunks de dados + chunk de render + dirty + culling + custom data + formato JSON + testes |
| F1.17 Colisão de tilemap | M | **L** (talvez XL sem fusão de polígonos pronta) | fusão/decomposição, transformação por flip, atualização incremental por chunk, one-way, materiais, mapeamento corpo→célula |
| F5.10 Dados/animação/alternativos | L | **XL** como escrito; **L+M+M** se dividido | `tile_set.cpp` tem 7200 linhas, parte considerável dos dados por tile/camadas |
| F5.11 Terrenos | L | L, mas **com risco alto** | paridade exata depende de reproduzir o guloso dependente de ordem; sem oráculo; peering bits de 3 formas × 3 modos |
| F5.13 Tiled + LDtk | L | **XL** | dois formatos, mapas infinitos, camadas de objetos, flips, animações, tilesets externos, terrenos do Tiled (wang) ≠ terrenos do Godot; relatório |
| F5.12 Padrões + runtime | M | M + S | ok se separado |
| F5.17 Tiles-cena | M | M–L | ciclo de vida por célula |
| 6.8 Editor de tilemap | 1 linha | **XL** (mapa) + **XL** (TileSet) | 14 800 linhas de editor no Godot; só o editor de mapa (4712 linhas) tem Tiles + Terrains + Patterns, undo/redo e preview |
| 2.6 SKTileMapNode | 1 linha | M | depende de schema e de regras de adjacência |

Observação final de risco **[I]**: o roadmap trata o tilemap como vários itens L independentes; na verdade `TileSet` é o núcleo acoplado (camadas × fontes × dados × terrenos × proxies), e a divisão por dependência correta é "modelo de TileSet" → (física | animação | navegação | terrenos) → importadores → editores.
