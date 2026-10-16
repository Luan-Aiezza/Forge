# Revisão técnica — Animação, Tween, Curvas, SpriteFrames, Timer

Base: Godot `master` 4.8-dev, commit `c016f22009aa…` (/Users/luan/Documents/GitHub/godot). Forge lido: `Docs/GODOT_PARITY.md` (ANI-01…14, SPR-02, CORE-10), `Docs/ROADMAP_POS_MVP.md` (F1.02, F1.07, Onda 2), `Docs/PLANO.md` (1.3, 3.x, 5.3).

Convenção: **[V]** = verificado no código/doc XML citado. **[I]** = inferência minha (julgamento de design ou estimativa).

---

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**ANI-01 (Animation)**
- [V] `step` existe (`Animation::set_step/get_step`, DEFAULT_STEP = 1/30) mas **só o editor usa**. Grep em `scene/animation/*.cpp` não acha nenhum `get_step()`. No runtime do Forge, `step` é metadado do editor, não semântica de reprodução.
- [V] Faltam `Animation.markers` (`add_marker`, `get_marker_time`, `get_next_marker`, cor por marcador). O `AnimationPlayer` as usa em `play_section_with_markers*`. Ver seção 2.

**ANI-02 (trilha de propriedade)**
- [V] `interpolation` em 4.8-dev tem **7 valores**, não 5: `NEAREST, LINEAR, CUBIC, LINEAR_ANGLE, CUBIC_ANGLE, MAKIMA, MAKIMA_ANGLE` (`scene/resources/animation.h`, enum `InterpolationType`). Makima é novo e usa 6 chaves vizinhas (`MAX_FETCHED_KEYS = 6`). O comentário no header diz que o enum serializado não pode ser reordenado.
- [V] O catálogo omite o **easing por chave** (`Key::transition`, `track_set_key_transition`). Em `_get_interpolation_weighted_time` o tempo normalizado passa por `Math::ease(t, transition)`, uma curva de expoente único, **diferente** de `Tween.TransitionType`. É um segundo mecanismo de easing. Afeta formato e editor.
- [V] `update_mode = capture` **não é um modo de aplicação**. O doc XML diz "Same as UPDATE_CONTINUOUS but works as a flag". `UPDATE_CAPTURE` só é lido em `AnimationMixer::capture()` e `AnimationPlayer` (`play_with_capture`, auto-capture). O catálogo o põe como irmão de contínuo/discreto. A correção é: "flag que marca a trilha para captura do valor atual com cross-fade".
- [V] Valores não interpoláveis (bool, String, int-enum, Object…) são tratados em `TrackCacheValue::is_variant_interpolatable`. Trilha contínua com tipo não interpolável vira discreta. Para Strings, há blend de comprimento (`element_size`). O Forge precisa de uma política para campos `Bool/Enum/Optional/String` em trilhas contínuas.
- [V] Existem `enabled` e `imported` por trilha, mais `use_blend` nas trilhas de áudio. Faltam no catálogo (baixa prioridade).

**ANI-03 (outras trilhas)**
- [V] Tipos reais de trilha (`Animation::TrackType`): `VALUE, POSITION_3D, ROTATION_3D, SCALE_3D, BLEND_SHAPE, METHOD, BEZIER, AUDIO, ANIMATION`. Para 2D só interessam VALUE, METHOD, BEZIER, AUDIO e ANIMATION. O catálogo acerta isso, mas não diz que as 4 trilhas 3D (e a compressão) são **fora de escopo**. Deveria dizer, porque isso corta uns 30–40% de `animation.cpp` **[I]**.
- [V] Trilha Bézier anima **um float** por trilha (`bezier_track_interpolate` devolve `real_t`). Vector2/Color exigem uma trilha por componente, com sufixo de caminho `:x`. No mixer, Bézier e VALUE compartilham `TrackCacheValue`. Não existe "Bézier de Vector2".
- [V] Trilha de áudio usa `AudioStreamPolyphonic` com `audio_max_polyphony = 32` e volume blendado (`PlayingAudioTrackInfo`). Depende de 3.12 + um mixer com playback polifônico. É mais complexa que "offsets".

**ANI-04 (AnimationPlayer)**
- [V] `playback_process_mode` e `root_node` **foram movidos** para `AnimationMixer` (`callback_mode_process`, `root_node`). O `AnimationPlayer` só mantém os antigos como deprecated (`get_process_callback`, `get_root`, `ANIMATION_PROCESS_*`). O catálogo cita o nome antigo. Nos dois lugares de `callback_mode_*`, o correto é `AnimationMixer.callback_mode_process / _method / _discrete`.
- [V] `callback_mode_discrete` tem 3 valores (`DOMINANT, RECESSIVE [padrão], FORCE_CONTINUOUS`). É o controle de como trilhas discretas e contínuas colidem no blend. O catálogo só lista "callback_mode_*".
- [V] Sinais reais: `AnimationMixer.animation_started`, `animation_finished`, `animation_libraries_updated`, `animation_list_changed`, `caches_cleared`, `mixer_applied`, `mixer_updated`. `AnimationPlayer` só adiciona `animation_changed` (fila/troca com crossfade) e `current_animation_changed`. **Não existe** `animation_looped`.
- [V] Ausentes do catálogo e importantes: `play_section*`, `set_section*`, `*_with_markers`, `play_with_capture`, `capture`, `playback_auto_capture*`, `animation_set_next` (encadeamento automático), `clear_queue`, `assigned_animation`, `current_animation_position/length`, `deterministic`, `reset_on_save`, `clear_cache_on_stop`, `active`.
- [V] `RESET` é mais que "faixa RESET": é uma `Animation` com a chave literal `"RESET"` na biblioteca. Ela define o **valor inicial de blend** e o **valor restaurado** quando nada mais anima aquela propriedade (`_update_caches` usa `reset_anim->find_track`; `SceneStringName(RESET)`). Ver seção 3.
- [V] `blend_times` por par (`BlendKey from,to`) está correto. A ordem de busca (par exato → `from,""` → `"",to` → default) está em `animation_player.cpp` ~linhas 480–495 **[V parcial: li só os `blend_times.has`]**.

