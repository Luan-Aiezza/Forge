# Revisão técnica: Física 2D (PHY-01…24, F1.08–F1.19, F3.xx) contra o código real do Godot 4.8-dev

Legenda: [V] = verificado lendo o código/`wc -l` em /Users/luan/Documents/GitHub/godot; [I] = inferência ou conhecimento de memória (não conferido no repositório).
Nada foi alterado no Forge nem no Godot.

Fato prévio [V]: o Godot NÃO tem Box2D nem nenhum backend 2D alternativo. `grep -i box2d` não acha nada; `modules/` tem `godot_physics_2d`, `godot_physics_3d` e `jolt_physics` (Jolt é só 3D). O único backend 2D é `godot_physics_2d`, registrado via `PhysicsServer2DManager::register_server("GodotPhysics2D", ...)` + `set_default_server` (`modules/godot_physics_2d/register_types.cpp`). Logo, "paridade de comportamento com o Godot" só é verificável contra o GodotPhysics2D, nunca contra Box2D.

---
## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**PHY-01 (Passo de física)**
- "jitter fix" não é da física: é `Engine::physics_jitter_fix` aplicado no cálculo de passos de `Main::iteration` (`main/main.cpp` ~2236, ~4982). Default 0.5. O limite `physics/common/max_physics_steps_per_frame` existe (default 8, `main.cpp:2235`). [V]
- "iterações do solver" é `physics/2d/solver/solver_iterations` (default 16) [V], mas a ordem real do passo é relevante e não aparece (ver seção 3).

**PHY-02 (Tipos de corpo)**
- `KinematicBody` não existe no Godot 4. Existem, no servidor, `BODY_MODE_STATIC, KINEMATIC, RIGID, RIGID_LINEAR` (`servers/physics_2d/physics_server_2d_enums.h`). Nós: `StaticBody2D`, `AnimatableBody2D`, `CharacterBody2D`, `RigidBody2D`, todos sob `PhysicsBody2D`; `CharacterBody2D` e `AnimatableBody2D` usam modo KINEMATIC. `lock_rotation` do RigidBody2D usa `RIGID_LINEAR`. [V]
- `sync_to_physics` de `AnimatableBody2D` é correto, mas incompatível com `move_and_collide` (erro em `PhysicsBody2D::move_and_collide`, `physics_body_2d.cpp:75`). [V]
- Falta a base `PhysicsBody2D` (`get_gravity`, `test_move`, `add/remove_collision_exception_with`, `get_collision_exceptions`). [V]

**PHY-03 (RigidBody)**
- `linear_damp_mode`/`angular_damp_mode` são `Combine/Replace` — o catálogo diz corretamente, mas o default de damp vem de `physics/2d/default_linear_damp` (0.1) e `default_angular_damp` (1.0). [V]
- Faltam `custom_integrator`, `center_of_mass` (vetor; `center_of_mass_mode` sozinho não basta), `physics_material_override`, `get_colliding_bodies()`, `get_contact_count()`, `set_axis_velocity()`. [V, `rigid_body_2d.cpp:753-781`]
- Damping NÃO é exponencial: `linear_velocity *= max(0, 1 - dt*damp)` e vem ANTES de somar a força (`godot_body_2d.cpp` ~575-590). Box2D usa `1/(1+dt*damp)`. Trap de paridade. [V]
- `continuous_cd`: CCD de Godot só vale para RigidBody e só com modo CAST_RAY ou CAST_SHAPE (`godot_body_pair_2d.cpp:164-310`, `_test_ccd`); não é CCD geral.

**PHY-05 (sinais do RigidBody)**: `body_entered/exited` do RigidBody só disparam com `contact_monitor = true` E `max_contacts_reported > 0` (o catálogo lista as duas propriedades em PHY-03 mas não a dependência). [V, `godot_body_pair_2d.cpp:262-265`]

**PHY-06/07 (CharacterBody2D)**
- Defaults que o catálogo não dá e que definem o "feel" [V, `character_body_2d.h:115-127`]: `safe_margin=0.08`, `max_slides=4`, `floor_max_angle=45°`, `floor_snap_length=1`, `wall_min_slide_angle=15°`, `up_direction=(0,-1)`, `floor_stop_on_slope=true`, `floor_constant_speed=false`, `floor_block_on_wall=true`, `slide_on_ceiling=true`.
- Faltam `get_floor_angle`, `get_last_slide_collision`, `get_platform_velocity` (listado), e que `move_and_slide` usa `velocity` interno e ajusta `velocity` no fim (zera componente contra chão, soma velocidade da plataforma ao sair) — ver lições.
- `floor_block_on_wall`/`slide_on_ceiling` existem, OK. `move_and_slide` chama `get_physics_process_delta_time()` ou `get_process_delta_time()` conforme `Engine::is_in_physics_frame()` (`character_body_2d.cpp:47`); o Forge precisa decidir o `dt`. [V]

**PHY-08 (plataformas)**: `platform_floor_layers`/`platform_wall_layers` são máscaras de camadas que *excluem* plataformas do carregamento (o nome do setter é `p_exclude_layers`; `excluded = (layers & platform_layer) == 0`, `character_body_2d.cpp:55-60`). Default = todas. O catálogo não diz isso. [V]

