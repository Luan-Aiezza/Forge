# Revisão técnica: núcleo do motor, cenas e árvore (CORE, SCN, XFM dependentes da árvore)

Base: Godot 4.8-dev (master) em /Users/luan/Documents/GitHub/godot. Convenção: [V] = verificado lendo o código/doc citado; [I] = inferência minha (não confirmada no código). Não modifiquei nenhum arquivo do Forge nem do Godot.

---

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**CORE-01 (loop principal)** [V]
- O catálogo cita só "limite de passos por quadro". No Godot o padrão é `physics/common/max_physics_steps_per_frame = 8` (main/main.cpp:2235). Quando o limite estoura, os passos excedentes são **descartados** (main.cpp:4982-4986: `process_step -= (physics_steps - max) * physics_step`), sem acúmulo de dívida. Isso é o que evita a espiral da morte; o catálogo não diz que o tempo é perdido.
- Faltam no item: `physics_jitter_fix` (0.5, main.cpp:2236), `application/run/delta_smoothing` (true, main.cpp:2249) e `--fixed-fps`. O número de passos não é só `floor(acumulador/passo)`: `MainTimerSync::advance_core` (main/main_timer_sync.cpp:349-429) mantém um histórico de "passos típicos" para que quadros com jitter não alternem 1,2,1,2 passos. O `process_step` entregue a `_process` também é suavizado/limitado (`advance_checked`, main_timer_sync.cpp:432+), ou seja, **não é o tempo real do quadro**.
- A ordem real do quadro (ver seção 3) não aparece em lugar nenhum do catálogo.

**CORE-02 (escala de tempo)** [V]
- Correto em essência (`Engine::get_effective_time_scale`, core/config/engine.cpp:150), mas há detalhes: o `time_scale` multiplica o **delta passado** a `_process`/`_physics_process` (main.cpp:5028, 5089); a **taxa** de passos físicos não muda (o acumulador usa tempo real). Existem dois fatores: `_user_time_scale` e `_game_time_scale` (engine.cpp:45-48); o do usuário também escala `max_physics_steps`. Timers e tweens têm `ignore_time_scale` (scene_tree.cpp:794-825) e usam `Engine::get_process_step()` (tempo não escalado).
- Existe o conceito de "congelar" o time scale (`set_freeze_time_scale`, engine.cpp:432), usado por `SceneTree.set_suspend`, que não está no catálogo (ver seção 2).

**CORE-03 (pausa / process_mode)** [V]
- Lista de modos correta (node.h:79-85). Imprecisões/omissões:
  - `tree.paused = true` **também desativa o servidor de física** (`PhysicsServer2D::set_active(false)`, scene_tree.cpp:1150-1157). Portanto um corpo com `PROCESS_MODE_ALWAYS` continua recebendo `_physics_process`, mas **não é simulado** enquanto pausado. É uma pegadinha conhecida que o Forge deve decidir conscientemente.
  - O modo `DISABLED` não só para o processamento: dispara `NOTIFICATION_DISABLED/ENABLED` (node.h:475-476) e `CollisionObject2D` reage removendo-se da simulação (presente em scene/2d/physics/collision_object_2d.cpp; a chamada exata não foi lida linha a linha, [I] quanto ao efeito preciso).
  - Há notificações `NOTIFICATION_PAUSED/UNPAUSED` por nó, disparadas só quando o `can_process` efetivo muda (node.cpp:726-745).
  - `INHERIT` é resolvido via um ponteiro em cache `process_owner` (node.cpp:911-922); a raiz não pode ser INHERIT (vira PAUSABLE, node.cpp:122-128). Cena/árvore sem pai = "pausável".

**CORE-04 (ordem de execução)** [V] — **erro conceitual.**
- O catálogo mapeia `process_priority` por **nó** para "prioridade por **sistema**". No Godot a prioridade é **por instância** (`Node::data.process_priority` e, separadamente, `physics_process_priority`, node.cpp:1151-1200), e o desempate é a **ordem da árvore** (`ComparatorWithPriority`, node.h:190-196: prioridade, depois `is_greater_than`). Muito código de jogo depende de "pai antes dos filhos / irmão de cima antes do de baixo". Em ECS isso **não vem de graça** (ver seção 3).
- Prioridade de process e de physics_process são valores distintos (`process_physics_priority`).

**CORE-05 (ritmo de quadros)** [V]
- "Modo de baixo consumo (só redesenha ao mudar)": correto para o **desenho** (main.cpp:5118-5121: se `low_processor_usage_mode` e nada mudou, pula `RenderingServer::draw`), mas a simulação (`process`/`physics_process`) **continua rodando todo quadro**; o modo também dorme `low_processor_mode_sleep_usec` (padrão 6900, main.cpp:2246-2247). Não é "ocioso até evento".
- Falta `application/run/frame_delay_msec` (main.cpp:2854) e `max_fps` como configuração do projeto (main.cpp:2237, padrão 0 = ilimitado).
- No Forge/Apple isso é dominado por `CADisplayLink`; o item está marcado MVP corretamente, mas o comportamento "não acumula mais que N passos por quadro" tem de estar na mesma etapa (3.3).

**CORE-06 (contadores)** [V]: existem `physics_frames`, `process_frames`, `frames_drawn`, `physics_interpolation_fraction`, `get_process_step` etc. (engine.cpp/.h). Fora o `fps`, há também "tempo de process/physics por quadro" alimentando `Performance`. OK.

**CORE-07 (interpolação de física, "4.3+")** [V/I]
- O catálogo diz "interpolar transforms entre passos fixos" e mapeia para "sistema de interpolação no snapshot". Verificado: em 2D isto **não** é feito na árvore; é feito **no servidor de render** (`RendererCanvasCull`, servers/rendering/renderer_canvas_cull.cpp:352-356, 640-646, 2757-2785), com `xform_prev`/`xform_curr` **locais** por canvas item e fração vinda de `Engine::get_physics_interpolation_fraction()`. (O `SceneTreeFTI` em scene/main/scene_tree_fti.cpp é só **3D**: usa `Node3D`.) O rótulo de versão "4.3+" eu não consegui confirmar no repositório (não há changelog aqui) -> [I].
- Omissões: modo **por nó** `physics_interpolation_mode` (INHERIT/ON/OFF, node.xml:1061-1066; raiz = ON), `reset_physics_interpolation()` (node.cpp:976), flag global `physics/common/physics_interpolation` (padrão **false**, ProjectSettings.xml:2722) e `SceneTree.physics_interpolation`. Reset automático ao entrar na árvore (canvas_item.cpp:435-446) e ao mudar `top_level` (canvas_item.cpp:611). Interpola também luzes e oclusores 2D.

**CORE-08 (autoloads)** [V]
- "Recursos de mundo" como equivalente perde a semântica: autoload é um **Node (ou cena inteira) filho da raiz**, instanciado em `Main::start` (main.cpp:4526-4583) **antes** da cena principal; todos são criados primeiro e só então adicionados (`to_add`, "defer so references are all valid on _ready()", main.cpp:4578-4584). Eles participam da árvore: recebem `_process`, obedecem `process_mode` (muito usado com `ALWAYS` para menu de pausa/música), recebem notificações e têm filhos. Um `resource(T.self)` é só dados; não cobre "autoload que roda lógica e sobrevive à troca de cena".
- O autoload pode ser **cena** ou script; a ordem é a da lista de projeto (não investiguei como a ordem é persistida; `get_autoload_list()` devolve um `HashMap`, main.cpp:4528 -> [I] a ordem é tratada por ProjectSettings).