**ANI-05**
- [V] "por caminho de propriedade" é na verdade `NodePath` com subcaminho: `Nó/Filho:propriedade:subpropriedade`, resolvido com `Node::get_node_and_resource`, que atravessa **sub-recursos** (`Sprite:material:shader_parameter/x`). O valor é aplicado com `Object::set_indexed(subpath, valor)`. Ver seção 3.

**ANI-06 (AnimationTree)**
- [V] Classes reais registradas em `register_scene_types.cpp`: `BlendTree, BlendSpace1D, BlendSpace2D, StateMachine, Animation, Add2/Add3, Blend2/Blend3, Sub2, TimeScale, TimeSeek, Transition, OneShot, Output, Extension` (virtual) + os novos `AnimationNodeObserver`, `…ObserverOneShot`, `…ObserverTransition`, `…ObserverBlendSpace`. Faltam `Sub2` e os Observers no catálogo (irrelevante para P2).
- [V] O movimento de raiz só tem `Vector3 position / Quaternion rotation / Vector3 scale` (3D). Em 2D é trivial com a trilha de `position`. O catálogo lista "movimento de raiz" como feature 2D, mas o mecanismo é 3D.

**ANI-07 (Tween)**
- [V] `from`, `from_current`, `as_relative`, `set_trans`, `set_ease`, `set_delay`, `set_custom_interpolator` são métodos de **`PropertyTweener`** (não do `Tween`). `set_delay` existe em `Property/Method/Callback/SubtweenTweener`. O `Tween` em si tem `set_trans/set_ease` (padrões), `set_parallel`, `set_loops`, `set_speed_scale`, `set_process_mode`, `set_pause_mode`, `set_ignore_time_scale`, `bind_node`, `custom_step`. O catálogo mistura os dois níveis e lista `set_delay` como se fosse do Tween.
- [V] `set_loops(0)` = **infinito**; `get_loops_left()` devolve `-1` para infinito e `0` para terminado.
- [V] Omitidos: `tween_subtween`, `tween_await` (ver seção 2), `Tween.interpolate_value` (estático), `get_total_elapsed_time`, `is_valid`, `has_tweeners`, `clear`.
- [V] `TweenProcessMode` = `PHYSICS | IDLE`; `TweenPauseMode` = `BOUND | STOP | PROCESS`. O catálogo só cita "vínculo ao nó (morre junto)". O vínculo (`bind_node`) determina processo, pausa e morte.
- [V] Semântica importante: o `Tween` é `RefCounted` **gerenciado pelo `SceneTree`** (`SceneTree::create_tween`, `process_tweens`), não é um nó. `Node::create_tween()` apenas faz `bind_node`. Uma Tween criada e esquecida continua rodando.
- [V] O delta sobrante entre steps é propagado (`rem_delta`, `tweener->step(temp_delta)` devolve o resto). Isso dá consistência quando um quadro longo cruza vários steps. O F2.02 deve testar esse comportamento, não só "encadear".

**ANI-08 (easing)**
- [V] As 12 transições e 4 easings estão corretas. **A ordem numérica do enum do Godot não é a do catálogo**: `LINEAR, SINE, QUINT, QUART, QUAD, EXPO, ELASTIC, CUBIC, CIRC, BOUNCE, BACK, SPRING` (`tween.h`). O catálogo lista `… QUAD, CUBIC, QUART, QUINT …`. Isso só importa se o Forge quiser importar/serializar inteiros do Godot. Em `.forge.json`, usar nomes.
- [V] `TRANS_LINEAR` ignora o easing (uma só função). `EASE_OUT_IN` existe em todas as famílias.
- [V] `run_equation` com `duration == 0` devolve `initial + delta` (evita divisão por zero). Deve virar caso de teste.
- [V] A fonte de verdade para "valores de referência" é `scene/animation/easing_equations.h` (444 linhas). **Não há** `tests/scene/test_tween*` no Godot (só `ls | grep tween` vazio). Os valores de referência de F2.01 terão que ser gerados a partir dessas fórmulas, não de uma suíte pronta.
- [V] Há também `Math::ease(x, c)` em `core/math/math_funcs.cpp` (expoente; c>0 ease-in, c<0 in-out, c=0 devolve 0) e `@GlobalScope.ease`. Usada pelas chaves de `Animation`. São dois sistemas de easing, e o catálogo só tem um (MTH-xx não foi lido por mim).

**ANI-09 (curvas e gradientes)**
- [V] `Curve`: só 2 modos de tangente, `TANGENT_FREE` e `TANGENT_LINEAR` (não há "smooth"/"auto"). Tem `min_domain/max_domain` (novo) além de `min_value/max_value`, `bake_resolution` (padrão 100), `clean_dupes`, `sample_baked`.
- [V] `Curve2D` tem `bake_interval` (padrão 5), `sample_baked_with_rotation`, `get_closest_point/offset`, `tessellate` e `tessellate_even_length`. O catálogo acerta o resumo.
- [V] `Gradient`: além de `interpolation_mode` (`LINEAR, CONSTANT, CUBIC`) há **`interpolation_color_space`** (`SRGB, LINEAR_SRGB, OKLAB`), novo. Omitido no catálogo. `OKLAB` exige conversão de cor (MTH-xx).
- [V] `CurveTexture`, `CurveXYZTexture`, `GradientTexture1D/2D` são as formas de uso real (partículas, Line2D). Não estão em ANI-09.