**PHY-09 (move_and_collide)**
- Assinatura pública: `move_and_collide(motion, test_only=false, safe_margin=0.08, recovery_as_collision=false)`; o parâmetro interno `cancel_sliding` NÃO é exposto mas é essencial (`PhysicsBody2D::move_and_collide`, `physics_body_2d.cpp:74-126`). O catálogo omite o "cancel sliding" (restaura a direção do movimento original após a recuperação). [V]
- `KinematicCollision2D` também tem `local_shape`, `collider_id`, `collider_rid`, `collider_shape`, `collider_shape_index`, `get_angle(up_direction)` (default (0,-1)). O catálogo cobre só parte. [V, `kinematic_collision_2d.cpp:108-120`]
- Falta `test_move(from, motion, collision, safe_margin, recovery_as_collision)` em `PhysicsBody2D`. [V]

**PHY-10 (Area2D) — o erro mais concreto**
- NÃO existe uma única propriedade `space_override`. São três independentes: `gravity_space_override`, `linear_damp_space_override`, `angular_damp_space_override` (enum Disabled/Combine/Combine-Replace/Replace/Replace-Combine) [V, `area_2d.cpp:646-658`]. Também: `gravity_point` (bool), `gravity_point_center` (Vector2), `gravity_point_unit_distance`, `gravity_direction`, `gravity`, `audio_bus_override` + `audio_bus_name`, `priority`.
- `get_overlapping_*` só funciona se `monitoring`; `monitorable` só afeta ser visto por *outras* áreas. [V nos sinais; semântica em `godot_area_pair_2d.cpp:135`]
- O catálogo lista "body/area_entered" mas a semântica real: sinais vêm de callbacks do servidor processados no fim do passo (area-pair constraint), não de teste imediato.

**PHY-11 (Formas)**
- `CapsuleShape2D` tem `radius`, `height` e `mid_height` [V]. `WorldBoundaryShape2D`: `normal`, `distance`. `SeparationRayShape2D`: `length`, `slide_on_slope`. `ConvexPolygonShape2D.points`; `ConcavePolygonShape2D.segments` (não triângulos) [V].
- Falta `Shape2D.custom_solver_bias` [V, `shape_2d.cpp:110`].
- "ConcavePolygon (só estático)" é impreciso: concavo não colide com concavo no SAT (`is_concave`, `godot_shape_2d.h:472`), e o Godot não impede o uso em RigidBody; o resultado é que corpos dinâmicos com concavo não funcionam bem. Tratar como "só estático" é uma restrição aceitável, mas é escolha do Forge, não regra do motor. [V parcial, I para o comportamento]
- Falta dizer que `WorldBoundary` e `SeparationRay` são formas de primeira classe com casos especiais em `godot_collision_solver_2d.cpp`/`sat.cpp`. [V]

**PHY-12 (CollisionShape/Polygon)**
- Falta `one_way_collision_direction` (Vector2) em `CollisionShape2D` e `CollisionPolygon2D` [V, `collision_shape_2d.cpp:320`, `collision_polygon_2d.cpp:339`]. One-way em Godot 4 NÃO é mais só "para cima": a direção é configurável.
- `one_way_collision_margin` é mesmo usado como `valid_depth = MAX(owc_margin, margin)` em `test_body_motion` e, para plataformas móveis, aumentado pelo deslocamento (`godot_space_2d.cpp` ~634-647). [V]
- One-way só funciona para formas que `allows_one_way_collision()`; formas que não permitem (ex.: concave/world boundary?) — não verifiquei quais. [I]

**PHY-13 (camadas/máscaras)**: a regra NÃO é simétrica. `collide_A = A.mode>KINEMATIC && A.collides_with(B)` e `collide_B` analogamente (`godot_body_pair_2d.cpp:259-260`): A só é empurrado se A.mask contém B.layer. Consultas usam `object.layer & query.mask` (`godot_space_2d.cpp:43-53`). O catálogo não diz; F1.09 "32 bits" subestima. [V]
- Falta `CollisionObject2D.collision_priority` (peso da recuperação) e `disable_mode` (Remove/MakeStatic/KeepActive) [V, `collision_object_2d.cpp:666-671`].

**PHY-14 (RayCast2D)**: faltam `add_exception_rid`, `clear_exceptions`, `get_collider_shape`, `get_collider_rid`, `force_raycast_update`. Confirmado: `collide_with_areas` (default false) / `collide_with_bodies`. [V por propriedades; métodos por nome — não li todas]

**PHY-15 (ShapeCast2D)**: nomes reais `get_closest_collision_safe_fraction`/`_unsafe_fraction`, `get_collision_count`, `get_collision_point/normal`, `collision_result`, `force_shapecast_update`; `margin`, `max_results`. Prioridade P2 vs. F3.07 ok. [V parcial]

**PHY-16 (consultas)**: as classes de parâmetros/resultados existem em `servers/physics_2d/queries/` (ray, point, shape params; result classes `PhysicsCastMotionResult2D`, `PhysicsCollideShapeResult2D`, `PhysicsGetRestInfoResult2D`, etc.) e `direct_states/`. `cast_motion` devolve `[safe, unsafe]` (frações), `collide_shape` devolve pontos (pares), `get_rest_info` devolve ponto/normal/collider/linear_velocity. O catálogo está certo nos nomes. Ausentes: `PhysicsTestMotionParameters2D/Result2D` (base de `body_test_motion`), `PhysicsPointQueryParameters2D`. [V]