**CORE-09 (concorrência)** [V]
- Omite `process_thread_group` / `process_thread_messages` (Node): processamento de nós em subthreads (scene_tree.cpp:1254-1330) e `call_deferred_thread_group`. Também `call_deferred` passa pela `MessageQueue` (core/object/message_queue.cpp, 514 linhas), com pontos de flush bem definidos (seção 3).

**CORE-10 (Timer / SceneTreeTimer)** [V]
- `Timer`: o nó atualiza em `NOTIFICATION_INTERNAL_PROCESS/PHYSICS_PROCESS` (timer.cpp:53-93). Repetição faz `time_left += wait_time` e emite **no máximo um `timeout` por quadro**; se o delta > wait_time os timeouts extras são perdidos (doc Timer.xml:67). O cat��logo não diz isso. `wait_time <= 0` é erro (timer.cpp set_wait_time).
- Falta `ignore_time_scale` (Timer e SceneTreeTimer) e `process_always`/`process_in_physics` em `create_timer` (SceneTree.xml:77-84). **Padrões diferentes:** `SceneTreeTimer` tem `process_always=true` (ignora pausa) por padrão; o nó `Timer` respeita o `process_mode`.
- `SceneTreeTimer` só é processado **depois** de todos os nós (scene_tree.cpp:730 e 661).

**CORE-11 (grupos)** [V]
- `get_nodes_in_group` devolve em **ordem da árvore** (ordena com `Node::Comparator`, scene_tree.cpp:352-353). Faltam: `call_group_flags` com `GROUP_CALL_REVERSE | DEFERRED | UNIQUE` (scene_tree.h:302-305), `notify_group`, `set_group`, `get_first_node_in_group`, `get_node_count_in_group`. "Persistente" só afeta se o grupo é salvo na cena (packed_scene.cpp:1079-1100).

**CORE-12 (ciclo de vida)** [V]
- Ordem real: `NOTIFICATION_PARENTED` -> `ENTER_TREE` (**pai primeiro**, node.cpp:341-389) -> `_enter_tree` -> sinais `tree_entered` e `child_entered_tree` -> ... -> `POST_ENTER_TREE` + `READY` (**filhos primeiro**, node.cpp:323-339) -> sinal `ready`. Saída: `_exit_tree`/`tree_exiting`/`EXIT_TREE` em **ordem reversa** dos filhos (node.cpp:410-457), depois `tree_exited` e `UNPARENTED`.
- `_ready` dispara **uma vez** por vida do nó (`ready_first`, node.cpp:334-337), mesmo que o nó seja removido e re-adicionado (ou use `request_ready()`); `POST_ENTER_TREE` dispara a cada entrada.
- Mapear para "`EntityAdded/Removed` + `OnAdd` hooks" (F1.05) é insuficiente: faltam a ordem pai/filho, o "ready uma vez" e o bloqueio de mutação (node `blocked`, ver seção 3).

**CORE-13 (notificações do app)** [V]
- Existem `NOTIFICATION_APPLICATION_RESUMED/PAUSED/FOCUS_IN/FOCUS_OUT`, `OS_MEMORY_WARNING`, `WM_CLOSE_REQUEST`, `WM_GO_BACK_REQUEST`, `APPLICATION_PIP_MODE_*` (node.h:483-508); a árvore as repassa a todos os nós (scene_tree.cpp:915-945). Em `FOCUS_OUT` o Godot **libera teclas pressionadas** (`Input::release_pressed_events`).
- **Não encontrei** pausa automática ao perder foco no código do Godot (só a notificação). O PLANO 3.3 diz "pausa ao perder foco" como requisito; isso é decisão do Forge, não paridade. Marcar como extensão.
- `auto_accept_quit` e `quit_on_go_back` (scene_tree.cpp:881-900, main.cpp:4660) controlam se fechar a janela sai automaticamente; falta no catálogo (CORE-14).

**CORE-15 (configurações do projeto)** [V]: faltam itens que o motor lê e que o catálogo não lista: `application/run/main_scene`, `main_loop_type` (main.cpp:4362, 4391), `physics/common/*` (ticks, max steps, jitter_fix, physics_interpolation), `application/config/auto_accept_quit`, `low_processor_mode`, stretch/`content_scale` (main.cpp:4660+), autoloads.

**CORE-16 (headless)** [I]: não li a parte de `--headless`. Mas cabe notar que o `Main::iteration` chama `RenderingServer::draw` condicionalmente (`wants_present`, main.cpp:5107-5125); um driver de simulação sem janela precisa de um `step(n)` determinístico que o catálogo não pede.

**SCN-01 (árvore de nós)** [V]
- "nomes únicos entre irmãos": o Godot **renomeia automaticamente** em colisão (nomes `@Classe@N` ou, com `force_readable_name`, `Nome2`; node.cpp:1539-1570). `owner` tem regras próprias (ver SCN-05).
- Omissões: **filhos internos** (`InternalMode` FRONT/BACK, node.cpp:1664-1689; `get_children(include_internal)`), `add_sibling`, `replace_by`, `find_children`, `find_parent`, `is_ancestor_of`, `is_greater_than`, `propagate_call`, `propagate_notification`.
- `reparent(new_parent, keep_global_transform=true)` (default true, Node.xml:846-855) é implementado como `remove_child` + `add_child` (node.cpp:2107-2108): **dispara exit_tree/enter_tree**, preserva `owner` se ainda alcançável, e `_ready` não roda de novo. Só `Node2D/Node3D/Control` suportam manter o transform global.
- `add_child`/`remove_child` são **proibidos** enquanto o pai está "ocupado" (`data.blocked > 0`, node.cpp:1721, 1750) -> erro "use call_deferred". Isso é regra de projeto que o Forge precisa replicar (seção 3).

**SCN-02 (cena como arquivo)** [V/I]: `.tscn` tem também `[editable path=…]`, `[connection …]`, `index=`, `groups=`, `unique_id` e versão `format=3` (presentes no modelo do SceneState, packed_scene.h:38-130). Também existe o binário `.scn`. Não li o parser (resource_format_text.cpp, 2239 linhas) para detalhar a sintaxe -> [I] quanto à sintaxe exata.

**SCN-03 (instanciar)** [V]: `PackedScene.instantiate(edit_state)`; a instanciação **não** adiciona à árvore. O catálogo mapeia `Prefab.instantiate(into:)`, que já insere. Diferença deliberada aceitável, mas registrar: no Godot, instanciar e adicionar são dois passos, e as propriedades podem ser alteradas **antes** de entrar na árvore (antes de `_enter_tree`/`_ready`), que é o padrão idiomático para "spawn com parâmetros".

**SCN-04 (cenas herdadas, P2)** [V] — **prioridade/forma questionável.** No SceneState, herança é o **mesmo mecanismo** de instanciar: a raiz tem `base_scene_idx` e os nós herdados são `TYPE_INSTANTIATED` (packed_scene.cpp:296-305, 349-382). Se o Forge projetar bem os overrides em 1.5, herdar é quase grátis; se projetar mal, vira retrabalho. Ver seção 4.