**ANI-10 (Path)**
- [V] `PathFollow2D` tem também `cubic_interp` (membro real, padrão true). Esqueceu de listar. `Path2D` só tem `curve`. Tudo o mais no catálogo confere.

**ANI-11 (Skeleton2D)**
- [V] `Skeleton2D` + `Bone2D` + a pilha `SkeletonModification2D*` (LookAt, CCDIK, FABRIK, TwoBoneIK, Jiggle, PhysicalBones, StackHolder) ainda estão **registrados** em 4.8-dev. `scene/2d/skeleton_2d.cpp` = 846 linhas; `scene/resources/2d/skeleton/*.cpp` = 3.486 linhas. P3 é razoável. Deformação por malha (SPR-11/12) é dependência.

**ANI-12 (eventos)**
- [V] Não existe "trilha de sinal". Eventos em quadros específicos são **trilhas de método** (`TYPE_METHOD`, `method_track_get_name/params`) chamando um método do objeto. Sinais são emitidos por esse método. Em Swift, sem reflexão por string, isso **precisa de um desenho próprio** (ver seção 3).
- [V] Chamada de método vale só quando `blend > 0` e não em `p_update_only`. Em `seeked`, dispara a chave mais próxima (`FIND_MODE_NEAREST` se seek externo, `EXACT` senão). `callback_mode_method` = `DEFERRED` (padrão) ou `IMMEDIATE`. O catálogo omite essas regras de disparo, que são exatamente o "caso de borda" de F2.07.

**ANI-13 (editor)**
- [V] Onion skin existe (`animation_player_editor_plugin.cpp`). O editor de animação inteiro é `editor/animation/*.cpp` = **24.870 linhas**, sendo `animation_track_editor.cpp` sozinho 10.084. ANI-13 é marcado P1 com "editor Fase 6". O custo real é XL (ver seção 5).

**ANI-14 (Aseprite)**: [V] não é do Godot (correto). Nenhum importador nativo de `.aseprite` em `editor/import/`. Não verifiquei plugins de terceiros.

**SPR-02 (AnimatedSprite2D / SpriteFrames)**
- [V] "loop" é hoje **`loop_mode`** (`SpriteFrames::LoopMode = NONE, LINEAR, PINGPONG`, padrão LINEAR). `get/set_animation_loop` estão **deprecated** (`sprite_frames.xml`). O catálogo diz só "loop".
- [V] Duração relativa por quadro: `Frame { texture, duration = 1.0 }`. O tempo real é `1 / (fps * duration)`. Verificado em `_calc_frame_speed_scale` (`1.0 / _get_frame_duration()`).
- [V] `play(name, custom_speed, from_end)`, `play_backwards`, `set_frame_and_progress`, `frame_progress ∈ [0,1]`, `get_playing_speed`. O sinal `animation_looped` existe; `sprite_frames_changed` e `animation_changed` também. Padrão `custom_speed_scale` negativo para inverter (ping-pong inverte o sinal, `custom_speed_scale *= -1`).
- [V] Também: `centered`, `offset`, `flip_h/v`, `autoplay`. O catálogo omite as três últimas (provavelmente em SPR-01).
- [V] `AnimatedTexture` está **deprecated** no 4.8-dev ("does not work properly … may be removed"). Não entrar no Forge.

**CORE-10 (Timer)**
- [V] `Timer`: `wait_time, one_shot, autostart, paused, process_callback (PHYSICS|IDLE), ignore_time_scale, time_left, timeout`. `ignore_time_scale` é omitido. `SceneTreeTimer`: `create_timer(time_sec, process_always=true, process_in_physics=false, ignore_time_scale=false)`. O catálogo omite os 3 flags.
- [V] **Limite do Timer**: só dispara **um** `timeout` por quadro. O código faz `time_left += wait_time` uma vez e emite uma vez (`timer.cpp` ~linhas 55–66). Com `wait_time < delta`, timeouts se perdem. O doc do `wait_time` tem o aviso de `< 0.05 s`. Decidir se o Forge replica (paridade) ou acumula (mais correto). Isso é uma **"diferença deliberada"** a registrar.
- [V] `wait_time` tem range `0.001..4096` no inspetor.

---

## 2. ITENS FALTANDO (features reais sem ID no catálogo)