**PHY-17 (Juntas)**: `GrooveJoint2D` tem `length` e `initial_offset`; `DampedSpringJoint2D` tem `length`, `rest_length`, `stiffness`, `damping` (o catálogo omite `length`). `PinJoint2D`: `softness`, `angular_limit_enabled/lower/upper`, `motor_enabled`, `motor_target_velocity`. `Joint2D`: `node_a`, `node_b`, `bias` (0–0.9), `disable_collision`. [V]. Servidor também expõe `JOINT_PARAM_MAX_BIAS`, `MAX_FORCE` [V, enums.h].
- Junta em 2D do Godot só liga `PhysicsBody2D` por NodePath; no ECS vira referência de entidade — mudança do Forge.

**PHY-18 (PhysicsMaterial)**: semântica real: `rough` NEGA o atrito (`computed_friction = rough ? -friction : friction`), `absorbent` NEGA o bounce (`physics_material.h:57,67`). Combinação de pares: `combine_friction = abs(MIN(fA, fB))` (rough "ganha" porque é negativo) e `combine_bounce = CLAMP(bA + bB, 0, 1)` (SOMA, não max) (`godot_body_pair_2d.cpp:243-249`). O catálogo não documenta; se o Forge usar Box2D (mix por sqrt(fA*fB) / max(restitution)), o resultado difere. [V]

**PHY-19 (Configurações)**: lista real em `servers/physics_2d/physics_server_2d.cpp:354-368`: `default_gravity` (980), `default_gravity_vector` (0,1), `default_linear_damp` (0.1), `default_angular_damp` (1.0), `sleep_threshold_linear` (2.0), `sleep_threshold_angular`, `time_before_sleep` (0.5), `solver/solver_iterations` (16), `contact_recycle_radius` (1.0), `contact_max_separation` (1.5), `contact_max_allowed_penetration` (0.3), `default_contact_bias` (0.8), `default_constraint_bias` (0.2). O catálogo cita só "contact_bias". Também `physics/common/physics_ticks_per_second` (60), `physics_interpolation` (false), `enable_object_picking` (true). [V]

**PHY-21 (Interpolação e CCD)**: dois assuntos sem relação. Interpolação é feature do `SceneTree` (`scene/main/scene_tree_fti.cpp/.h` 984 linhas + `core/math/transform_interpolator.cpp` 384; total 1.368 com o .h) — interpola o render entre dois passos fixos, e os nós ficam com `physics_interpolation_mode`; `PhysicsBody2D` dá *warning* se estiver em ramo não interpolado (`physics_body_2d.cpp:181`). CCD é propriedade do RigidBody (ver PHY-03). Não é "evitar tunneling" em geral: CharacterBody não tunela porque `body_test_motion` varre o movimento inteiro. [V]

**PHY-23 (Picking)**: o picking NÃO vive em `CollisionObject2D`; vive no `Viewport` (`viewport.cpp` ~790-1010: `physics_object_picking`, `_sort`, `_first_only`), usando `intersect_point` no espaço. CollisionObject2D só recebe `_input_event`/`mouse_entered/exited/mouse_shape_entered/exited` e `input_pickable`. Setting `physics/common/enable_object_picking`. [V]

**PHY-24 (API de baixo nível) — prioridade P3 subestimada como conceito**: `PhysicsServer2D` é a *fronteira arquitetural* (servidor por RIDs, `_wrap_mt`, `_dummy`, `_extension`, `Manager`), não um extra. Decidir Box2D vs. própria é decidir o que fica atrás dessa fronteira; recomenda-se mantê-la mesmo que interna (seção 3).

---
## 2. ITENS FALTANDO (features reais sem item no catálogo)