**SCN-05 (sobrescrita em instância / Editable Children)** [V] — **imprecisão.**
- "Editable Children" é uma **flag de editor** que decide o que é *salvo* (`editable_instances`, packed_scene.cpp:868-883). O formato de arquivo guarda qualquer alteração em nós internos de uma instância como um nó `TYPE_INSTANTIATED` (reusa o nó existente pelo nome/caminho) com **somente as propriedades diferentes do padrão da pilha de estados** (`states_stack`, packed_scene.cpp:908, 1049-1065). Portanto no Forge o modelo de dados de `overrides` por caminho de ID interno já cobre "editable children"; a flag é UX do editor (etapa 6.10).
- O que o catálogo/PLANO não cobre e o Godot guarda: **adicionar** nós dentro de uma instância, **reordenar** (`index` salvo quando o pai é de cena instanciada, packed_scene.cpp:890-900), **grupos** adicionais (delta vs base, 1079-1100), **conexões** de sinal adicionais, e **remover** nós da instância (não há registro de remoção: o nó some e, se a base muda, o Godot avisa "has vanished", packed_scene.cpp:378-381).
- Propriedades "pinned" e propriedades com NodePath (`FLAG_PATH_PROPERTY_IS_NODE`, resolvidas depois, `deferred_node_paths`, packed_scene.cpp:445-465) existem porque referências entre nós precisam de 2ª passada. O Forge terá o equivalente para referência `Entity`-para-`Entity` em JSON (ID estável -> `Entity`, resolvido após criar tudo).

**SCN-06 (trocar de cena)** [V]
- Correto em linhas gerais. Precisão: `change_scene_to_*` **remove a cena atual imediatamente** (`root->remove_child`), guarda o id e **só libera/adiciona a nova no fim do `process`** (`_flush_scene_change`, scene_tree.cpp:1691-1715, chamado em scene_tree.cpp:726-728, **antes** de timers/tweens). Chamadas repetidas enfileiram descartando a pendente (1735-1745). Há também `change_scene_to_node` e `unload_current_scene`.
- O carregamento de `change_scene_to_file` é **síncrono** (`ResourceLoader::load`).

**SCN-07 (destruição adiada)** [V]
- "ao fim do quadro" é impreciso: a fila (`delete_queue`) é esvaziada **no fim de cada tick de física e no fim de cada `process`** (scene_tree.cpp:668 e 736), ou seja, pode ocorrer várias vezes por quadro de render.
- Entre `queue_free()` e o esvaziamento, o nó **continua na árvore e continua processando** (não achei nenhuma checagem de `queued_for_deletion` em `_process_group`, scene_tree.cpp:1193-1252) -> [V por ausência], e só tem a flag `is_queued_for_deletion`.
- Liberar um nó **sempre** libera toda a subárvore, do último filho ao primeiro (node.cpp:308-312). O "`Commands.destroy(recursive)`" do catálogo sugere opção; para paridade é sempre recursivo.

**SCN-08 (duplicar)** [V]: flags em Node.xml:1385-1394: `DUPLICATE_SIGNALS`, `GROUPS`, `SCRIPTS`, `USE_INSTANTIATION` (4º flag ausente no catálogo). Duplicar com `USE_INSTANTIATION` preserva vínculo com a cena-origem.

**SCN-09 (sinais)** [V]
- Flags reais (object.h:355-362): `DEFERRED, PERSIST, ONE_SHOT, REFERENCE_COUNTED, APPEND_SOURCE_OBJECT, INHERITED`. Catálogo cobre 2 de 6. `bind`/`unbind` em `Callable` (core/variant/callable_bind.cpp) também faltam.
- "argumentos tipados" não é propriedade do sinal do Godot: em tempo de execução os sinais são Variant; a tipagem é só do GDScript. Isso é melhoria do Forge, não paridade.
- Semântica de emissão (object.cpp:1256-1330): **síncrona**, copia a lista de slots antes de chamar (desconectar durante a emissão não afeta a chamada em curso), **ONE_SHOT é desconectado antes** de chamar os callbacks (evita recursão), ordem = ordem de conexão, destino destruído é ignorado silenciosamente.

**SCN-10 (marcadores)** [V]: `Node` puro **não tem transform** e quebra a cadeia de transform/visibilidade/modulate dos `CanvasItem` abaixo dele (CanvasItem.xml:11: "properties like transform, modulation, and visibility are only propagated to direct CanvasItem child nodes"; canvas_item.cpp:1187-1192 só propaga para `canvas_item_children`). No Forge, uma entidade sem `Transform2D` entre duas com `Transform2D` precisa de regra explícita (transparente ou quebra). Ver seção 3.

**SCN-11 (caminhos)** [V/I]: `%Nome` só vale dentro do **owner** (`unique_name_in_owner`, node.cpp:2258-2268 e `owned_unique_nodes`); `$Filho` é açúcar do GDScript, não do motor. NodePath também tem subcaminho de propriedade (`:position`, `get_node_and_resource`). "IDs estáveis + consulta" ok, mas o Godot usa um **ID interno por nó** (`unique_scene_id`) para recuperar overrides quando o nó-base é renomeado/movido (packed_scene.cpp:349-375, 427-429). Vale copiar (seção 3).

**SCN-12 (carga assíncrona)** [V]: nome de API correto (`load_threaded_request/get_status/get`). Não lido em detalhe (core/io/resource_loader.cpp, 1805 linhas).

**SCN-13 (dados entre cenas)** [V] — **não é feature do Godot.** `change_scene_to_packed/file/node` não têm parâmetro de payload (scene_tree.cpp:1710-1750). O padrão é autoload, ou instanciar manualmente + ajustar propriedades + `change_scene_to_node`. Reclassificar como "extensão do Forge" (boa ideia, mas não paridade).

**SCN-14 / SCN-15** [V/I]: `application/run/main_scene` (main.cpp:4362) ok. Transições: não existe no motor (é padrão de usuário); está P2 corretamente como helper.

**XFM-02 (propagação hierárquica)** [V]
- Godot calcula o transform global **sob demanda** com flag de invalidação (`_set_global_invalid`, `_notify_transform` recursivo que para ao encontrar nó já sujo, canvas_item.cpp:1159-1193) e **notificações de transform são enfileiradas** (`xform_change_list`) e entregues em `flush_transform_notifications` (scene_tree.cpp:201), que é chamado várias vezes por quadro (seção 3). Só gera notificação se o nó pediu (`notify_transform`).
- `top_level` **também muda a ordem de desenho** (desenha por cima dos não-top-level, CanvasItem.xml:689-690; `_top_level_raise_self`, canvas_item.cpp:247,530), não só ignora o pai.

**XFM-03 (Z)** [V]: faixa -4096..4096 correta (rendering_server_enums.h:40-41), validada com erro (canvas_item.cpp:759). Z final = z_index + z do pai se `z_as_relative` (CanvasItem.xml:709-716). Precisão: o desempate pela árvore é **ordem de desenho em pré-ordem**; `show_behind_parent` e `top_level` alteram isso (ver seção 2).

**XFM-04 (Y-sort)** [V]: `y_sort_origin` é de **TileMap/TileSet** (modules/tilemap/…), não de `CanvasItem`/`Node2D` -> o catálogo escreveu "(e `y_sort_origin` em tiles)", correto. Falta a regra: Y-sort só ordena itens de **mesmo z_index** e um filho sem y_sort dentro de pai com y_sort é tratado como um bloco na Y do filho (CanvasItem.xml:703-707).