| Item | O que faz | Prioridade | Fonte |
|---|---|---|---|
| **SubtweenTweener / `tween_subtween`** | Aninha um Tween dentro de outro como um passo. O subtween é rodado com o tempo do pai; útil para composição (sequência reutilizável) | P1 (barato, se o Tween for composto) | `scene/animation/tween.h` `SubtweenTweener`, `Tween::tween_subtween` |
| **AwaitTweener / `tween_await`** | Passo que espera um sinal (`set_timeout(t)`). Termina quando o sinal chega, no timeout ou quando o alvo é liberado. Novo em 4.x (confirmado no `register_scene_types.cpp:602`). No Forge: aguardar um evento tipado (F5.x canal de eventos) | P2 (depende do canal de eventos 5.4) | `tween.h` `AwaitTweener`, `doc/classes/AwaitTweener.xml` |
| **Tween: `custom_step`, `set_ignore_time_scale`, `set_process_mode`, `set_pause_mode`, `bind_node`, `interpolate_value`** | Controle manual (testável e determinístico); física vs. idle; pausa; vínculo | P1 (`custom_step` é essencial para testes) | `tween.h` |
| **`PropertyTweener.set_custom_interpolator`** | Função `(t)->t'` substitui o easing | P2 | `tween.h` `_get_custom_interpolated_value` |
| **Interpolação Makima (+ `_ANGLE`)** | Spline que evita overshoot do cubic clássico | P2 | `animation.h` `_makima_interpolate_in_time`, `INTERPOLATION_MAKIMA*` |
| **Easing por chave (`transition`)** | Expoente `Math::ease` por chave de trilha | P1 (afeta formato) | `animation.cpp:2763` `_get_interpolation_weighted_time` |
| **Markers + `play_section*`, `*_with_markers`** | Toca um trecho nomeado da animação | P2 | `animation.h` `MarkerKey`; `animation_player.h` `PlaybackData.start/end_time` |
| **Captura / auto-capture (`capture`, `play_with_capture`, `playback_auto_capture*`)** | Cross-fade a partir do **valor atual** da propriedade (a trilha com `UPDATE_CAPTURE`), não da animação anterior | P1 (é o que faz `play()` suave sem RESET; ver seção 3) | `animation_mixer.cpp:2355` `capture`, `blend_capture` (usa `Tween::run_equation`) |
| **`deterministic` + normalização de peso** | `false` (padrão): pesos normalizados por trilha (`blend / total_weight`); `true`: acumulado a partir do RESET | P1 (decisão de design) | `animation_mixer.cpp:1281` |
| **`callback_mode_discrete` (DOMINANT/RECESSIVE/FORCE_CONTINUOUS)** | Resolve conflito entre trilhas discretas e contínuas durante blend | P1 | `animation_mixer.h` enum; `_blend_apply` ~linha 1984 |
| **`animation_set_next` / `clear_queue` / `queue`** | Encadeamento automático | P1 | `animation_player.h` `animation_next_set`, `playback_queue` |
| **`AnimationLibrary`** (ANI-04 só cita) | Dicionário nome→Animation; chave `"lib/anim"`; biblioteca padrão com nome `""`. Permite trocar/compartilhar bibliotecas entre players | P1 | `scene/resources/animation_library.cpp` (181 l) |
| **Trilha com `track_weights` por caminho / filtros** (AnimationNode filter) | Peso por trilha ao misturar (máscara de camadas) | P2 | `AnimationMixer::PlaybackInfo::track_weights` |
| **`mixer_applied` / `mixer_updated` / `caches_cleared`** | Ganchos pós-aplicação (IK, câmera) | P2 | `AnimationMixer` signals |
| **`AnimationMixer.active` / `callback_mode_process = MANUAL` + `advance()`** | Controle manual do tempo | P1 (testes e cutscenes) | `animation_mixer.h` |
| **`CurveTexture`, `GradientTexture1D/2D`** | Curva/gradiente como textura (partículas, shaders) | P2 | `scene/resources/curve_texture.cpp`, `gradient_texture.cpp` |
| **`Gradient.interpolation_color_space` (incl. OKLAB)** | Interpolação de cor em linear/OKLab | P2 | `gradient.cpp`, `Gradient.xml` |
| **`Curve` `min_domain/max_domain`** | Domínio X além de [0,1] | P2 | `Curve.xml` |
| **`Curve2D.tessellate_even_length`, `sample_baked_with_rotation`** | Pontos uniformes; posição+ângulo numa chamada (usado por PathFollow2D) | P1 | `curve.cpp`, `path_2d.cpp:323` |
| **`PathFollow2D.cubic_interp`** | Interpolação cúbica na amostragem baked | P2 | `path_2d.cpp:360` |
| **`Timer.ignore_time_scale`, `SceneTree.create_timer(process_always, process_in_physics, ignore_time_scale)`** | Timer de disparo único por `await`/callback | P1 | `timer.cpp`, `SceneTree.xml` |
| **`RemoteTransform2D`** | Empurra o transform de um nó para outro (muito usado com câmera/path) | P3 | `scene/2d/remote_transform_2d.cpp` (fora da minha área, mas vizinho) |
| **`Bone2D` + `SkeletonModification2D*`** | Ossos 2D e IK | P3 | `skeleton_2d.cpp`, `scene/resources/2d/skeleton/` |
| **Execução de animação no editor com `reset_on_save`** | Salvar a cena com os valores do RESET, mantendo a edição | P2 (editor) | `animation_mixer.h` `reset_on_save` |

Sobre o que **não** entrar: trilhas 3D e `BlendShape`, compressão de trilha (`compress`, `optimize`), `AnimatedTexture` (deprecated), `SkeletonIK3D`, `AnimationNodeExtension`.

---

## 3. LIÇÕES DE ARQUITETURA