| Nome | O que faz | Prio sug. | Fonte |
|---|---|---|---|
| `body_test_motion` + `PhysicsTestMotionParameters2D/Result2D` (`margin`, `recovery_as_collision`, `max_collisions`, `collide_separation_ray`, `exclude_bodies/objects`) | núcleo do CharacterBody; devolve travel, remainder, safe/unsafe fraction, depth, collider_velocity, normal, point | P1 (dependência direta de PHY-06/09) | `servers/physics_2d/physics_server_2d_types.h`, `godot_space_2d.cpp:527+` |
| Recuperação de penetração (motion recovery) e "rest info" | ver seção 3 | P1 | `godot_space_2d.cpp` (test_body_motion) |
| `collision_priority` | peso da recuperação entre colisores | P2 | `collision_object_2d.cpp:671`, `godot_space_2d.cpp:663` |
| `disable_mode` (Remove/MakeStatic/KeepActive) | o que acontece com o corpo ao desabilitar o nó | P2 | `collision_object_2d.cpp:666` |
| Exceções de colisão por corpo (`add_collision_exception_with`) | ignora pares específicos; essencial para projéteis/ataques | P1 | `physics_body_2d.cpp:164` |
| `one_way_collision_direction` | one-way em qualquer direção | P1 | `collision_shape_2d.cpp:320` |
| `Shape2D.custom_solver_bias` | ajusta a correção de penetração de uma forma | P3 | `shape_2d.cpp:110` |
| `custom_integrator` + `_integrate_forces` | desliga gravidade/damping do servidor | P1 (PHY-04 pressupõe) | `rigid_body_2d.cpp:767` |
| `RigidBody2D.get_colliding_bodies`, `get_contact_count`, `PhysicsDirectBodyState2D` contatos (`get_contact_local_position`, `impulse`, `collider_*`) | leitura de contatos no integrate | P2 | `direct_states/physics_direct_body_state_2d.cpp:116-128` |
| `PhysicsDirectBodyState2D.get_velocity_at_local_position` | usado para velocidade de plataforma | P1 | idem linha 87; usado em `character_body_2d.cpp:63` |
| Modos de corpo `RIGID_LINEAR` | rigid sem rotação (lock_rotation) | P1 | `physics_server_2d_enums.h:92` |
| Combinação de material (regra min/soma) | ver PHY-18 | P1 | `godot_body_pair_2d.cpp:243` |
| Contact pair reporting (`body_set_max_contacts_reported`, `force_integration callback`) | base dos sinais do RigidBody | P1 | `godot_body_pair_2d.cpp:262` |
| Sleep: `time_before_sleep`, limiares, ilhas que dormem juntas | ver seção 3 | P1 | `godot_step_2d.cpp:106-128` |
| `PhysicalBone2D` | corpo ligado a osso 2D | P3 | `scene/2d/physics/physical_bone_2d.cpp` (301) |
| `TouchScreenButton` | botão de tela (está em `scene/2d/physics/` mas não é física) | P2 (INP) | `touch_screen_button.cpp` (471) |
| `AnimatableBody2D` `sync_to_physics` | ver PHY-02 | P1 | `animatable_body_2d.cpp:39-90` |
| Seleção/plug-in de backend (`PhysicsServer2DManager`, `physics/2d/physics_engine`, `PhysicsServer2DExtension`) | troca de backend | P3 | `servers/physics_2d/physics_server_2d_manager.*`, `_extension.*` |
| Debug de física: `debug/shapes/collision/*` (cores de contato, forma), `draw_2d_outlines` | configuração de debug | P2 | `scene_tree.cpp:2089` |
| Multithreading do passo (`physics_server_2d_wrap_mt`, `WorkerThreadPool` em `GodotStep2D`) | solver em ilhas paralelas | P3 | `godot_step_2d.cpp:245,265` |
| Queries: `collide_shape` e `intersect_shape` com `max_results` e teto 32 (`INTERSECTION_QUERY_MAX`) | limites de resultados | P2 | `godot_space_2d.h` |
| `Area2D` de áreas vs. áreas (`area_entered/exited`) e áreas sobre áreas | monitoria area-area | P1 | `godot_area_pair_2d.cpp:135` |
| `SeparationRayShape2D` em `test_motion` (`collide_separation_ray`) | ray que empurra o personagem p/ fora (usado para "pernas") | P3 | `godot_space_2d.cpp` |

---
## 3. LIÇÕES DE ARQUITETURA

### 3.1 Estrutura do servidor [V]
- **Camadas**: `PhysicsServer2D` (abstrato, `servers/physics_2d/physics_server_2d.h`, 318 linhas) → implementações: `GodotPhysicsServer2D` (`modules/godot_physics_2d`, 1.398 linhas no .cpp), `_dummy` (sem física), `_extension` (GDExtension), `_wrap_mt` (serializa chamadas para thread de física). Tudo por **RID** (space, shape, area, body, joint); `RID_Owner` por tipo.
- **Objetos**: `GodotSpace2D` (1.232 linhas) possui broadphase (BVH; `godot_broad_phase_2d_bvh`, 98+124 linhas; o `hash_grid` do catálogo/instruções NÃO existe neste master — só `godot_broad_phase_2d.h` + `_bvh`) [V], listas de corpos ativos, de áreas movidas, de ilhas. `GodotCollisionObject2D` (base de `GodotBody2D` e `GodotArea2D`) guarda formas (shape + transform + flags one-way), layer/mask, `instance_id`.
- **Pares**: a broadphase chama `_broadphase_pair/unpair` (`godot_space_2d.cpp:1004,1034`) que cria `GodotBodyPair2D` (613 linhas) ou `GodotAreaPair2D` (204) — ambos *constraints* (`GodotConstraint2D`, com `setup`/`pre_solve`/`solve`). Ou seja, o par é o contato persistente; a narrowphase roda dentro de `GodotBodyPair2D::setup` (reaproveitando contatos por `contact_recycle_radius`), e o solver itera sobre as mesmas constraints que as juntas (`GodotJoint2D`, 595 linhas). Esse é o ponto-chave: **contato, junta e área são todos "constraint" com a mesma interface**.
- **Ilhas**: `GodotStep2D::_populate_island` agrupa corpos ativos conectados por constraints; cada ilha é resolvida em paralelo (`WorkerThreadPool`) e dorme/acorda junta (`_check_suspend`).
- **Ordem do passo** (`godot_step_2d.cpp:130-299`): `space->setup` → **integrate_forces** (cada corpo ativo: gravidade/damping/forças) → `space->update()` (**broadphase** → gera pares) → ilhas para áreas movidas → ilhas para corpos → **setup constraints** (aqui roda a **narrowphase** dos pares, em grupo paralelo) → **pre-solve** (serial) → **solve** (`iterations` vezes por ilha, 16 por padrão) → **integrate_velocities** (posição/rotação) → **sleep/wake** por ilha. (O ciclo pedido "integrate forces → broadphase → narrowphase → solver → integrate velocities → sleep" está correto, com a narrowphase embutida no setup de constraints.)
- **Formas e contatos**: `GodotShape2D` (540 linhas no .h, 985 no .cpp) define AABB, suporte, `project_range`, `get_supports`, `contains_point`, `intersect_segment`, `get_closest_point_to`. `GodotCollisionSolver2D` (275 linhas) despacha por par de tipos e cobre casos especiais (SeparationRay, WorldBoundary, concave decomposto por segmentos). O núcleo é **SAT** (`godot_collision_solver_2d_sat.cpp`, 1.404 linhas, sem GJK/EPA), gerando *supports* (até 2 pontos de contato por par, normal, profundidade) + cast de movimento (`solve` com `p_movement_A/B`, `sep_axis`). Formas convexas em 2D são tratadas assim; circles/capsules/rects têm caminhos especializados dentro do SAT.