**XFM-05 (visibilidade)** [V]: `CanvasLayer.visible` **não** se propaga a CanvasLayers aninhados (CanvasLayer.xml:73). Sinais `visibility_changed`, `hidden`.

**XFM-06 (modulate)** [V]: correto. Ressalva da mesma quebra de cadeia por nó não-CanvasItem (CanvasItem.xml:11).

**XFM-10 (CanvasLayer)** [V] — imprecisões:
- O **padrão de `layer` é 1**, não 0 (CanvasLayer.xml:54); o canvas padrão é 0. `layer` é int32 completo (rendering_server_enums.h:42-43: INT_MIN..INT_MAX), não -128..128.
- Com índices iguais a ordem entre layers é **não determinística** (CanvasLayer.xml:56). O Forge deve definir desempate (ordem da árvore) para não herdar o problema.
- Campos que faltam: `transform` (além de offset/rotation/scale), `custom_viewport`, `follow_viewport_scale`, `get_final_transform`. Janelas embutidas usam layer 1024 (CanvasLayer.xml:9).

**XFM-11 (CanvasGroup)** [V]: além de `fit_margin`/`clear_margin`, `use_mipmaps`; filhos com `clip_children` ≠ DISABLED **não funcionam** dentro de CanvasGroup (CanvasGroup.xml:25). O efeito de "não acumular opacidade" é o uso principal (`self_modulate` no grupo).

**XFM-12 (CanvasModulate)** [V]: "Only one can be used to tint a canvas" (CanvasModulate.xml:7); CanvasLayers ficam fora do efeito. Hierarquia de Viewport/Canvas importa.

**XFM-13 (operações de transform)** [V]: lista correta (Node2D.xml:22-68). Falta `global_skew`, e o `look_at` aponta o eixo **+X** local ao ponto.

**XFM-14 / XFM-15** [V]: `RemoteTransform2D` e `VisibleOnScreenNotifier2D/Enabler2D` existem (scene/2d/). O `Enabler` depende de `process_mode`/`DISABLED`, o que ordena a dependência em relação ao CORE-03 (seção 4).

**XFM-16 (desenho customizado)** [V] — **lacuna de modelo.** `_draw` é **modo retido**: `queue_redraw()` agenda via `call_deferred` (canvas_item.cpp:541-553), `_redraw_callback` limpa a lista de comandos do item e reexecuta `NOTIFICATION_DRAW` só quando sujo. Todo sprite/label/tilemap do Godot usa esse caminho. Mapear para "`DebugDraw` / `ShapeDraw`" (imediato) é uma mudança de modelo; funciona se ficar claro que é imediato e redesenhado por quadro.

**XFM-17 (pixel snap)** [V]: `snapping_2d_transforms_to_pixel` é aplicado no **cull** sobre `self_xform` e `parent_xform` separadamente (renderer_canvas_cull.cpp:357-366), com `floor(x + 0.5)`. Ou seja, o snap é por nível da hierarquia, não só no resultado final — ponto de atenção para paridade visual.

---

## 2. ITENS FALTANDO

| Nome | O que faz | Prio | Fonte |
|---|---|---|---|
| Ordem de nós por árvore (tree order) como contrato | Base do desempate de process, grupos, desenho, sinais. Em ECS precisa de `ChildOrder` + pré-ordem estável | **MVP** | scene/main/node.cpp (`is_greater_than`, `move_child`), scene_tree.cpp:352 |
| Child order (`move_child`, `get_index`, `child_order_changed`) | Ordem de irmãos define desenho e process | MVP | node.cpp; Node.xml |
| Flush de mensagens diferidas (`call_deferred`, MessageQueue) com pontos definidos | Base de `Commands` e de tudo "adiado" | MVP | core/object/message_queue.cpp (514 l.), main.cpp:5056,5071,5092 |
| Bloqueio de mutação de hierarquia durante propagação (`blocked`) | `add_child` em `_ready` do pai é erro; obriga `call_deferred` | MVP | node.cpp:1721, 1750 |
| Descarte de tempo acima de `max_physics_steps` + `physics_jitter_fix` + delta_smoothing | Estabilidade do passo fixo | MVP | main.cpp:4982-4986, main_timer_sync.cpp:349-460 |
| Renomeação automática de nós irmãos | Colisão de nomes | MVP | node.cpp:1539-1570 |
| Mesmo valor de `process_priority` separado de `physics_process_priority` | Ordem por instância | P1 | node.cpp:1151-1200 |
| `Engine.is_in_physics_frame` (`_in_physics`) | Permite tratar código em passo fixo vs quadro | P1 | main.cpp:5004, 5079 |
| Sinais do `SceneTree`: `process_frame`, `physics_frame`, `node_added`, `node_removed`, `node_renamed`, `tree_changed`, `scene_changed` | Hooks globais | P1 | SceneTree.xml:305-355; scene_tree.cpp:645,705 |
| Sinais de `Node`: `ready`, `renamed`, `child_entered_tree`, `child_exiting_tree`, `child_order_changed`, `tree_entered/exiting/exited`, `replacing_by` | Observação da hierarquia | P1 | Node.xml:1097-1156 |
| `SceneTree.set_suspend` / `NOTIFICATION_SUSPENDED` | Congela jogo (time scale efetivo 0 e física inativa) **independente** de `paused`; usado só pelo depurador/editor | P2 (necessário para "pausar jogo em execução" do editor da Fase 6/7) | scene_tree.cpp:1142-1190; scene_debugger.cpp:282; `Engine::set_freeze_time_scale` |
| `InstancePlaceholder` / "Load As Placeholder" | Adia a carga de sub-cenas até `create_instance` | P2 | scene/main/instance_placeholder.cpp (258 l.); InstancePlaceholder.xml |
| `MissingNode` | Placeholder quando a classe/cena não existe, **preserva propriedades** para re-salvar | **P1** (mapeia o "componentes desconhecidos são preservados" da 1.3; cobrir também entidade/prefab ausente) | scene/main/missing_node.cpp (142 l.) |
| `ResourcePreloader` | Guarda recursos nomeados dentro da cena | P3 (o `AssetStore` 3.4 cobre) | scene/main/resource_preloader.cpp (165 l.) |
| `reset_physics_interpolation()` + modo por nó | Teleporte sem rastro | P1 | node.cpp:976; Node.xml:1061-1066 |
| `NOTIFICATION_PAUSED/UNPAUSED/ENABLED/DISABLED` por nó | Reagir a mudança de `can_process` | P1 | node.cpp:726-745 |
| `Node.request_ready`, `is_node_ready` | Reexecutar `_ready` | P2 | Node.xml |
| Filhos internos (`InternalMode`) | Nós que o tipo cria para si e não aparecem a quem itera filhos | P2 (decidir como "componentes auxiliares não listados") | node.cpp:1664-1689 |
| `show_behind_parent` | Desenha o filho atrás do pai sem mexer no z | P1 | CanvasItem.xml:679-688 |
| `top_level` como alteração de ordem de desenho | Ver XFM-02 | MVP | canvas_item.cpp:247,530 |
| `NOTIFICATION_TRANSFORM_CHANGED`, `LOCAL_TRANSFORM_CHANGED`, `set_notify_transform` | Reagir a mudança de transform (ex.: seguir, sombras) | P1 | canvas_item.h:235-241; canvas_item.cpp:1159-1193 |
| `item_rect_changed` / `get_item_rect` | Caixa do item para editor/culling | P2 | CanvasItem.xml:730 |
| `visibility_layer` por CanvasItem + `canvas_cull_mask` de câmera (existe no XFM-07) | OK no catálogo, mas requer `canvas_cull_mask` do Viewport | P2 | canvas_item.h:108 |
| `Viewport.canvas_transform` / `global_canvas_transform` | Base da câmera e de CanvasLayer | MVP (CAM) | scene/main/viewport.cpp |
| Flags de conexão `REFERENCE_COUNTED`, `APPEND_SOURCE_OBJECT`, `bind/unbind` | Ver SCN-09 | P2 | object.h:355-362; callable_bind.cpp |
| `propagate_call` / `propagate_notification` | Chamada em subárvore | P2 | Node.xml |
| `WeakRef` / `is_instance_valid` | Referência fraca a objeto possivelmente destruído | P1 (Forge: `Entity` com geração já resolve, documentar) | core/object/weakref? (não li) |
| `SceneTreeTimer` como objeto `await`ável | `await get_tree().create_timer(1).timeout` | P1 (já em CORE-10, mas sem o padrão `await`) | scene_tree.cpp:794-825 |
| `Object.notification(what, reversed)` | Ordem base->derivada vs derivada->base (EXIT_TREE, PREDELETE) | P2 | core/object/object.cpp |
| Process thread groups | Paralelizar nós | P3 (ECS: sistemas em paralelo) | scene_tree.cpp:1254-1330 |
| `print_tree`, `get_tree_string_pretty`, `print_orphan_nodes` | Depuração de árvore/vazamento de nós | P2 (DBG) | Node.xml |
| `editor_description`, `scene_file_path`, `auto_translate_mode` (herdado) | Metadados do nó | P2 | Node.xml:1023+ |
| Nome de camada por grupo de projeto (`layer_names/…`) | Depende de CORE-15 | P1 | ProjectSettings |