### 3.1 Como o Godot endereça e aplica valores [V]
1. Cada `Animation::Track` guarda um `NodePath path` (`Nó:prop:sub`) e um `concatenated_path` (`StringName`). `track_get_unique_id` = ponteiro do `StringName` + tipo de cache.
2. O `AnimationMixer` tem um **cache de trilhas por ID** (`AHashMap<TrackCacheID, TrackCache*> track_cache`). **Duas animações que animam o mesmo caminho e tipo compartilham um `TrackCache`**: é isso que torna o blend possível. `_update_caches()` percorre **todas** as animações do mixer, resolve cada caminho com `get_node_and_resource` **uma vez** e guarda `object_id` (de nó ou de sub-recurso), `subpath`, `init_value`, `blend_idx`.
3. Por quadro: `_blend_init` zera `total_weight` e seta `value = cast_to_blendwise(init_value)`. `_blend_calc_total_weight` soma os pesos por trilha. `_blend_process` acumula, para cada animação ativa, `value += blend * (v_i − init)` (`subtract_variant` + `blend_variant`). `_blend_apply` escreve com `set_indexed(subpath, cast_from_blendwise(value, tipo_original))`.
4. **O blend não interpola entre A e B. Ele soma deltas a partir de um valor base** (RESET se existir, senão o primeiro valor da trilha **zerado** — `track_value->init_value.zero()`). Com `deterministic=false`, divide-se por `total_weight` (normalização por trilha). Isso trata "faltou a trilha em B" sem tratamento especial.
5. O **mesmo conjunto de operações sobre `Variant`** (`add_variant`, `subtract_variant`, `blend_variant`, `interpolate_variant`, `cast_to_blendwise`, `is_variant_interpolatable`) é usado por **Tween** (`Tween::interpolate_variant` chama `Animation::add_variant` e `Animation::interpolate_variant`) e pelo mixer. Ou seja: **a aritmética de valores é uma camada comum; Tween e Animation só diferem no "quem dirige o tempo".** A captura também usa `Tween::run_equation` (`blend_capture`).
6. Trilhas discretas setam direto dentro de `_blend_process`; contínuas só em `_blend_apply`. O RESET "restaura" no fim: se nenhuma animação contribui mais (`!use_continuous`), o valor volta para `init_value` (lógica de `is_init`).
7. Disparo de chaves discretas/método usa `track_get_key_indices_in_range(time, delta, start, end, looped_flag)` com flags de borda de loop (`LOOPED_FLAG_END/START`), para não disparar duas vezes nem perder a chave na volta do loop. É a parte mais sutil e onde mais há bug.

### 3.2 O que isso implica para o Forge (ECS, sem NodePath) [I, com base no acima]
**Mecanismo de endereçamento.** Recomendo **key path tipado + acessor gerado/registrado no registro de componentes**, não closures soltas nem `WritableKeyPath` cru:
- `WritableKeyPath<C, V>` do Swift é tipado, mas (a) não é `Codable`/serializável, (b) não tem nome estável, (c) não dá para listar campos por reflexão, (d) `Mirror` só lê. Nem o Swift 6 oferece caminho de escrita por string.
- Portanto o **registro (1.3) deve ser a fonte**: para cada campo animável, uma entrada `FieldDescriptor { name: "position.x", valueType: .vec2/.float/.color…, get: (inout C)->AnimValue, set: (inout C, AnimValue)->Void, animatable: Bool, interpolation: linear|discrete }`. O "caminho" da trilha fica como **dados**: `(entityID estável, componentName, fieldPath: "modulate.a")`, serializável em `.forge.json`.
- Na primeira reprodução, **resolver (entidade, componente, campo) para um `Resolved` (índice de arquétipo/coluna + closure `set`)** e cachear por `TrackKey` compartilhado entre animações, exatamente como `track_cache` do Godot. A invalidação é feita quando entidade ou componente some (hooks de ciclo de vida F1.05 OnAdd/OnRemove) ou quando o layout de arquétipos muda.
- Closures: boas como **implementação** do acessor, ruins como **API/formato** (não serializam). Para animação em código (como `tween_property`), aceitar `WritableKeyPath` tipado como açúcar que é convertido para descritor se existir no registro, ou chamar direto um closure `(V)->Void` (equivalente a `tween_method`).

**Subcaminhos (`modulate:a`, `position:x`).** São muito usados (fade de alfa, mover só em x). O registro deve suportar **campos compostos**: descritores filhos para componentes de vetor/cor (`x/y`, `r/g/b/a`), ou o `FieldDescriptor` do pai declarar seus "subcampos". Sem isso, toda animação de alfa exige animar a `Color` inteira e conflita no blend.

**Efeitos colaterais do set.** Animar `Transform` precisa marcar o cache sujo (3.1: `GlobalTransform` com cache sujo). O setter do descritor tem que passar pelo mesmo caminho de mutação que o resto do jogo (ou o sistema de animação roda antes do sistema de propagação na mesma fase do Schedule). Exigir isso como requisito de 1.3/3.1.

**Representação de trilhas e cache.**
- Clipe = dados puros (`struct AnimationClip: Codable`, `[Track]`, chaves ordenadas por tempo, busca binária). Tipos: `value(TypedKeys)`, `method`, `bezier`, `audio`, `animation`. Para desempenho, chaves em arrays tipados (`[Float]`, `[SIMD2<Float>]`, `[Color]`) em vez de `[AnimValue]` enum, evitando boxing por quadro. O Godot usa `Variant` (dinâmico) e é lento nisso; Swift tem a chance de fazer melhor.
- O mixer vira um **sistema** com um componente `AnimationPlayer` por entidade e um estado de execução (não serializado) com o cache de trilhas. O mixer deve ser um só (como `AnimationMixer`), com o player e um futuro graph (ANI-06) como "produtores de `AnimationInstance{clip, time, delta, weight, trackWeights}`". **Separe esses dois desde o início**: `AnimationMixer` (blend + aplicação) vs. `AnimationPlayer` (fila, fade, sinais). O Godot fez a separação depois (AnimationTree precisou dela), com `compat.inc` para migrar.

**Blend de várias animações sobre o mesmo campo.** Reproduzir o algoritmo do Godot (soma de deltas sobre o `init`/RESET + normalização de peso opcional) em vez de inventar lerp A↔B. Vantagens: é o que dá "RESET", "faltou trilha", "aditivo" (Add2/Add3/Sub2) e "camadas por máscara" quase de graça, e produz os mesmos resultados do Godot. Exigências sobre o tipo de valor: `AnimValue` precisa de `+`, `−`, `scaled(by:)`, `zero`, e `interpolate` (incluindo Quaternion/ângulo via `interpolate_via_rest`). Esse "protocolo de álgebra de valores" (`BlendableValue`) deve existir **antes** de Tween e Clipe (F2.01), em 3.0 ou F2.01, e ser usado pelos dois.