### 3.2 Onde vive o move_and_slide [V]
- No **nó de cena** (`scene/2d/physics/character_body_2d.cpp`, 774 linhas; `move_and_slide` 45–119, `_move_and_slide_grounded` 121–289, `_floating` 291–337, snap 339–408, `_set_collision_direction`/`_set_platform_data` 410–451). Nada disso está no servidor. O servidor só oferece `body_test_motion(body_rid, params, result)`.
- `PhysicsBody2D::move_and_collide` (`physics_body_2d.cpp:74`) = `body_test_motion` + "cancel sliding" + aplicar `travel` ao transform (se não `test_only`).
- `_move_and_slide_grounded` é um laço de até `max_slides` iterações sobre `move_and_collide`, com ~10 heurísticas acumuladas (ceiling velocity de plataforma, `floor_stop_on_slope`, `floor_block_on_wall`, `floor_constant_speed`, `apply_floor_snap`, escala de velocidade em parede, reset de aceleração ao tocar o chão). Isso é **comportamento ajustado por anos** e é o que define a paridade de "feel". É pequeno (≈330 linhas) mas depende de propriedades exatas de `body_test_motion`.

### 3.3 O que o CharacterBody realmente precisa da física [V]
`body_test_motion` (`godot_space_2d.cpp` ~527-800), em três fases:
1. **Recuperação (motion recovery)**: até 4 tentativas (`recover_attempts = 4`), com `margin` (AABB engordado), detecta sobreposições com até 32 resultados (`max_results=32`), e move o corpo para fora por `recover_motion -= n * (depth - min_contact_depth) * 0.4 * priority_weight`. `min_contact_depth = margin * 0.05`. Isso corrige penetração *antes* de mover; o deslocamento vira parte de `travel`. `recovery_as_collision` faz essa recuperação contar como colisão (usado por `move_and_slide`).
2. **Varredura (cast motion)**: por forma do corpo, contra tudo que a AABB de movimento toca; 8 passos de bisseção para achar `safe` e `unsafe` (frações do movimento; `safe` = ponto até onde pode ir sem tocar, com margem), tratando one-way (direção, `valid_depth`, ajuste por plataforma móvel) e excluindo pares.
3. **Rest info**: na posição `unsafe`, recolhe o contato mais relevante (`rcd`, `min_allowed_depth = MIN(motion_length, min_contact_depth)`) — gera `collision_normal`, `collision_point`, `collision_depth`, `collider_velocity`, `collider_shape`, `remainder`, `travel`.
Conclusão: o motor precisa de **(a) formas com teste de interseção que devolve normal+profundidade, (b) cast de forma (movimento) contra o mundo, (c) consulta de contato com velocidade do colisor** (vem de `get_velocity_at_local_position` do corpo, e no caso de cinemáticos a velocidade é derivada do delta de transform *durante o passo*, `godot_body_2d.cpp:561-563`).

### 3.4 Efeitos sobre o Forge
- **Plataforma móvel exige o passo de física mesmo antes de haver dinâmica**: velocidade de corpo cinemático = `constant_linear_velocity + Δposição/dt` calculada em `integrate_velocities` (`godot_body_2d.cpp:561-563`). Logo F1.16 (plataformas móveis e `AnimatableBody`) precisa de um passo mínimo (integrate_velocities para cinemáticos + pares) que F1 não descreve. [V]
- **Áreas** (F1.13) idem: `GodotAreaPair2D` é constraint criada pela broadphase e processada no passo, com callbacks enfileirados. Precisam de passo + broadphase + narrowphase, e o "determinístico, sem duplicar" só é possível se os eventos vierem da diferença de conjuntos entre passos. [V]
- **Adotar**: (1) fronteira `PhysicsServer` por handles/RIDs com backend trocável (serve para testar a física própria contra Box2D); (2) `body_test_motion` como ÚNICA primitiva de movimento cinemático; (3) constraint uniforme para contato/junta/área; (4) ilhas + sono como estrutura, mesmo se o solver for simples; (5) margem de segurança e recuperação como parte do contrato, não como ajuste posterior; (6) ordem fixa do passo; (7) consultas (`intersect_*`, `cast_motion`, `collide_shape`, `rest_info`) como API pública do espaço.
- **Evitar**: (1) coordenadas em pixels misturadas com constantes em metros no servidor (Godot usa pixels com defaults como gravidade 980 e limites "0.3 m" na verdade px — ver `contact_max_allowed_penetration`); defina a unidade cedo; (2) ponteiros brutos entre objetos de física e cena; (3) múltiplas fontes de verdade para transform (nó vs. servidor): o Godot usa callback `body_set_state_sync_callback` + `only_update_transform_changes`; no ECS use um componente de "transform autoritativo" por corpo; (4) dependência do laço `move_and_slide` à ordem de nós: no ECS, defina quando o sistema roda em relação às plataformas (plataforma deve mover antes do personagem).