---

## 3. LIÇÕES DE ARQUITETURA

### 3.1 Ordem de operações por quadro no Godot [V]
Fonte: `Main::iteration` (main/main.cpp:4948-5200) + `SceneTree::physics_process/process` (scene_tree.cpp:640-790).

```
Main::iteration
 ├─ ticks -> MainTimerSync.advance(): process_step, physics_steps, interpolation_fraction
 ├─ se physics_steps > max_physics_steps: descarta o excedente
 ├─ para cada passo físico:
 │    ├─ flush de input (modo "agile")
 │    ├─ MainLoop.iteration_prepare -> SceneTree: flush_transform_notifications;
 │    │    FTI tick_update; RenderingServer.tick()  (xform_prev := xform_curr)  <-- ANTES de qualquer movimento
 │    ├─ PhysicsServer2D/3D.sync() + flush_queries()   <-- entrega eventos de contato do passo anterior
 │    ├─ SceneTree.physics_process(dt*time_scale):
 │    │     flush_transform_notifications
 │    │     sinal physics_frame
 │    │     _picking_viewports._process_picking
 │    │     _process(true): nós em ordem (prioridade, árvore): INTERNAL_PHYSICS_PROCESS e PHYSICS_PROCESS
 │    │     MessageQueue.flush
 │    │     process_timers(physics) ; process_tweens(physics)
 │    │     flush_transform_notifications
 │    │     _flush_delete_queue          (queue_free executa aqui)
 │    │     _call_idle_callbacks
 │    ├─ NavigationServer.physics_process ; message_queue.flush
 │    ├─ PhysicsServer.end_sync(); PhysicsServer.step(dt*time_scale)    <-- simula DEPOIS do código do jogo
 │    ├─ message_queue.flush
 │    └─ MainLoop.iteration_end -> (interp ativa) flush_transform_notifications
 ├─ flush input restante
 ├─ SceneTree.process(dt*time_scale):
 │    ├─ (FTI) flush_transform_notifications; frame_update 1ª passagem
 │    ├─ sinal process_frame
 │    ├─ MessageQueue.flush ; flush_transform_notifications
 │    ├─ _process(false): nós em ordem (prioridade, árvore): INTERNAL_PROCESS e PROCESS
 │    ├─ MessageQueue.flush ; flush_transform_notifications
 │    ├─ _flush_scene_change  (troca de cena efetiva aqui)
 │    ├─ process_timers(idle) ; process_tweens(idle)
 │    ├─ flush_transform_notifications
 │    ├─ _flush_delete_queue   (queue_free executa aqui também)
 │    └─ _call_idle_callbacks ; FTI frame_update 2ª passagem ; RS.pre_draw
 ├─ message_queue.flush ; NavigationServer.process
 ├─ RenderingServer.sync ; RenderingServer.draw(scaled_step)   (ou pula se low_processor e nada mudou)
 └─ AudioServer.update ; contadores de FPS
```
Consequências que o Forge deve copiar ou decidir explicitamente:
1. **A física é simulada *depois* do código de `_physics_process`** e os eventos de contato chegam **no início do tick seguinte** (`sync/flush_queries` antes do `physics_process`). Isso define quando `body_entered` é visto (F1.13). Decidir e testar no spec de F1.13.
2. **Timers e tweens rodam depois dos nós** no mesmo "slot" (idle ou physics), e `queue_free` roda **depois de timers/tweens**. "Nó deletado no mesmo quadro ainda recebeu `_process`" é comportamento observável.
3. **Troca de cena acontece no meio do `process`**, depois de `_process` e antes de timers.
4. `MessageQueue.flush` (= deferred/`Commands`) é chamado 4 a 5 vezes por quadro. No Forge: definir **pontos de flush de `Commands`** (entre fases do Schedule) e documentar; a etapa 0B.4 já pede "ordem de Commands documentada e testada", acrescentar estes pontos.
5. **`process_step` entregue aos nós é suavizado**, e o acumulador físico usa tempo real. Em testes, o Forge precisa de um relógio injetável (sem `CADisplayLink`).

### 3.2 Ordem de notificações na hierarquia [V]
- `add_child(x)`: `PARENTED(x)` -> (se o pai está na árvore) `ENTER_TREE` de x e descendentes em **pré-ordem (pai antes de filho)** -> sinais `tree_entered`/`child_entered_tree` -> em seguida `POST_ENTER_TREE` + `READY` em **pós-ordem (filhos antes do pai)** (node.cpp:323-389, 3396-3420). `_ready` só roda se o pai já estiver "ready_notified"; em adição a nó que ainda não estava pronto, espera.
- `remove_child` / free: `EXIT_TREE` em **pós-ordem reversa** (último filho primeiro, node.cpp:421-431), sinais `tree_exiting` antes e `tree_exited` depois (node.cpp:391-408), e `UNPARENTED`.
- Liberar (`free`) um nó: limpa owner, remove do pai e destrói filhos **do último ao primeiro** (node.cpp:282-313).
- **Adotar:** essas três ordens são "contrato" para gameplay (`_ready` do pai pode assumir que os filhos estão prontos). O `OnAdd` de F1.05 deve ter fases *enter* (pai primeiro) e *ready* (filhos primeiro), não um único hook. Dado ser ECS, a cada `Prefab.instantiate` o Forge deve: criar todas as entidades/componentes -> resolver referências -> disparar `enter` em pré-ordem -> disparar `ready` em pós-ordem. **Evitar:** disparar hook por entidade no momento em que o componente é inserido (as referências ainda não existem).