**Tween separado do sistema de animação?** Separe o **agendamento** (Tween é uma sequência imperativa de "tweeners", sem clipe, sem cache de blend, sem RESET; o Godot os mantém em classes separadas: `tween.cpp` 1.006 linhas vs. `animation_mixer.cpp` 2.636) e **compartilhe** a álgebra de valores e o easing. Vários detalhes:
- Tween **escreve direto, sem blend**; duas tweens na mesma propriedade "brigam" (última escrita vence). Isso é a semântica do Godot e deve ser preservada e documentada (não tentar integrar ao mixer).
- Tween precisa de **vínculo a entidade** (morrer junto) e **modo de pausa/processo**. No ECS: componente `Tweens` (ou um `TweenRunner` resource) iterado por sistema, com `bound: Entity?` e checagem de vivacidade por quadro. Decidir se é valor (`struct` em componente) ou referência; a API encadeada `tween.property(...).to(...)` do Godot favorece classe com handle. Recomendo: **handle `TweenID` + API encadeada que grava em um `TweenRunner` resource** (sem ciclo de retenção, cancelável).
- Como em Godot, o restante do passo (`rem_delta`) deve propagar entre steps.
- `tween_callback` precisa de um alvo "chamável": em Swift é closure (`@Sendable`?, Swift 6: avaliar isolamento). Closures em Tween são aceitáveis (não serializam, e o Godot também não serializa Tween). Mas o **`MethodTrack` de clipe precisa ser serializável**, então usa **nome de evento/comando registrado** (ex.: `AnimationEvent(name: "footstep", args: [...])`, entregue a um canal de eventos tipado, 5.4), nunca closure.

**Trilhas de método/eventos.** Substituir "chamar método por nome" por **evento tipado** com nome e argumentos `AnimValue`, entregue a sistemas que o consomem. Casa com o "sem sinais por string" do PLANO 5.4. **Isso cria uma dependência de F2.07 em um canal de eventos (hoje 5.4, fora da Onda 2).**

**Ordem da proposta.** F2.01 → F2.02 → F2.03 → F2.05 → F2.06: *quase* certa; ver seção 4 para os ajustes (precisa "álgebra de valores" antes de F2.02/F2.05; F2.03 é independente e pode ir primeiro; F2.05 precisa de requisitos extras em 1.3).

### 3.3 Requisitos adicionais para a etapa 1.3 (registro) [I]
A frase atual de 1.3 ("nome, campos, tipos") **não basta** para animar. Acrescentar como requisitos (dependência da Fase 1):
1. **Acessores por campo** `get/set` tipados e type-erased (`AnimValue`), com nome de caminho estável (`"transform.position.x"`), não só metadados de leitura para inspetor.
2. **Tipo de valor como enum fechado** (`float, int, bool, vec2, color, string, enum, rect, assetRef…`) com declaração de **interpolável/discreto/ângulo** (para `LINEAR_ANGLE` e para rotação) e **unidade/intervalo** (inspetor e clamp).
3. **Subcampos** (x/y, r/g/b/a) ou regra de decomposição automática para vetores e cores.
4. **Marcação `animatable`/`readOnly`** e callback **`didMutate`** (para marcar transform sujo, invalidar caches).
5. **Resolução por entidade sem custo por quadro:** API para obter um "ponteiro de escrita" ou coluna do arquétipo por `(Entity, componentName)` + versionamento do registro para invalidar o cache.
6. **Identificação estável** de componente/campo que sobreviva a renomeações (nome JSON é a chave; prever `aliases` para migração, 1.7).
7. **Geração dos acessores sem boilerplate** (macro Swift ou protocolo com `static var fields`); um registro feito à mão para 100+ campos vai apodrecer. Avaliar macro `@Component` nesta etapa, porque o inspetor (6.5) e o JSON Schema (1.10) também se beneficiam.
8. Componentes de usuário: mesma API, pois os jogos vão animar seus próprios campos.
Sem (1)–(5), F2.05 vira retrabalho na Fase 1 (regra do roadmap: "cada feature já nasce serializável e editável").

---

## 4. PROBLEMAS DE ORDEM / DEPENDÊNCIA