### 3.5 Box2D vs física própria — recomendação (fundamentada, com partes [I])
Tamanhos [V]: `modules/godot_physics_2d` = **11.478 linhas** (cpp+h; maiores: SAT 1.404, servidor 1.398, espaço 1.232, formas 985+540, joints 595+189, body_pair 613, body 758+389); `servers/physics_2d` (API, dummy, extension, wrap_mt, queries, direct states) = **5.136 linhas**; `scene/2d/physics` + `joints` = **6.676 linhas** (character_body 774, rigid_body 831, area 684, collision_object 710, shape_cast 491, ray_cast 384, ...); formas de recurso `scene/resources/2d/*shape_2d*` e `physics_material`. Interpolação: 1.368. Somando o que o Forge realmente precisa reescrever para paridade (servidor + cena, sem binding de script), são **≈10–13 mil linhas de C++ convertidas a Swift**, mais um conjunto grande de testes.

Fatos que pesam a favor de física própria:
1. **Paridade de comportamento é com o GodotPhysics2D**, não com Box2D. Diferenças concretas que o Box2D não reproduz: damping `1 - dt*d` (clampado em 0), combinação de atrito `min` abs com `rough` negativo e bounce SOMADO (`absorbent`), 16 iterações + `contact_bias 0.8`, recycling de contatos por raio, sono por ilha com `time_before_sleep`, `Area2D` com `space_override` em 5 modos empilhados por prioridade, one-way com direção/margem e ajuste por plataforma móvel, `WorldBoundary` e `SeparationRay` como formas, `collision_priority`, `custom_integrator`, `RIGID_LINEAR`, concave como segmentos. [V no Godot; Box2D de memória]
2. **O CharacterBody não roda em cima de Box2D sem uma camada própria**: `body_test_motion` (recovery + cast com bisseção + rest info com `collider_velocity`) é código do Godot, não do Box2D. Em Box2D v3 há um "mover" (`b2World_CastMover`, `b2SolvePlanes`) [I, de memória, versão ≥3.1, não verificado], mas ele resolve de outra maneira (planos/`clip vector`), com números distintos → o feel do `move_and_slide` só é fiel se reimplementarmos recovery/cast/rest-info sobre as consultas do Box2D (`b2World_CastShape`, `b2World_OverlapShape`, manifolds). A premissa do roadmap ("o `CharacterBody` continua nosso") é correta, mas o custo de "sobre Box2D" é grande: ainda se precisa de cast de forma com fração segura/insegura, rest info, one-way, exclusão de corpos, e os cinemáticos reportando velocidade. [V para o lado Godot; I para o Box2D]
3. **Integração de C/C++ em SwiftPM** [I]: Box2D v3 é C11 puro (sem C++), então é um target C no SwiftPM — a interop C++ nem é necessária; custo baixo de build (uma dúzia de .c), mas: SIMD/`-march` flags por plataforma, licença MIT ok, amarra a versão (API muda entre v2.4 C++ e v3 C), precisa de wrapper Swift 6 (Sendable/isolamento), não é determinístico entre plataformas sem configuração (float cross-platform) e exigiria mapear RID↔b2BodyId e eventos de contato para ECS. Se for Box2D v2.4 (C++), aí sim exige a interop C++ do Swift, mais frágil.
4. **O Box2D economiza principalmente** F1.08/F1.10/F1.11 e F3.01–F3.04/F3.06, mas **F1.14, F1.15, F1.16, F1.13 (Area), F3.08 (Area gravity), F3.05 (eventos), F1.09 (material), F1.12 em parte continuam nossos**. O corte estimado pelo Forge ("≈ 6 semanas") só vale se aceitar que o comportamento difere do Godot.

Recomendação:
- **Se o objetivo é "paridade de comportamento com o Godot" (como no enunciado): física própria**, portando o GodotPhysics2D (SAT + pares/constraints + ilhas + `body_test_motion`) para Swift, com testes derivados do código do Godot (valores de referência gerados por um harness C++ contra o Godot). O tamanho (~10–13 mil linhas) é alto, mas é código conhecido, sem GJK/EPA, e sem heurísticas de contato que ninguém entende.
- **Mitigação**: mantenha uma fronteira `PhysicsBackend` (RIDs/handles, ver 3.4). Assim um backend Box2D pode entrar depois para jogos que preferirem estabilidade de pilhas, sem contaminar o CharacterBody (que fica no nível de cena sobre `testMotion`).
- Se o spike S6 mostrar que o alvo C compila nas 4 plataformas, isso NÃO responde à pergunta (compilar é o menor problema). O spike S6 deve também medir: (a) um `move_and_slide` com rampas, plataformas móveis e one-way sobre Box2D, comparado a resultados do Godot; (b) pilha de caixas. Inferência: a resposta tende a ser "Box2D serve bem para dinâmica (Onda 3), mas não para paridade do movimento".