### 3.3 process_mode e pausa [V]
- `Node::data.process_mode` + `process_owner` (ponteiro para o ancestral que decide). `can_process = inside_tree && !suspended && _can_process(tree.paused)` (node.cpp:907-936). Mudar `process_mode` propaga `process_owner` aos filhos que são INHERIT e calcula, por nó, se **o efeito líquido** mudou para então notificar `PAUSED/UNPAUSED` e `ENABLED/DISABLED` (node.cpp:669-720).
- Nós ficam em listas de processamento (por `ProcessGroup`), ordenadas lazy por (prioridade, árvore) (`node_order_dirty`, scene_tree.cpp:1193-1252). A cada nó, `can_process()` é checado **no momento da chamada**; a lista é **copiada** antes de iterar e nós removidos durante a iteração são pulados (`nodes_removed_on_group_call`).
- `paused` = desliga o `PhysicsServer` (a física não avança para ninguém).
- **Adotar no Forge:** (a) componente `ProcessMode` com herança resolvida numa passada topológica (cache `effective process mode`, invalidado na mudança de pai/modo), (b) os sistemas de gameplay filtram por `effective == pausable && !paused || always || (whenPaused && paused)`; em ECS isso vira **tag/filtro de consulta** (ex.: `Active` derivado) em vez de checar por entidade a cada sistema, (c) decidir se o passo de física pausa globalmente (igual ao Godot) ou por entidade, (d) iterar sobre **cópia** / usar `Commands` para mutação durante o sistema (já é o modelo do Forge). **Evitar:** permitir sistemas de física a entidades `always` quando pausado sem decisão explícita.

### 3.4 Interpolação de física [V]
- Não é na árvore (em 2D): o `CanvasItem` chama `canvas_item_set_transform` sempre que seu transform **local** muda; o servidor guarda `xform_curr` e inclui o item em uma lista; em `RenderingServer.tick()` (chamado em `iteration_prepare` **antes** do passo físico) faz `xform_prev := xform_curr` dos itens da lista e troca listas prev/curr (renderer_canvas_cull.cpp:2757-2785). No desenho, `self_xform = lerp(prev, curr, fraction)` **por nível** e só depois compõe com o pai (renderer_canvas_cull.cpp:352-366).
- Só interpola itens **movidos** (`on_interpolate_transform_list`), itens parados não custam.
- Reset: ao entrar na árvore (só o próprio nó), ao mudar `top_level`, e sob demanda (`reset_physics_interpolation`). Reparent e teleporte exigem reset (aviso explícito em Node.xml:853, 1065).
- **Adotar:** guardar `prev` e `curr` do transform **local** no componente (ou lista "dirty"), fazer o `prev := curr` no início do tick fixo, interpolar no snapshot de render e compor a hierarquia depois; prover `resetInterpolation(entity)` e reset automático em spawn/reparent/`TopLevel`; modo por entidade (INHERIT/ON/OFF) e chave global. **Evitar:** interpolar o transform *global* (quebra filhos que se movem em passos diferentes do pai e exige recalcular por quadro) e interpolar tudo (custo).

### 3.5 Instancing e overrides no SceneState [V]
- `SceneState` é um formato **colunar/interned**: tabelas `names`, `variants`, `node_paths`, `nodes[]` (cada nó: `parent`, `owner`, `type`, `name`, `instance`, `index`, `properties[]`, `groups[]`), `connections[]`, `editable_instances[]`, `base_scene_idx`, `ids[]` (packed_scene.h:38-130). Nós em **pré-ordem**; pai sempre referenciado por índice anterior ou por caminho (`FLAG_ID_IS_PATH`).
- Um nó com `type == TYPE_INSTANTIATED` significa "não crie; **pegue o nó que já existe** (vindo de uma cena instanciada ou herdada) pelo nome do pai/nome" e aplique **só as propriedades listadas** (packed_scene.cpp:349-382).
- Ao salvar, o motor calcula o **delta contra a pilha de estados** (`states_stack`), isto é, contra **todos os níveis** de instância/herança (packed_scene.cpp:908, 1049-1065). Grupos também são delta (1079-1100). Índice de irmão só é salvo quando necessário (890-900). Isso é a razão de a herança e os overrides serem o mesmo mecanismo.
- **IDs estáveis:** cada nó tem `unique_scene_id`, salvo em `ids[]`; se o nome do nó-base mudar, o override é recuperado por ID com aviso ("re-save this scene", packed_scene.cpp:356-375). O Forge já quer "ID estável prefixado pelo caminho da instância" (PLANO, Fase 1). Isso é **frágil a renomear** o ID do nó-base: dê a cada entidade um ID próprio que **não** seja o caminho, e trate o caminho como derivado.
- Nós cuja classe/cena não existe viram `MissingNode` que **guarda as propriedades** (packed_scene.cpp:315-320, 335-346, 395-399); o Forge deve fazer o mesmo (preservar JSON desconhecido, que a 1.3 já pede para componentes, mas **entidade/prefab ausente** também).
- Propriedades que referenciam outros nós são gravadas como `NodePath` relativo e resolvidas **em 2ª passada** (`deferred_node_paths`, 445-465).
- **Adotar:** modelo único "instância = base + delta por caminho (propriedades, grupos/tags, filhos extras, ordem, remoções)", suportando aninhamento de N níveis, e herança como caso especial. Decidir e **testar** a semântica de "remoção" (Godot: ausência, não registro) — recomendo registrar remoções explicitamente no JSON (melhor que o Godot, bom para diff e detecção de "vanished"). **Evitar:** sobrescrever instância copiando o JSON do prefab (perde o vínculo com mudanças da base).

### 3.6 Sinais, Callable e chamadas adiadas [V]
- Emissão síncrona, snapshot dos slots, ONE_SHOT desconectado antes, destino inválido ignorado (object.cpp:1256-1330). `CONNECT_DEFERRED` entra na `MessageQueue` e roda no próximo flush.
- **Adotar:** `EventChannel<T>` com (a) snapshot dos assinantes durante o envio, (b) one-shot desconectado antes do callback, (c) assinante morto ignorado (chave fraca ou geração de `Entity`), (d) modo diferido que grava em uma fila drenada nos **mesmos pontos de flush** do Commands. **Evitar:** nomear sinais por string; manter a semântica de "emitir é síncrono" (muito código depende de causa->efeito imediato) ou documentar a diferença.

### 3.7 Transform e visibilidade na hierarquia [V]
- O CanvasItem só propaga a filhos que são CanvasItem (lista `canvas_item_children`). Global transform é **lazy com flag** e notificações agendadas (canvas_item.cpp:1159-1193). Visibilidade: `is_visible_in_tree` sobe pela cadeia (canvas_item.cpp:72). `CanvasLayer` cria um "canvas" separado com `transform`/`offset`/`layer` e ordem de empilhamento no viewport.
- **Adotar:** `TransformSystem` com flag suja propagada aos descendentes, passada topológica ordenada por **profundidade** (como o `dirty_node_depth_lists` do FTI, scene_tree_fti.h, limite 48). **Decidir:** entidade com `Parent` mas sem `Transform2D` interrompe a cadeia (paridade com `Node`) ou é transparente (mais ergonômico). Recomendo **transparente** e registrar como diferença deliberada; se o roteiro é portar jogos Godot, documentar no guia "Godot -> Forge". Para `CanvasLayer`, representar como entidade `RenderLayer` cujos descendentes herdam `layerIndex`, com desempate determinístico.