- **F2.05 (clipe + trilhas) depende só de "1.3"** [V na tabela]. Faltam: **3.0** (vetor, cor e lerp), **F2.01** (easing por chave `Math::ease`, Bézier/curva), **1.1/1.2** (o clipe é um recurso serializável no `.forge.json`/`.forge.anim.json`; não há item de formato para "recursos" até F5.06 `DataAsset`, que vem na Onda 5), **F1.05** (hooks de ciclo de vida para invalidar cache de trilhas) e **F1.02** (tempo/pausa/time scale, como o mixer tem `callback_mode_process` e o `AnimationPlayer.speed_scale`). **Inferência**: adicionar F2.01, F1.02 e F1.05 em "Depende" e tornar explícito o item do formato de recurso de animação.
- **F2.02 (Tween) depende de F2.01 e F1.02** — correto, mas falta **F1.05** (morrer com a entidade; o roadmap já diz "morre junto com a entidade") e **o protocolo `BlendableValue`** (Tween usa `add_variant/interpolate_variant`). Além disso, Tween escreve propriedades: precisa dos **acessores do registro (1.3)**, se `tween_property` aceitar nome; se aceitar só closure/`WritableKeyPath`, não precisa. **Decidir**. O Godot usa NodePath string em `tween_property`. **A consequência de usar closure/KeyPath no Tween: dá para entregar F2.02 antes de 1.3**, o que desacopla a Onda 2 de uma dependência da Fase 1.
- **F2.03 (SpriteFrames/AnimatedSprite) depende de 3.5** [V]. Só depende de sprite batch, textura e tempo (F1.02). Pode e deve vir **antes** de F2.02 (entrega visível imediata e zero dependência do registro). Além disso, no Godot, `AnimatedSprite2D` e `AnimationPlayer` interagem (o player anima `frame`/`animation`/`frame_progress`): **só F2.05 em diante testa** essa combinação. Incluir no teste de aceitação de F2.05: "animar `AnimatedSprite.frame` via trilha discreta e `frame_progress`".
- **F2.04 (Aseprite) depende de F2.03** — ok. Mas depende também de **3.4** (atlas/`forge atlas`) e **F5.08** (protocolo de importadores, Onda 5), que vem depois. Ou F2.04 define o protocolo mínimo, ou a dependência fica invertida. Tags Aseprite têm direção (`forward/reverse/pingpong`) → mapeia em `loop_mode` NONE/LINEAR/PINGPONG + `play_backwards`; duração por quadro em ms ≠ fps + duração relativa (converter com `fps` fixo e `duration` relativo).
- **F2.06 (AnimationPlayer) depende só de F2.05** [V]. Precisa também de **F2.01** (`Tween::run_equation` para captura/crossfade), **F1.02** (`speed_scale`, modos physics/idle/manual, pausa) e, para `RESET`, de uma política do registro (valor inicial "de fábrica" do componente). Outra lacuna: **`AnimationLibrary` + `play_section` + `capture`** não estão na saída verificável.
- **F2.07 (método/Bézier/áudio/eventos) depende de 3.12** — insuficiente. Trilhas de método/evento exigem o **canal de eventos tipado** (PLANO 5.4, sem ID no roadmap na Onda 2 — [V] não achei F-item de eventos; F1.05 é só hooks). Trilha de áudio exige mixagem polifônica + **F6.01 (Mixer com barramentos)**, na Onda 6 (o Godot usa `AudioStreamPolyphonic` + `bus`). **Sugestão**: dividir F2.07 em (a) método/evento + Bézier (depende do canal de eventos), (b) áudio (depende de F6.01).
- **F2.08 (Curve2D/PathFollow) depende só de F2.01** — falta **3.0/3.1** (Transform2D, rotação) e, para `PathFollow` como componente, F1.05 + 3.1 (atualiza `Transform`). Também `Curve2D` entra em F10.02 (`Geometry2D`): `Path2D` usa `Geometry2D::get_closest_point_to_segment` (`path_2d.cpp:77`), mas só no editor/debug **[V parcial]**.
- **F1.07 (Timer) depende de F1.02** — correto. Mas o `Timer` é usado por F2.10 (coyote), e o `Timer` do Godot é `Node`: no Forge, componente + sistema. Regra do Godot (um `timeout` por quadro) deve ser decidida.
- **F2.01 (Easing, Curve, Gradient) está marcado M, dep. 3.0** — ok, mas `Gradient` com OKLAB/linear exige funções de cor em 3.0 (MTH-xx `Color`) [I].
- **5.3 do PLANO ("Tween e timers") e Onda 2 F2.02**: duplicidade de ID entre `PLANO.md` fase 5 (substituída) e roadmap. OK, mas conferir que 5.3 foi removido na substituição.
- **3.1/3.3 do PLANO** devem registrar, como requisito, (a) ordem fixa dos sistemas: *input → gameplay → animação → propagação de transform → render* (o Godot aplica animação em `process_frame` ou `physics_frame` por `callback_mode_process`, e o resultado só é visto após o mesmo quadro se a animação roda antes do transform; se rodar depois, 1 quadro de atraso) e (b) pausa por grupo (`pausable`), porque `Tween.pause_mode` e `Timer`/`AnimationPlayer` dependem dela (F1.02).
- **Ordem recomendada [I]:** F2.01(+álgebra de valores) → **F2.03 (SpriteFrames)** → F2.02 (Tween, com KeyPath/closure, dependência 1.3 opcional) → F2.05/F2.06 (juntas: um clipe sem mixer não é testável) → F2.07a → F2.08 → F2.07b → F2.04. E dividir F2.06 em "player" + "mixer/blend/captura".

---

## 5. ESFORÇO

### Evidência (`wc -l`, Godot 4.8-dev) [V]

| Bloco | Arquivos | Linhas |
|---|---|---|
| **Animation (recurso)** | `scene/resources/animation.cpp` 6.935 + `.h` 680 | **7.615** |
| **AnimationMixer** | `animation_mixer.cpp` 2.636 + `.h` 507 | **3.143** |
| **AnimationPlayer** | `animation_player.cpp` 1.087 + `.h` 261 | **1.348** |
| AnimationLibrary | `animation_library.cpp` | 181 |
| **Núcleo (clipe + mixer + player + lib)** | | **≈ 12.300** |
| **Tween + easing** | `tween.cpp` 1.006 + `tween.h` 359 + `easing_equations.h` 444 | **1.809** |
| AnimationTree (base) | `animation_tree.cpp/h` | 1.754 |
| BlendTree | `animation_blend_tree.cpp/h` | 2.511 |
| StateMachine | `animation_node_state_machine.cpp/h` | 2.268 |
| BlendSpace1D/2D | `…_1d` 792 + `…_2d` 1.183 | 1.975 |
| **Família AnimationTree total** | | **≈ 8.500** |
| Curve/Curve2D/Curve3D | `curve.cpp` | 2.398 (sem headers) |
| Gradient | `gradient.cpp` | 223 |
| SpriteFrames | `sprite_frames.cpp` | 309 |
| AnimatedSprite2D | `animated_sprite_2d.cpp` | 703 |
| Path2D + PathFollow2D | `path_2d.cpp` | 502 |
| Timer | `timer.cpp` | 250 |
| Skeleton2D + modificações | 846 + 3.486 | 4.332 |
| **Editor de animação** | `editor/animation/*.cpp` | **24.870** (track editor 10.084; Bézier 2.757; player 2.548; state machine 2.250) |
| Testes do Godot | `tests/scene/test_animation*.cpp` + curve/gradient/path/sprite_frames/timer | ≈ 2.050 (nenhum de Tween) |