### 3.6 A Onda 1 deve vir antes da Onda 3?
- **Sim quanto ao produto** (plataforma antes de dinâmica), mas **não quanto à estrutura de código**: o passo, a broadphase, a narrowphase, as constraints/pares e os cinemáticos são o mesmo código. Separar "colisão" de "dinâmica" só funciona se a Onda 1 já entrega o esqueleto `step` com pares persistentes e `integrate_velocities` para cinemáticos (ver F1.16/F1.13). Caso contrário F3 fará refactor estrutural da F1.
- Ordem real de dependência no Godot [V]: formas → broadphase → **narrowphase com cast** → pares/constraints → (`body_test_motion` ∥ solver) → Area (depende de pares) → corpos rígidos (integra forças, depende de Area para gravidade). O solver de contatos/atrito/quique (F3.02) é independente do CharacterBody, mas a *estrutura de dados* (pares, ilhas) não é.

---
## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA (ROADMAP_POS_MVP.md)

- **F1.08 (formas e AABB)**: descreve "testes de interseção contra implementação de referência (fuzz)" — mas o Godot só tem SAT com cast; não há "interseção booleana" como primitiva. Exigir **contato (normal/profundidade/supports) e cast** já em F1.08 (hoje em F1.11). Além disso, `WorldBoundary` e `SeparationRay` não constam na lista de F1.08 (“círculo, retângulo, cápsula, segmento, polígono convexo/côncavo”). [V]
- **F1.09 (camadas/máscaras/material/configurações)**: material (PHY-18) e configurações (PHY-19) só importam com solver; coloque material no F3.02 e mantenha só camadas/máscaras + exceções em F1. Mas a regra de máscara assimétrica (seção 1) precisa estar aqui. [V]
- **F1.10 (broadphase)**: o Godot usa BVH dinâmico com callbacks de par/desfaz par (não "grade" como o PLANO.md 5.5 diz: "broadphase em grade"); o BVH é 222 linhas em `godot_broad_phase_2d_bvh.*` mas depende do BVH genérico de `core/math/bvh*.h` (não medi). A dependência real é também com "pares persistentes" (F1.13), então F1.10 deve incluir pair/unpair com dado persistente. [V parcial]
- **F1.11 (narrowphase e contatos) subestimado (L)** e **F1.14 (moveAndCollide) está como M**: `body_test_motion` (recovery + cast + rest info + one-way + exclusões + prioridade) é um ganho de complexidade bem maior; F1.14 deveria ser L e **depender de F1.08–F1.11 e de F1.12** (consultas de cast/rest info), não só de F1.11. [V]
- **F1.12 (consultas)**: `depende: F1.10`, mas raycast contra formas exige funções `intersect_segment` por forma (F1.08). Adicionar F1.08. `intersect_shape`, `cast_motion`, `collide_shape` e `get_rest_info` dependem da narrowphase (F1.11), não só da broadphase. Como F1.12 é "M" e inclui tudo isso, é L. [V]
- **F1.13 (StaticBody e Area básicos)**: Area precisa de pares persistentes (criar/desfazer) e de um passo mínimo. Deve depender de F1.10 e de um novo item "esqueleto do passo" (ver abaixo). Também inclui `Area2D` vs `Area2D`. Mantido M é otimista (eventos por forma + `monitorable`/`monitoring`). [V]
- **F1.16 (plataformas móveis e one-way)**: depende de (a) velocidade de cinemático derivada no passo (integrate_velocities) e de `AnimatableBody`/`sync_to_physics`; (b) `collider_velocity` no resultado de `body_test_motion` (F1.14); (c) one-way com direção/margem e ajuste por movimento (F1.14). Dependência declarada só F1.15 — falta F1.14 explícita e o esqueleto de passo. [V]
- **F1.05 / F1.17 (TIL-14)**: ok; "colliders por chunk" exige `StaticBody` (F1.13) e CollisionPolygon (F1.08), além da decomposição convexa. Dependência declarada F1.11 é insuficiente. [I]
- **F1.18 (picking)**: depende de F1.12 (`intersect_point`) ok; mas o picking é do Viewport e ordena (`picking_sort`, `first_only`); precisa também de F1.13 (`CollisionObject` com `input_pickable`). [V]
- **F1.19 (DebugDraw)**: ok.
- **Novo item necessário (F1.xx) — "Esqueleto do passo de física"**: ordem fixa do passo (integrate_forces → update broadphase/pares → setup de constraints → solve → integrate_velocities → sleep), lista de corpos ativos, ilhas, callbacks de estado (`state_sync`). Deve ser pré-requisito de F1.13, F1.16 e F3.01–F3.04. Sem ele, F3 terá que reestruturar F1.
- **F3.01 (integrador) depende só de F1.11**: deveria depender também de F3.08 (gravidade/damping por Area, que o integrador consome em `integrate_forces`: `space_override`, prioridade) e de material (F3.02 ou F1.09). Reordenar: **F3.08 antes de F3.01** (ou junto). [V]
- **F3.02 (solver, atrito, quique)**: deve incluir desde já a interface `Constraint` (contato, junta, área) — senão F3.06 (juntas) exigirá refactor. [V]
- **F3.03 (`integrate_forces`)**: `custom_integrator` e `RIGID_LINEAR` não aparecem. [V]
- **F3.04 (sono, CCD, freeze)**: sono depende de ilhas (F3.02); CCD não é "sem tunneling a alta velocidade" em geral, só RigidBody com cast ray/shape; o `freeze` (static/kinematic) precisa de F1 (modos de corpo). Deveria dividir: `freeze` (S) vs. sono+ilhas (M) vs. CCD (M). [V]
- **F3.05 (eventos de contato)**: depende de `contact_monitor`/`max_contacts_reported` e de reporting no setup do par; S é otimista (M). [V]
- **F3.06 (juntas, L)**: coerente; mas requer `Joint` com referência de duas entidades e `disable_collision` (exceção de par) que vem de F1.09 (exceções). [V]
- **F3.07 (ShapeCast)**: depende de `cast_motion`+`collide_shape` (F1.12). OK. Prioridade P2 no catálogo é coerente.
- **F2.10 (CoyoteTimer/InputBuffer)** depende de F1.07 ok — é fora do Godot.
- **Nota sobre "Se Box2D foi escolhido, F3.01–F3.04 se reduzem a integração (M cada)"**: é otimista, porque o Box2D não implementaria nem damping, nem material, nem Area de Godot (ver seção 3.5). [I]