### 3.8 Ordem de execução entre "nós" vs "sistemas" (armadilha de paridade) [V/I]
- Godot: ordem **por instância** = (prioridade, árvore). Jogos típicos dependem de: jogador antes da câmera (irmãos), pai antes do filho, HUD por último. Em ECS, `forEach` percorre armazenamento esparso em ordem de spawn/compactação. [I] Resultado: bugs de atraso de 1 quadro na câmera/seguir alvo, diferentes do Godot.
- **Adotar:** (a) sistemas com ordem explícita (como já previsto em F1.03), (b) para sistemas que *precisam* de ordem de árvore (seguir, transform, desenho), iterar por uma lista **pré-ordenada por profundidade/ordem da árvore** mantida como cache (a "lista de processamento" do Godot é exatamente isso, com flag `node_order_dirty`), (c) `ProcessPriority` opcional por entidade para os poucos casos que precisam.

### 3.9 Autoloads, cena atual e raiz [V]
- Raiz (`Window`) tem filhos: autoloads (em ordem) e depois `current_scene` (main.cpp:4578-4584, scene_tree.cpp:1691-1715). Trocar de cena **só mexe no `current_scene`**; autoloads sobrevivem. `_ready` dos autoloads roda antes da cena.
- **Adotar:** `SceneManager` deve manter dois conjuntos de entidades: "persistentes" (autoload/global) e "cena atual", com `change_scene` que destrói só o segundo, e ordem `autoloads` -> `cena`. Representar "autoload" como **entidade/cena persistente** além de "recurso de mundo".

### 3.10 Como o Forge deve tratar `queue_free`/`Commands.destroy` [V]
- Execução no fim do tick físico e no fim do `process`; nó continua ativo até lá; subárvore sempre junto.
- **Adotar:** `destroy` sempre em cascata, executado nos pontos de flush (fim da fase fixa e fim da fase de atualização); `isQueuedForDeletion` consultável; sistemas devem pular entidades marcadas quando fizer sentido (o Godot não pula por padrão).

### 3.11 Projetar contra: coisas do Godot que o Forge NÃO deve copiar
- Exceções/erros silenciosos (`ERR_FAIL_*`) para operações inválidas da árvore: em Swift usar `throws` tipado ou `precondition` (coerente com 0B.3).
- Layers com mesmo índice não determinísticos.
- `change_scene` sem payload (SCN-13 melhora).
- `CanvasItem` com estado de render dentro do nó: o Forge separa (snapshot). Correto.

---

## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA (PLANO.md e ROADMAP_POS_MVP.md)

1. **Pontos de flush/ordem do Schedule deveriam ser decididos na 3.3, não na Onda 1 (F1.01/F1.03/F1.05).** F1.03 (prioridade de sistemas, "Depende: —") e F1.05 (hooks de ciclo de vida) são pré-requisitos de quase tudo, e 3.1 (hierarquia), 1.5/1.8 (instanciar prefab) e 3.3 (loop) já precisam deles. Puxar F1.01 (passo fixo + descarte acima do máximo), F1.03, F1.05, F1.06 para dentro das etapas 3.1/3.3 e definir ali a tabela "quadro do Forge" (seção 3.1 deste relatório). CORE-01 é `MVP` no catálogo e F1.01 está na Onda 1: a 3.3 já diz "passo fixo de simulação", então o limite de passos e o descarte precisam estar na 3.3 (hoje ambíguo).
2. **Eventos tipados (SCN-09, F5.04, Onda 5) chegam tarde demais.** F1.07 (Timer: evento `timeout`), F1.13 (Area: `entered/exited`), F1.18 (picking), F2.03 (`frame_changed/finished`), F2.06 (sinais do AnimationPlayer), F2.09 e F5.03 dependem de um canal de eventos. F5.04 é "M, Depende —". Mover F5.04 para antes de F1.07 (idealmente junto de F1.05, logo após 3.3).
3. **`forge.project.json` (CORE-15, F5.16 na Onda 5) é dependência de F1.09** ("nomes de camadas no `forge.project.json`"), de `physics_ticks_per_second`/`max_physics_steps` (3.3), de cena principal (SCN-14, hoje em F5.01), de autoloads (CORE-08) e de stretch/resolução (CAM). Antecipar F5.16 para a Fase 3 (por volta da 3.7) ou pelo menos antes da Onda 1.
4. **SceneManager mínimo (SCN-06) não está no MVP, mas o jogo de demonstração 4.1 ("completo") quase certamente troca de tela** (menu -> jogo). Mover `change_scene/reload_current_scene` + ordem autoload/cena para a etapa 3.7/5.7 original ou criar 3.7b. Pontos de dependência: `destroy` em cascata (SCN-07, MVP) e persistência de entidades globais (CORE-08, hoje P1 na F1.06 como "recursos de mundo").
5. **Modelo de overrides da etapa 1.5 precisa cobrir herança (SCN-04/F5.14), nós adicionados/removidos/reordenados em instância e deltas de tags/eventos, ou será refeito depois.** Como no SceneState o mecanismo é o mesmo (seção 3.5), tratar F5.14 como "M dentro de 1.5", com testes de aninhamento, e o teste de "nó-base renomeado" (ID estável) no Gate 1. Também o editor 6.10 ("aplicar ao prefab") precisa de "delta contra a pilha de estados" para salvar sem lixo.
6. **Ordem dos irmãos (`ChildOrder`, SCN-01) não aparece na 1.6/3.1.** O JSON é lista plana com `parent`; a ordem dos irmãos precisa ser contrato (ordem no array) e isso define desenho (desempate de Z), ordem de processamento, resultados de `getNodesInGroup` e diffs. Acrescentar à 1.2/1.6 e 3.1; testar "ida e volta preserva ordem".
7. **Semântica de pausa (CORE-03, F1.02) antes de física (F1.08+) e de `OnScreen` (XFM-15, F2.13):** o `VisibleOnScreenEnabler2D` liga/desliga processamento via `process_mode`/DISABLED; física precisa saber se "pausa desativa o solver". F1.02 está certo antes de F1.08, mas a decisão "pausa congela física para todos" precisa ir na spec de F1.02 e repetir em F1.13/F3.x.
8. **Interpolação (CORE-07) aparece em F1.01, antes de existir física (Onda 1) e antes de `reset` (reparent/`TopLevel`, spawn).** Sem hierarquia (3.1) e hooks (F1.05) não há como fazer reset automático na entrada. Dependências de F1.01 deveriam incluir 3.1 e F1.05; e os testes de "tremor" precisam do relógio injetável (sem janela).
9. **Driver de simulação determinístico (headless, CORE-16) é F5.15 (Onda 5), mas todos os testes de Onda 1/2 e 0B.5 precisam dele.** Expor `World.step(frames:)` / `Simulation` na 3.3 e deixar em F5.15 só a CLI (`forge run --headless`, screenshot).
10. **`_draw` imediato (XFM-16) só em F1.19 (DebugDraw)**, mas Line (F2.12), Text por código (F9.07), debug de física (F1.19), gizmos do editor (6.4) e CanvasGroup (F4.09) dependem de um caminho de desenho customizado. Decidir cedo se há desenho retido (lista de comandos por entidade, sujo com `queueRedraw`) ou só imediato.
11. **`CanvasLayer` (XFM-10) em 3.6** depende do modelo de "canvas" por viewport; `follow_viewport`/`custom_viewport` só fazem sentido com F4.08 (RenderTarget). Manter MVP só com `layer/offset/rotation/scale/visible`, e anotar `follow_viewport`/`custom_viewport` como F4.08.
12. **Instanciar prefab "em tempo de execução" (SCN-03) na 1.5 e clonagem (SCN-08) em F5.05:** na prática `instantiate` e `clone` compartilham a mesma máquina (criar entidades, remapear IDs, resolver referências). Fazer um único mecanismo em 1.5/1.8 e mover F5.05 (clone) para logo depois (`S`).
13. **Inconsistência interna:** o PLANO (Fase 5 original, 5.3/5.4) e o roadmap colocam Timer em F1.07 (Onda 1) mas Tween em F2.02 e eventos em F5.04. A ordem lógica é: relógio (`Time`, F1.02) -> eventos (F5.04) -> Timer (F1.07) -> Tween (F2.02).