Observação: as linhas incluem 3D (trilhas de posição/rotação/escala 3D, blend shape, compressão, esqueleto 3D, root motion 3D), áudio/polifonia e lógica de editor (`TOOLS_ENABLED`). Uma versão 2D pode ser **~40–50% menor [I]**, mas reproduzir o comportamento (blend, caches, bordas de loop) é o custo real, não as linhas.

### Onde o Forge subestimou [I, com base nos números]

| ID | Forge | Minha estimativa | Motivo |
|---|---|---|---|
| F2.01 Easing/Curve/Gradient | M | **M** (ok) se Curve2D sair; **L** com Curve2D baked, tessellate, closest point | `curve.cpp` 2.398 l; equações 444 l são mecânicas |
| F2.02 Tween | M | **M–L** | 1.809 l; semântica de steps paralelos/loops/delta sobrante e vínculo/pausa; SubtweenTweener e AwaitTweener, se entrarem; sem suíte de testes para copiar |
| F2.03 SpriteFrames/AnimatedSprite | M | **M** (ok) | 1.012 l; cuidado com `frame_progress` e ping-pong com velocidade negativa |
| F2.05 Clipe + trilha de propriedade | L | **L–XL** | `animation.cpp` 6.935 l (parte 2D menor); o difícil é cubic/makima com `loop_wrap`, `find_key` modes, `get_key_indices_in_range` com looped flags, tipos não interpoláveis — **mais** o desenho do acessor por campo (seção 3.3), que o Forge trata como "1.3" |
| F2.06 AnimationPlayer | **M** | **XL** | `mixer` 3.143 + `player` 1.348 + `animation` (parte de blend/captura). Mixer: cache de trilhas, blend determinístico/normalizado, RESET, captura, modos discretos, método/áudio/animação. **Esta é a maior subestimativa.** O "player" sozinho é M; o mixer é L–XL. |
| F2.07 Método/Bézier/áudio | M | **L** | método = evento tipado (depende de 5.4); áudio polifônico e `use_blend`; Bézier com handles e `bezier_track_interpolate` |
| F2.08 Curve2D/PathFollow | M | **M** | `path_2d.cpp` 502 l + parte de `curve.cpp`; ok se F2.01 já tiver Curve2D (então F2.01 deve ser L) |
| F2.04 Aseprite | M | **M** | parser de formato binário + atlas + tags; ok |
| ANI-13 Editor de animação (Fase 6) | — | **XL** (vários meses) | `editor/animation` = 24.870 l; o track editor 10.084 l. SwiftUI com linha do tempo, Bézier, snapping, onion skin, cópia de trilhas |
| ANI-06 AnimationTree | P2/backlog | **XL** | ≈ 8.500 l + 4.000+ l de editor; decisão de deixar no backlog é **correta** |
| F1.07 Timer | S | **S** | 250 l; decidir regra de timeout por quadro |

Soma do bloco "animação sem AnimationTree", Onda 2 do roadmap (F2.01–F2.08): o roadmap diz ≈ 8–9 semanas para a Onda 2 inteira (inclui câmera, parallax, line, ysort). Só a animação (F2.01–F2.08) somada por mim: **M+M+M+(L–XL)+XL+L+M+M ≈ 14–20 semanas-pessoa [I]**. Logo, a Onda 2 está **subestimada em ≈ 1,5–2×** se o alvo for paridade comportamental com o Godot, ou precisa de um recorte explícito ("mixer simples v1, sem captura/deterministic/discrete modes").

### Recorte sugerido para v1 do mixer [I]
1. Trilhas: `value` (contínua/discreta/nearest), `method→evento`, `animation`. Adiar `bezier`, `audio`, `makima`, `markers`.
2. Blend: soma de deltas sobre RESET com **normalização ligada** (`deterministic=false`), crossfade entre duas animações no player, **sem** `callback_mode_discrete` configurável (fixar RECESSIVE).
3. Captura: adiar (mas prever `UPDATE_CAPTURE` no formato).
4. Sinais: `started/finished/changed`, `looped` como extensão opcional (o Godot não tem).
5. Guardar no formato `.forge.json` os campos que o Godot tem (`transition` por chave, `interpolation`, `loop_wrap`, `update_mode`) mesmo que o v1 ignore alguns, para não quebrar o formato depois.

---

## Resumo do que não verifiquei
- Não li `core/math` (MTH-xx) nem a fundo `animation_tree.cpp`, `animation_blend_tree.cpp`, `state_machine.cpp`; usei só contagem de linhas e a lista de classes registradas.
- Não li linha a linha `animation_player.cpp` (li o header, grep de blend times, e docs XML). A ordem exata de busca de blend times é [V parcial].
- As estimativas de tempo (seção 5) são inferências minhas a partir de tamanho de código; não medi produtividade.
- Não verifiquei plugins externos de Aseprite.