---
## 5. ESFORÇO

Evidência [V, `wc -l`]:
- `modules/godot_physics_2d` (cpp+h): **11.478** linhas. Principais: SAT 1.404; servidor 1.398; espaço 1.232; formas 985 (cpp) + 540 (h); joints 595+189; body_pair 613+98; body 758+389; direct state 244+107; area 319+189; collision_object 246+202; step 308+57; area_pair 204+75; broadphase BVH 124+98+67; solver 275+47.
- `servers/physics_2d` (API, dummy, extension, wrap_mt, queries, direct_states): **5.136** linhas.
- `scene/2d/physics` + `joints` (nós de cena): **6.676** linhas. CharacterBody2D 774, RigidBody2D 831, Area2D 684, CollisionObject2D 710, ShapeCast2D 491, RayCast2D 384, CollisionPolygon2D 352, CollisionShape2D 338, Joint2D 266, StaticBody2D 242.
- `scene/main/scene_tree_fti.cpp/.h` + `core/math/transform_interpolator.cpp`: **1.368** linhas (interpolação).
- Tamanho do que o Forge precisa portar (estimativa [I], excluindo bindings/script/editor): ≈ 10–13 mil linhas do servidor + CharacterBody/RigidBody/Area/RayCast/ShapeCast ≈ 3 mil.

Onde o roadmap subestima (S/M/L/XL, minha estimativa):
| ID Forge | Tam. Forge | Tam. sugerido | Motivo |
|---|---|---|---|
| F1.08 formas | L | L | ok, mas inclui contato/supports/cast, não só AABB; 985+540 linhas de formas + convexidade/decomposição |
| F1.10 broadphase | M | M | ok se BVH simples; +pares persistentes |
| F1.11 narrowphase | L | **XL** | SAT 1.404 + solver 275 + especiais (ray, world boundary, concave segmentos); testes exaustivos |
| F1.12 consultas | M | **L** | 6 funções de espaço (ray, point, shape, cast_motion, collide_shape, rest_info), exceções, máscaras, limite de resultados |
| F1.13 Static/Area | M | **L** | pares persistentes, eventos por forma, área↔área, callbacks |
| F1.14 moveAndCollide | M | **L** | `body_test_motion` ≈ 350+ linhas de lógica com recovery/bisseção/rest info; cancel_sliding |
| F1.15 moveAndSlide | L | L (talvez XL com suíte de paridade) | ≈330 linhas de heurísticas; o custo é a suíte de testes de paridade |
| F1.16 plataformas/one-way | M | M→L | depende do passo e de velocidade cinemática |
| (novo) esqueleto do passo | — | **L** | inexistente no roadmap |
| F3.01 integrador | L | L | ok, com damping/gravidade/Area |
| F3.02 solver/atrito/quique | L | **XL** | body_pair 613 linhas + juntas compartilham interface; estabilidade de pilha depende de bias/iterações/reciclagem |
| F3.04 sono/CCD/freeze | M | M→L | ilhas + CCD cast ray/shape + freeze |
| F3.06 juntas | L | L | 595 linhas no Godot para 3 juntas |
| Onda 1 total | 9–11 sem. | 12–16 sem. (própria) | [I] |
| Onda 3 total | 7–9 sem. | 9–12 sem. (própria) | [I] |

Resumo do que é verificado: todos os números de linhas, nomes de propriedades, defaults, ordem do passo, algoritmo do `move_and_slide`/`body_test_motion`, regras de combinação de atrito/bounce e ausência de Box2D. Inferências: comportamento de Box2D v3 (mover, combinação, damping), custo de SwiftPM, estimativas em semanas.