---

## 5. ESFORÇO

Linhas de código (wc -l, Godot 4.8-dev) do que implementa esta área:

| Arquivo | Linhas |
|---|---|
| main/main.cpp (loop, autoloads, config) | 5434 |
| main/main_timer_sync.cpp | 543 |
| core/config/engine.cpp | 458 |
| core/config/project_settings.cpp | 1922 |
| scene/main/node.cpp (+ node.h 952) | 4312 |
| scene/main/scene_tree.cpp (+ .h 484) | 2290 |
| scene/main/scene_tree_fti.cpp (só 3D) | 811 |
| scene/main/canvas_item.cpp (+ .h 506) | 2085 |
| scene/main/canvas_layer.cpp | 366 |
| scene/main/viewport.cpp | 5951 |
| scene/main/window.cpp | 3876 |
| scene/main/timer.cpp | 250 |
| scene/main/instance_placeholder.cpp | 258 |
| scene/main/missing_node.cpp | 142 |
| scene/main/resource_preloader.cpp | 165 |
| scene/resources/packed_scene.cpp (SceneState) | 2694 |
| scene/resources/resource_format_text.cpp (.tscn) | 2239 |
| core/io/resource_loader.cpp | 1805 |
| scene/2d/node_2d.cpp | 521 |
| scene/2d/canvas_group.cpp | 123 |
| scene/2d/canvas_modulate.cpp | 138 |
| scene/2d/remote_transform_2d.cpp | 253 |
| scene/2d/visible_on_screen_notifier_2d.cpp | 253 |
| servers/rendering/renderer_canvas_cull.cpp (2D render cull + interpolação) | 2842 |
| core/object/object.cpp (sinais) | 2651 |
| core/object/message_queue.cpp | 514 |
| core/object/worker_thread_pool.cpp | 927 |
| core/variant/callable.cpp + callable_bind.cpp | 604 + 272 |
| scene/animation/tween.cpp (fora do escopo, referência) | 1006 |

Observação: os números do Godot incluem muita coisa que o Forge não precisa (3D, GUI, acessibilidade, multiplayer, threads, editor, depuração). Use como teto de complexidade de regras de borda, não como estimativa de linhas em Swift. Mesmo assim, só `node.cpp + scene_tree.cpp + canvas_item.cpp + packed_scene.cpp + main.cpp/timer sync` somam ≈ 17.000 linhas de regras acumuladas por anos de bugs.

Onde o Forge subestimou (tamanho atual -> sugerido):
- **F1.01 Passo fixo + interpolação (M -> L).** Descarte acima do máximo, jitter fix/typical steps, relógio injetável, interpolação por item com reset e modo por entidade, listas de "itens movidos", integração com hierarquia e snapshot. `main_timer_sync.cpp` sozinho tem 543 linhas e `renderer_canvas_cull` dedica blocos próprios à interpolação (que no Godot ainda cobre luzes e oclusores).
- **F1.02 Time e pausa (M -> M/L).** `ProcessMode` herdado com `process_owner` em cache, notificações PAUSED/ENABLED, interação com física e timers (`ignore_time_scale`, `process_always`).
- **F1.05 Hooks de ciclo de vida (M -> L).** Ordem pai/filho (enter em pré-ordem, ready em pós-ordem), "ready uma vez", `blocked` (mutação proibida durante propagação), `Commands` + reparent (exit/enter sem novo ready). Toca em toda a instanciação (1.5/1.8).
- **1.5 Prefabs + overrides (sem tamanho explícito no PLANO; 3 etapas de "1–5 dias" cada é otimista) -> L.** O `SceneState` tem 2694 linhas; delta contra pilha de estados, nós adicionados/removidos/reordenados, grupos, conexões, IDs estáveis com recuperação, propriedades que referenciam nós (2ª passada), placeholders/MissingNode.
- **F5.14 Cenas herdadas (M).** Só é M se feito dentro de 1.5; feito depois, L (reabre o modelo e o formato).
- **F5.04 Canais de evento (M -> M/L).** Semântica completa de emissão (snapshot, one-shot, diferido, destino morto, append source, bind/unbind), integração com Commands e com o editor (conexões salvas na cena = `connections[]`).
- **F5.05 Clone/consulta por nome/caminho (M -> M).** OK, mas inclui `%Nome` por owner, renomeação automática e cópia com flags (`USE_INSTANTIATION`).
- **F5.01–F5.03 SceneManager (M + M + S).** `_flush_scene_change`, cena pendente, cancelamento, troca durante troca, autoloads persistentes: razoável como M, mas a carga assíncrona (resource_loader.cpp 1805 linhas) tende a L se incluir dependências/cache/cancelamento.
- **XFM-10 CanvasLayer (parte de 3.6).** O PLANO soma câmera + layers numa etapa de 1–5 dias; só CanvasLayer + Viewport.canvas_transform já tem regras de empilhamento, transform, follow_viewport, custom_viewport; sugerir separar.
- **F2.13 (YSort, AmbientTint, OnScreen, pixel snap em 1 item M)** agrupa 4 features com semânticas bem distintas (Y-sort hierárquico com z, CanvasModulate por canvas, notifier com enabler/process_mode, snap por nível): mais perto de L.
- **F5.16 Configuração do projeto (M)** é subestimada só pelo encaixe (precisa vir antes); o tamanho em si é razoável.
- **F1.19 DebugDraw (M)** vs. modelo de desenho retido do Godot (`_draw`/`queue_redraw`): se o Forge quiser a mesma ergonomia, L.

Itens que parecem corretos ou até superestimados: F1.03 (S), F1.04 (S), F1.06 (S se "recursos de mundo" for só isso; M se virar autoload-entidade persistente), F1.07 Timer (S).

---

### Limites desta revisão (o que NÃO conferi)
- Não li `resource_format_text.cpp` nem `resource_loader.cpp` em detalhe (sintaxe `.tscn`, carga em thread): só o tamanho.
- Não li `viewport.cpp`/`window.cpp` além de referências pontuais (stretch, canvas_transform); CAM/stretch é de outra área.
- Não li `core/object/weakref` nem como `ProjectSettings` persiste a ordem dos autoloads.
- O rótulo de versão "4.3+" do catálogo para CORE-07 não foi confirmado (sem changelog no repositório).
- O comportamento preciso de `CollisionObject2D` em `NOTIFICATION_DISABLED` foi inferido pela presença do tratamento, não lido linha a linha.
