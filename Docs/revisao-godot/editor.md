# Revisão: EDITOR, HOT RELOAD, DEPURAÇÃO E FERRAMENTAS

Godot: /Users/luan/Documents/GitHub/godot (4.8-dev). Forge: /Users/luan/Documents/GitHub/Forge.
Legenda: **[V]** = verificado no código/`wc -l`; **[I]** = inferência minha (não verificada no código do Godot).
Nenhum arquivo do Forge nem do Godot foi modificado.

---

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

**EDT-03 (Viewport 2D).**
- "área segura": **não existe** no editor 2D do Godot [V: grep `safe area` só acha `editor/project_upgrade/project_converter_3_to_4.cpp`]. O que existe é "Show Viewport" (moldura do tamanho da janela do projeto; `SHOW_VIEWPORT` em `editor/scene/canvas_item_editor_plugin.cpp`). Remover ou renomear. Para o Forge, "safe area" é uma feature própria de iOS/visionOS (PLT), não paridade.
- Faltam no item ferramentas e opções reais [V: `CanvasItemManipulator::Tool` e `MenuOption`]: lista de seleção (`TOOL_LIST_SELECT`), pintura de cena (`TOOL_SCENE_PAINT`), espaço local/global, snap a nós (pai/âncoras/lados/centro/outros nós), snap de rotação e de escala com passo, modo relativo, configuração de grade (passo, offset, multiplicador), guias arrastáveis das réguas, "mostrar informações", "mostrar tempo de quadro", gizmos de posição/trava/grupo/transformação.
- "mover, girar, escalar" como três ferramentas: no Godot a ferramenta **Selecionar** já move/gira/escala por alças; Mover/Girar/Escalar são ferramentas separadas (modo "gizmo"). Detalhe de UX, não erro grave.
- "limites da câmera": são desenhados pelo plugin da câmera (`editor/scene/2d/camera_2d_editor_plugin.cpp`, 335 linhas) e pelo item "Show ..." do viewport, não por uma opção da grade. Impreciso, baixo impacto.

**EDT-01 (Dock de cena).** "travar" e "grupos" (de edição) **não são propriedades**: são metadados do nó `_edit_lock_` e `_edit_group_` [V: `canvas_item_editor_plugin.cpp` linhas ~3193-3232]. Isso significa que travar/agrupar vai para o arquivo da cena e entra no undo (`set_meta`/`remove_meta` via UndoRedo). O catálogo confunde com "grupos" (`add_to_group`, dock de Grupos, `groups_editor.cpp`). Separar em dois itens. Faltam ainda: salvar ramo como cena, "filhos editáveis" (`Node::set_editable_instance`), tornar local, mudar tipo do nó, copiar/colar nós, renomeação em lote (`editor/scene/rename_dialog.cpp`), reparent dialog, "tornar raiz da cena", nome único `%Nome` (`unique_name_in_owner`) [V: `scene/main/node.h`].

**EDT-02 (Inspetor).**
- `@export_range/enum/file/group/subgroup` é a visão GDScript. O mecanismo real é `PropertyInfo{type, name, hint, hint_string, usage}` [V: `core/object/property_info.h`]: ~45 `PROPERTY_HINT_*` (RANGE, ENUM, ENUM_SUGGESTION, EXP_EASING, FLAGS, LAYERS_2D_*, FILE, DIR, RESOURCE_TYPE, MULTILINE_TEXT, PLACEHOLDER_TEXT, COLOR_NO_ALPHA, NODE_PATH_VALID_TYPES, TOOL_BUTTON, GROUP_ENABLE, INPUT_NAME, AUDIO_BUS, ARRAY_TYPE, DICTIONARY_TYPE…) e ~30 `PROPERTY_USAGE_*` (STORAGE, EDITOR, GROUP, SUBGROUP, CATEGORY, CHECKABLE, CHECKED, ARRAY, READ_ONLY, NO_INSTANCE_STATE, RESTART_IF_CHANGED, KEYING_INCREMENTS…). Grupos/subgrupos/categorias são **entradas fictícias na lista de propriedades**, não metadados aparte. O catálogo nunca cita `usage` (serializar vs mostrar vs ambos), que é a parte mais importante para o Forge.
- "resetar ao padrão": depende de `property_can_revert`/`property_get_revert` e de **valor padrão por classe e por cena-base** [V: `EditorPropertyRevert` em `editor_inspector.h`; `PropertyUtils::get_property_default_value` em `packed_scene.cpp:1051`]. O registro de componentes do Forge precisa expor valor padrão por campo.
- "edição de vários objetos": é `MultiNodeEdit` (378 linhas) [V], um objeto proxy que faz fan-out de get/set e calcula a interseção das propriedades. Vira UMA ação de undo "Set X on N nodes" com `MERGE_ENDS`.
- Faltam: pinos/favoritos existem, mas também "checkable" (propriedade ligada/desligada), seções dobráveis com estado salvo (`editor_folding.cpp`), `EditorInspectorPlugin` (`_can_handle/_parse_property`, 1 ponto de extensão para inspetores customizados), keying de animação pelo inspetor (ícone de chave em cada propriedade: sinal `property_keyed`).

**EDT-05 (Executar).** Modos reais: `RUN_MAIN`, `RUN_CURRENT`, `RUN_CUSTOM` [V: `editor/run/editor_run_bar.h`]. "pausar" **não é do executor**: é `suspend_changed` enviado ao jogo pelo depurador. Faltam no item: Movie Maker (`--write-movie`, `--fixed-fps`), "Game" tab com o jogo **embutido** na janela do editor (`editor/run/embedded_process.*`, `game_view_plugin.cpp` 2016 linhas; no macOS há `platform/macos/display_server_macos_embedded.mm`), velocidade de tempo, próximo quadro, mutar áudio, seleção/transformação de nós no jogo em execução, override de câmera.

**EDT-06 (opções de depuração).** Lista real [V: `editor/debugger/debugger_editor_plugin.cpp`]: colisões visíveis, caminhos visíveis, navegação visível, **avoidance** visível, **CanvasItem redraws** (flash, para depurar modo de baixo consumo), **Synchronize Scene Changes** (`RUN_LIVE_DEBUG`), **Synchronize Script Changes** (`RUN_RELOAD_SCRIPTS`), manter servidor aberto, remote deploy, small deploy com network FS, "Customize Run Instances". O catálogo junta "sincronizar cena e script" em um item sem notar que são DOIS mecanismos distintos (ver seção 3a) e que "script hot reload" **não tem equivalente em Swift compilado**: `reload_scripts` chama `ScriptLanguage::reload_scripts` [V: `core/debugger/remote_debugger.cpp:530-715`]. Deixar explícito que o hot reload do Forge é só de dados (cena, assets, parâmetros de componente), nunca de código.

**EDT-07 (Hot reload), P1 com uma linha.** Subdimensionado: é o item mais caro da trilha (ver seção 3a e 5). Também existe `reload_cached_files` (recarregar recursos/texturas modificados no disco) [V: `scene_debugger.cpp:382`], que é um segundo canal: live edit (mutação por protocolo) vs reload de arquivo.

**EDT-08 (Depurador), P2.** 
- Lista de monitores confere com `Performance::Monitor` [V: `main/performance.h`]; faltam contadores de navegação (2D/3D), compilações de pipeline (`PIPELINE_COMPILATIONS_*`), `MEMORY_STATIC_MAX`, `MEMORY_MESSAGE_BUFFER_MAX`. Irrelevante para o Forge.
- "breakpoints" e "pilha" são do depurador de scripts (`script_debugger`, `local_debugger`, `debug_adapter/` que é um servidor DAP); no Forge isso é LLDB/Xcode (APPLE). Reclassificar.
- O item mistura o que é barato (transporte + árvore remota + inspetor remoto = `scene_debugger.cpp` 1436 linhas) com o que é caro e substituível (profilers, 832+911 linhas, viram Instruments). Separar em EDT-08a "árvore/inspetor remoto" (P1, pois reusa a infraestrutura do live edit) e EDT-08b "profilers" (APPLE/Instruments).
- Inspetor remoto editável usa **histórico de undo próprio** (`REMOTE_HISTORY`, `EditorDebuggerRemoteObjects`) [V: `editor_undo_redo_manager.cpp:66`]: edição remota não suja a cena salva. Decisão de design a copiar.

**EDT-10 (Navegador de arquivos).** "mover/renomear corrigindo dependências" no Godot só funciona bem por causa de **UIDs** (`uid://…`, `core/io/resource_uid.*`) mais `ResourceLoader::rename_dependencies` / `get_dependencies` e o diálogo "dependências quebradas" (`editor/file_system/dependency_editor.cpp`, 1253 linhas) [V]. O catálogo não menciona UID. No Forge, referências por caminho de string (`"texture":"hero.png"` no exemplo do PLANO) exigem reescrever cenas a cada mover; ver seção 3.

**EDT-11 (Importação).** No Godot a configuração vive em `arquivo.png.import` ao lado do asset + cache em `.godot/imported` [I para os nomes de pasta; V que `editor/import/resource_importer_*` e `import_dock.cpp` (857 linhas) existem]. Para o Forge, decidir se metadados de importação são arquivos irmãos (bom para git) desde já.

**EDT-12 (Dock de nó), P2.** Conexões de sinais: o Godot grava conexões na cena. Como o Forge não tem sinais por string (SCN-09 usa `EventChannel<T>`), este item provavelmente não existe no Forge: reclassificar como "fora, substituído por canais tipados". A parte de grupos é P1 e pertence a EDT-01.

**EDT-15 (SpriteFrames).** Confere em linhas gerais (2853 linhas em `sprite_frames_editor_plugin.cpp` [V]); subestimado em peso (ver seção 5).

**EDT-16 (TileSet e TileMap) e TIL-19.** "ver TIL-19" só cobre pintura. O Godot tem **dois editores**: TileMapLayer (pincel, linha, retângulo, balde, conta-gotas, seleção, mover, colar da área de transferência, modo aleatório com dispersão `scattering`, modo terrenos, padrões) e **TileSet** (fontes atlas e cenas, editores de dados por tile: textura origem, posição, y-sort, oclusão, colisão, terrenos, navegação, proxies de tiles, mesclagem de atlas) [V: `modules/tilemap/editor/*`]. Também, TIL-19 diz "girar/espelhar": existe (alternative tiles/transposição), confere. Falta o editor de TileSet, que é mais da metade do código (seção 5).

**EDT-13 (Histórico).** O Godot tem **um histórico por cena aberta + um global + um remoto** [V: `EditorUndoRedoManager::get_history_id_for_object`], não uma lista única. Detalhe que afeta o modelo do Forge (abas de cena).

**EDT-19 (Config. do projeto).** Abas reais: Geral, Mapa de entrada, Localização, Globais (Autoload, Shader Globals, **Global Groups**), Plugins, Import Defaults, Feature tags/overrides [V: existência de `editor_autoload_settings`, `action_map_editor`, `import_defaults_editor`, `project_settings_editor` em `editor/settings` e `editor/import`; os nomes exatos das abas são I]. Catálogo OK no geral.

**EDT-21 (Gerenciador de projetos).** Existe (`editor/project_manager/`, 5999 linhas no total com project_list/dialog [V]). Para o Forge, com editor "document-based" + código no Xcode, um gerenciador de projetos separado talvez seja desnecessário (basta "Abrir pasta/pacote"). Decidir.

**EDT-22 (VCS).** Em 4.8-dev a UI de VCS está em `editor/version_control` (só a interface; o plugin de Git é externo) [V: diretório existe; conteúdo não lido]. P3 ok.

**EDT-23 (Plugins), P3.** Imprecisão de arquitetura: `EditorPlugin` **é a base do próprio editor**. Viewport 2D, animação, TileMap, SpriteFrames, polígonos etc. são plugins internos (`editor/scene/2d/*_editor_plugin.cpp`, `handles()`/`edit()`/`forward_canvas_gui_input()`), não código do núcleo. Se o Forge quer gizmos e editores por componente (EDT-04, 15, 16), precisa do protocolo de plugin internamente desde o primeiro gizmo, mesmo que o público seja P3.

**EDT-28 (Auto-save e recuperação).** Não encontrei recuperação de cena após crash no editor do Godot. O que existe [V]: "salvar antes de executar" (`EditorNode::try_autosave`, `run/auto_save/save_before_running`), `filesystem/on_save/safe_save_on_backup_then_rename`, aviso ao fechar com alterações, "Recovery Mode" (modo restrito do editor, `is_recovery_mode_hint`), e `autosave_interval_secs` só no editor de texto. Corrigir "backup/recuperação" para o que de fato existe. (Um app SwiftUI document-based dá autosave do sistema de graça, isso é vantagem do Forge, não paridade.)

**EDT-29 (Várias instâncias).** Confere (`run_instances_dialog.cpp`, 432 linhas [V]); permite argumentos e feature tags por instância.

**DBG.**
- DBG-01: `breakpoint` é palavra-chave do GDScript; não há equivalente a copiar.
- DBG-02: "DebugDraw" é feito no Godot por flags do `SceneTree` (`debug_collisions_hint` etc.) ligadas por `--debug-collisions`/`--debug-paths`/`--debug-navigation`/`--debug-canvas-item-redraw` [V: `editor/run/editor_run.cpp`]. Para o Forge o ponto é: **esses flags são passados no lançamento e também mudados em runtime via `set_debug_collisions`** [V: handler `set_debug_collisions`]. Item falta "canvas item redraw" e "avoidance".
- DBG-05: no 2D do Godot não há overdraw/wireframe do viewport 2D (esses modos são do 3D). Impreciso; manter como P3 só se virar feature própria.
- DBG-09 Movie Maker: no Godot é parte do executor (`--write-movie`, `--fixed-fps`, botão na barra de run) [V]. Para o Forge é barato se o loop tiver passo fixo e render offscreen (que já existem no plano) → sugiro P2, não P3.
- Faltam no DBG: `EngineDebugger` (registrar captura de mensagens e profilers customizados), `EditorDebuggerPlugin` (abas extras no depurador), avaliador de expressões, servidor DAP. Ver seção 2.

**ANI-13 / EDT-14 (Editor de animação).** O trabalho inclui, além do que está no catálogo, editor Bézier (2757 linhas), chaves pelo viewport/inspetor (botões de inserir chave, auto-key), trilha RESET, bibliotecas de animação, plugins de trilha (áudio, método, sprite) [V: existência dos arquivos em `editor/animation/`]. Trilhas no Godot são `NodePath:propriedade` (strings) [I: do design conhecido de `Animation`; não reli `animation.cpp`]: no Forge a trilha precisa apontar para ID estável de entidade + tipo de componente + campo.

**PTC (editor).** O Godot tem `particles_2d_editor_plugin.cpp` (757) + `particle_process_material_editor_plugin.cpp` [V]: converter nó em CPUParticles, gerar colisão e "restart" na prévia. O catálogo diz só "prévia ao vivo". Baixo impacto.

---

## 2. ITENS FALTANDO (features reais do editor que importam ao Forge)

| Item | O que faz | Prioridade | Fonte |
|---|---|---|---|
| **Game view embutido + edição no jogo rodando** | Jogo roda em processo separado embutido na janela do editor; seleção, mover/girar/escalar nós no jogo em execução, câmera override, pausa, próximo quadro, velocidade | P1 (o editor "vive" ao redor disso) | `editor/run/game_view_plugin.cpp` (2016), `embedded_process.cpp`, `scene/debugger/runtime_node_select.cpp` (1915), `scene/debugger/canvas_item_manipulator.cpp` (2311) |
| **Manipulador 2D compartilhado editor/jogo** | A lógica de ferramentas/snap/guias foi extraída para `CanvasItemManipulator` (RefCounted) e roda tanto no editor quanto dentro do jogo | P1 (lição de arquitetura) | `scene/debugger/canvas_item_manipulator.{h,cpp}` [V] |
| **Protocolo `_edit_*` por tipo** | Cada CanvasItem implementa `_edit_get_state/_set_state`, `_edit_set_rect`, `_edit_use_pivot`, `_edit_get_rect`, `_edit_get_transform`; o editor 2D é genérico | P1 | `scene/main/canvas_item.h:248-280` [V] |
| **Live edit (protocolo)** | mensagens `live_node_prop`, `live_create_node`, `live_instantiate_node`, `live_remove_node`, `live_remove_and_keep_node`, `live_restore_node`, `live_duplicate_node`, `live_reparent_node`, `live_node_call`, `live_set_root` + caches de caminho→id | P1 | `scene/debugger/scene_debugger.cpp` (LiveEditor), `editor/debugger/script_editor_debugger.cpp:1477-1710` |
| **Hook de undo→live edit** | Toda operação do UndoRedo (propriedade/método) dispara callback que replica no jogo | P1 | `UndoRedo::set_property_notify_callback / set_method_notify_callback`, `editor_debugger_node.cpp:257` |
| **Espelhamento do live edit a todas as instâncias de uma cena** | `live_scene_edit_cache[arquivo] -> {nós}`: editar o prefab atualiza todas as instâncias no jogo | P1 (prefabs) | `scene_debugger.cpp:891-910, 960-1030` |
| **Árvore remota + inspetor remoto** | `request_scene_tree`, `inspect_objects`, `set_object_property` | P1 | `scene_debugger.cpp`, `editor_debugger_tree.cpp`, `editor_debugger_inspector.cpp` |
| **`reload_cached_files`** | Recarrega textura/recurso alterado no disco no jogo em execução | P1 | `scene_debugger.cpp:382` |
| **Avisos de configuração do nó** | `get_configuration_warnings()` mostra triângulo na árvore (ex.: colisor sem forma) | P1 (barato, muita qualidade) | `scene/main/node.h:798`, `scene_tree_editor.cpp` |
| **Cenas instanciadas: filhos editáveis, herança de cena** | "Editable children", "tornar local", cena herdada | P1 (prefabs 6.10) | `Node::set_editable_instance`, `scene_tree_dock.cpp` (5504) |
| **Nome único na cena (`%Nome`)** | referência por nome sem depender do caminho | P2 | `node.h` `unique_name_in_owner` |
| **UID de recurso** | IDs opacos e estáveis para arquivos, independentes do caminho | P1 (decisão da Fase 1) | `core/io/resource_uid.*` |
| **Recursos embutidos vs externos** | sub-recursos dentro da cena (`built-in`) versus arquivo; "local to scene" | P1 | `editor_undo_redo_manager.cpp:81-95` (built-in resource usa histórico da cena) |
| **Multiedição** | editar N objetos de uma vez | P1 | `editor/inspector/multi_node_edit.cpp` (378) |
| **Extensão do inspetor** | `EditorInspectorPlugin`, `EditorProperty` por tipo | P2 (interno P1) | `editor_inspector.h:350`, `editor_properties*.cpp` |
| **Diálogos de nó** | renomear em lote, reparentar, trocar tipo, salvar ramo como cena, mesclar | P2 | `rename_dialog.cpp`, `reparent_dialog.cpp`, `scene_create_dialog.cpp` |
| **Pintura de cena 2D** (`TOOL_SCENE_PAINT`) | pincel que instancia prefabs | P3 | `editor/scene/2d/scene_paint_2d_editor_plugin.cpp` (1048) |
| **Editores de polígono 2D** | Polygon2D (1613), oclusor de luz, polígono de colisão, Path2D (1010), Line2D | P1 (colisão) / P2 | `editor/scene/2d/*` (7939 linhas no total com physics) |
| **Editor de esqueleto 2D / bones** | | P3 | `skeleton_2d_editor_plugin.cpp` |
| **Configuração/perfil de recursos do editor** | `editor_feature_profile`, `editor_build_profile` | P3 | `editor/settings/` |
| **Paleta de comandos** | existe (`editor_command_palette.cpp`), catálogo já tem (EDT-25) | P2 | ok |
| **Depurador: avaliador de expressões; servidor DAP** | | P3 / APPLE | `editor_expression_evaluator.cpp`, `debug_adapter/` |
| **Servidor de arquivos remoto (deploy)** | editor serve o FS ao dispositivo | P2 (iOS/visionOS: rodar em dispositivo) | `editor/debugger/editor_file_server.cpp` |
| **Dock de Grupos e Sinais** | | P2 | `groups_dock`, `signals_dock` |
| **Pós-importação de cenas** | `EditorScenePostImport`, plugins de importação | P3 | `editor/import/`, `editor_import_plugin.cpp` |
| **Editor de curvas/gradiente/recurso genérico** | `curve_editor_plugin.cpp`, `gradient_editor_plugin.cpp`, `material_editor_plugin.cpp` | P2 (depende de ANI-09) | `editor/scene/` |
| **Migração de projeto** | conversor 3→4 (`project_converter_3_to_4.cpp`) | P2 (equivalente: migrações de schema 1.7) | `editor/project_upgrade/` |

---

## 3. LIÇÕES DE ARQUITETURA

### 3a. Protocolo editor <-> jogo e live edit (base da Fase 7) [V em todo este bloco]

1. **Processo separado + canal de mensagens.** O jogo é lançado com `--remote-debug <host:porta>` e `--editor-pid` (`editor/run/editor_run.cpp:66-70`); conecta de volta em TCP ao editor. Cada mensagem é um `Array` Variant `[ "prefixo:comando", [args...] ]` codificado em binário com prefixo de tamanho de 4 bytes, buffer de 8 MiB (`core/debugger/remote_debugger_peer.cpp:68-85`, fila máxima 4096). O roteamento usa **prefixo** (`scene:`, `profiler:`, `servers:`…) e `EngineDebugger::register_message_capture` registra quem trata cada prefixo. O protocolo é assíncrono, sem resposta obrigatória, e **sem versão** nem checagem de esquema [I: não vi handshake de versão].
2. **Live edit NÃO é diff de cena.** São mensagens de granularidade de *operação* (criar nó, remover, reparentar, duplicar, set property, call method) endereçadas por **caminho de nó relativo à raiz da cena editada**, com cache de caminho→int (`live_node_path` manda o caminho uma vez e depois só o id) (`script_editor_debugger.cpp:1460-1475`). O jogo resolve com `base->get_node(np)` e `n->set(prop, value)` (`scene_debugger.cpp:960-1030`); se o caminho não existe, **ignora em silêncio** (`continue`). Não há ack, não há verificação de divergência. Isso funciona porque ambos os lados têm a mesma árvore de nós como estado.
3. **Quem gera as mensagens é o undo/redo.** O editor registra `set_method_notify_callback` e `set_property_notify_callback` no UndoRedo (`editor_debugger_node.cpp:257-258`); toda `add_do_property`/`add_do_method` executada (incluindo redo e undo!) é retransmitida ao jogo (`ScriptEditorDebugger::_property_changed/_method_changed`). Objetos (Object/RID) são descartados do envio ("no pointers, sorry"); recursos com caminho vão como `live_node_prop_res` (só o caminho). **A sincronização ao vivo é um efeito colateral do sistema de comandos.** Resultado: desfazer também desfaz no jogo, de graça. Comandos do dock de cena usam métodos próprios (`live_debug_create_node` etc.) chamados como `add_do_method`/`add_undo_method` (`scene_tree_dock.cpp:427, 497, 1050, 2624, 3034`).
4. **Prefab/instância:** `live_scene_edit_cache[arquivo_da_cena]` guarda todos os nós do jogo que são instâncias daquele arquivo; a edição do prefab é aplicada a **todos** (`scene_debugger.cpp:1030-1060`), filtrando por `live_edit_root`. Ou seja: o modelo é "qual arquivo-cena está sendo editado → onde ele está instanciado no jogo".
5. **Exceções de política de estado** aprendidas na prática: a transformação da raiz da cena editada não é sobrescrita quando a cena está instanciada dentro de outra (`keep_transform`, GH-86659, usando `_edit_get_state/_edit_set_state`) (`scene_debugger.cpp:985-1015`). Quer dizer: **sobrescrever posição de algo que o jogo mexeu é um problema real** e a política precisa estar escrita (o 7.3 do PLANO acerta ao ter "preservar estado").
6. **Dois canais além do live edit:** `reload_cached_files` (recarregar arquivos de recurso) e `reload_scripts` (não aplicável a Swift). E o inspetor remoto (`set_object_property`) altera o jogo *sem* tocar a cena salva (histórico `REMOTE_HISTORY`).
7. **Suspensão/tempo:** `suspend_changed`, `next_frame`, `speed_changed` são mensagens; o jogo precisa de um "modo pausado que ainda processa o protocolo" (`remote_debugger.cpp`, loop de `debug()`), ou a pausa trava o canal [I sobre o detalhe do loop].

**O que o Forge deve decidir antes de escrever o editor:**
- *Transporte:* socket local (Unix domain / `Network.framework`) com mensagens tipadas `Codable` **versionadas** (incluir `protocolVersion` no handshake, que o Godot não tem). Observador de arquivos (7.1 do PLANO) sozinho perde a edição ao vivo durante arraste (Godot envia a cada mudança do undo; no PLANO o gate é < 200 ms após "editar", o que pede mensagem incremental, não re-salvar e re-ler o arquivo inteiro). Recomendo spike S7: medir arraste de 1 sprite com salvar+recarregar vs mensagem.
- *Endereçamento:* o Godot usa caminho hierárquico porque a identidade do nó É o caminho. O Forge já exige ID estável de entidade (Fase 1) — melhor que caminho, pois reparentar não invalida. Mas o ID de entidade **dentro de prefab instanciado** é "prefixado pelo caminho da instância" (PLANO Fase 1): isso reintroduz a fragilidade do caminho (reparentar a instância muda todos os IDs dos filhos). Decidir: IDs de nós do prefab devem ser estáveis por *(id da instância, id local no prefab)* como par, não concatenação de string.
- *Granularidade do live edit:* mensagens de operação (`setField(entityID, componentType, fieldPath, value)`, `addComponent`, `removeComponent`, `spawn(prefab)`, `destroy`, `reparent(id, newParent, index)`), geradas pela camada de comandos (3b). Diff de cena inteira serve só para "recarregar tudo" (fallback).
- *Política de estado de runtime* (7.3): o live edit no Godot vence o jogo (sobrescreve), com exceções pontuais. Decidir: marcar campos "tocados pelo jogo"? ou sempre vencer o editor? Melhor: ter os dois modos, "pausar e editar" (seguro) e "editar ao vivo".
- *Ligar/desligar no lançamento:* flags de depuração como argumentos (`--debug-collisions` etc.) e também mensagem em runtime.
- *Jogo embutido:* o Godot embute a janela do jogo no editor (`embedded_process.*`, macOS tem `DisplayServerMacOSEmbedded`). No Forge, como o renderer é Metal/CAMetalLayer, há opção melhor: `CAMetalLayer` compartilhado por `IOSurface`/`CAContext` (remoto) ou renderizar o viewport do **editor no mesmo processo** do jogo para edição de cena (sem jogo rodando) e usar processo separado só para "Play". [I] Decidir cedo porque afeta sandbox, crash do jogo e depuração.

### 3b. Undo/redo [V]

- Núcleo: `UndoRedo` (562 linhas): ação = lista `do_ops` + lista `undo_ops`, operações do tipo `METHOD` (Callable + objeto por ObjectID), `PROPERTY` (nome+valor), `REFERENCE` (mantém objeto vivo). API: `create_action(nome, merge_mode)`, `add_do_method/add_undo_method/add_do_property/add_undo_property/add_do_reference`, `commit_action()` **que executa os do**. Modos de merge: `MERGE_DISABLE/ENDS/ALL` com janela de **800 ms** e mesmo nome (`undo_redo.cpp:94-130`). `MERGE_ENDS` = guarda o undo do primeiro e o do do último (arraste contínuo vira uma ação). `backward_undo_ops` executa o undo em ordem inversa.
- Camada do editor: `EditorUndoRedoManager` (595) escolhe **qual histórico** pelo objeto: nó da cena editada → histórico da cena; recurso embutido → histórico da cena do dono; senão global; objeto remoto → `REMOTE_HISTORY`. Isso dá undo por aba e marca a cena como "não salva" (`set_history_as_saved/unsaved`).
- Remoção de nó = `live_debug_remove_and_keep_node` + `add_undo_reference(node)`: o nó removido **fica vivo** para o undo restaurá-lo com os mesmos filhos e IDs (`scene_tree_dock.cpp:3034`). Para o Forge: deletar entidade precisa de "tombstone" ou snapshot do subgrafo (components + filhos) para desfazer sem perder IDs estáveis.
- Lição: o comando é **dado + método sobre objeto vivo**, não valor serializado. Isso não existe em ECS: no Forge o "objeto" é `(entityID, componentType, fieldPath)` e o comando precisa ser *serializável* se for ser enviado ao jogo e ao editor igualmente. Ver recomendação:

**Modelo de comandos recomendado (decidir na Fase 1/3):** `enum EditCommand: Codable, Sendable { setField(target: FieldPath, old: JSONValue, new: JSONValue), addComponent(entity, type, value), removeComponent(entity, type, savedValue), spawn(entity: EntitySnapshot, parent, index), destroy(entity, savedSubtree), reparent(entity, oldParent, oldIndex, newParent, newIndex), setOrder…, batch([EditCommand]) }`. Cada comando é inversível (guarda o estado anterior) e aplicável a **qualquer** dos dois modelos (SceneFile e World) por protocolo `EditTarget`. O agrupamento de arrastes (mesmo alvo+campo em < 800 ms) é regra do gerenciador, não do comando. O envio ao jogo = o mesmo comando serializado.

### 3c. Inspetor por PropertyInfo [V]

- Fluxo: o objeto expõe `get_property_list()` (ClassDB + `_get_property_list` dinâmico); `EditorInspector::update_tree` percorre a lista, trata `usage & GROUP/SUBGROUP/CATEGORY` como estrutura, e para cada propriedade pergunta ao `EditorInspectorPlugin` (`parse_property`) e por fim cria o `EditorProperty` padrão por (`type`, `hint`, `hint_string`) (`editor_properties.cpp`, 4428 linhas; `_array_dict` 1842; `_vector` 267). O `EditorProperty` emite `property_changed(nome, valor, campo, mesclar)`, o inspetor transforma isso em `UndoRedo` (`EditorInspector::_edit_set`, com `MERGE_ENDS`, `editor_inspector.cpp:~5750`).
- Capacidades que o modelo implica: valor padrão/revert, "checkable", somente leitura, caminhos `a/b/c` viram seções, arrays paginados e reordenáveis (`PROPERTY_USAGE_ARRAY`, `EditorInspectorArray`), favoritos, tooltips vindos de doc, dobrar/estado salvo, keying.
- **Para o Forge**: Swift não tem reflexão útil nem `ClassDB`. Decisão central da etapa 1.3: como se declaram campos.
  (i) Macro `@Component` que gera o `[FieldInfo]` (nome, tipo, hint, range, enum cases, default, grupo) + `Codable` + applier `set(fieldPath, JSONValue)`: melhor; (ii) `Mirror` + protocolo manual: funciona mas sem hints/default; (iii) tudo em JSON Schema: bom para validação mas sem `get/set` tipado.
  Recomendo (i), e que o registro ofereça **`get(fieldPath)` e `set(fieldPath, value)` sobre `JSONValue` ou um tipo `Variant` próprio**, porque é isso que o inspetor, o undo e o protocolo ao vivo consomem. Sem `set` dinâmico, o editor não consegue aplicar edições no World *nem* no modelo de cena sem recodificar o componente inteiro a cada tecla (que mataria o diff mínimo e o live edit incremental).
- `usage` precisa existir: campo persistido vs. só runtime vs. só editor vs. somente leitura. Sem isso o Forge não distingue estado de simulação (ex.: velocidade atual) de dado de autoria, e salvará lixo ao "salvar World como cena" (1.8).

### 3d. Viewport 2D [V]

- `CanvasItemEditor` (5364 linhas): mantém `Transform2D` de vista (zoom+pan, com scrollbars virtuais), lista de seleção de `CanvasItem*` com estados "editáveis" via `_edit_*`; para cada tecla/mouse decide a *drag type* (33 valores: alças de redimensionar, âncoras, mover X/Y, escalar, rotacionar, pivô, guias…) e aplica **em todos os itens selecionados ao mesmo tempo** a partir de um estado salvo no início do drag (`_save_canvas_item_state` / `_restore_canvas_item_state` / `_commit_canvas_item_state` em bloco, criando UMA ação de undo com `_edit_get_state` antigo/novo).
- Snap: função única `snap_point/snap_transform` que combina grade, pixel, guias, pai, âncoras, lados/centro próprio e de outros nós (`SnapMode` bitfield) com `smart_snap`; snap de rotação/escala com passo; ponto de referência do grupo = bounding box ou pivô do primeiro.
- Hit-testing: `_get_canvas_items_at_pos`, varrendo a árvore do fim para o início (ordem z), respeitando trava e grupos (`_edit_lock_`, `_edit_group_` = clicar seleciona o pai do grupo).
- Gizmos específicos por tipo são plugins (`forward_canvas_draw_over_viewport`, `forward_canvas_gui_input`).
- Recentemente (4.8-dev) o núcleo de manipulação foi separado em `CanvasItemManipulator` (RefCounted, usa `Callable`s para obter seleção, transformações local/global e posição do mouse) para ser reusado pelo jogo em execução. **Lição: a lógica de manipulação deve ser independente do modelo (callbacks de transform), senão não serve para editar o jogo rodando.**
- Para o Forge: a transformação de N seleções exige **transform global de cada entidade** (`GlobalTransform`, 3.1) e **inversão do pai** para escrever o `Transform` local; render do viewport deve suportar overlay (seleção, grade, guias, gizmos) em uma camada sem câmera (3.6 `RenderLayer`) e **picking** (teste de ponto/retângulo contra sprites, com z e alfa) — o PLANO não tem "picking" em nenhuma etapa (ver seção 4).

### 3e. Avaliação: o editor deve editar o modelo de cena (SceneFile) e não o World?

**Como o Godot resolve:** o editor edita uma **árvore de Nós viva** (a mesma estrutura do jogo). `PackedScene::pack()` serializa comparando cada propriedade com o valor padrão da classe e com o estado da cena-base (`PropertyUtils::get_property_default_value`, `_find_base_scene_state` [V `packed_scene.cpp:1051`]; só grava diferenças, por isso diffs pequenos e instâncias com overrides). O editor NÃO tem um modelo de documento separado: documento == nós. O preço: os nós do editor têm um subconjunto "editor only" (metas `_edit_lock_`, `_edit_group_`), e tudo passa por `set()/get()` genérico (reflexão).

**Para o Forge, três opções:**
- **(A) Editar o World** (documento = World ECS; salvar via 1.8). Prós: um só modelo, inspetor/gizmo/undo usam a mesma API do jogo; render do viewport = render do jogo. Contras: o World **perde informação de autoria**: ordem de irmãos, nome/ID textual, overrides de prefab (uma instância vira entidades soltas e não se sabe o que era override), componentes desconhecidos preservados (1.3), `prefab` + `overrides`, metadados do editor, comentários/ordem de chaves, valores "padrão vs explicitamente iguais ao padrão". Salvar World→cena (1.8) **não é ida e volta** se houver prefabs. O gate 1 só prova ida e volta cena→World→cena para cenas sem edição.
- **(B) Editar o SceneFile (modelo de documento) e derivar o World** (documento = `SceneFile` imutável/valor, comandos sobre ele, World é projeção). Prós: preserva tudo que o arquivo tem (prefabs, overrides, desconhecidos, ordem); diff m��nimo garantido (o escritor determinístico 1.2 escreve o mesmo modelo); undo = comandos sobre um valor (snapshot barato: `SceneFile` é struct COW); hot reload é "aplicar o mesmo comando ao World". Contras: dois modelos para manter; o editor precisa de um *mapeamento* ID↔Entity (que 1.8 já tem) e de um "aplicador" `SceneFile → World` incremental (não só instanciar tudo).
- **(C) Híbrido**: documento é `SceneFile`; viewport e inspetor leem de um World "sombra" mantido por aplicação incremental dos mesmos comandos (igual ao que o jogo recebe no live edit). Esta é essencialmente (B) com o World do editor como mais um "jogo" conectado ao mesmo fluxo de comandos.

**Recomendação: (C).** Motivos: (1) edição de prefab com overrides e componentes desconhecidos é impossível sem o modelo do arquivo; (2) o critério do Gate 6 ("diff mínimo no git") exige escrever a partir do modelo do arquivo; (3) o mesmo fluxo de comandos serve o viewport, o jogo embutido, o jogo em execução e o undo (ver 3a/3b); (4) `World` com COW e `Sendable` já torna barato manter uma cópia do editor. Consequências para Fase 1/3 (abaixo).

**O que isto exige nas Fases 1 e 3 (custoso de corrigir depois):**
1. **`SceneFile` como modelo de edição de primeira classe, não "só Codable".** 1.1 define `SceneFile`/`EntityRecord`; precisa ser um valor com API de mutação por comando (inserir/remover entidade, set de campo por caminho, mover na lista de irmãos), índices por ID (dicionário ID→posição) e versão/`revision`. Hoje é "modelos Codable, sem validação".
2. **Ordem de irmãos explícita.** O sparse set do ECS não tem ordem; Godot salva `index` dentro do pai e a ordem de desenho em 2D depende disso (sem `z_index`). O formato tem "um objeto por entidade" e `parent` como componente, mas nada define a ordem entre irmãos nem entre entidades no arquivo. Decidir: lista `entities` ordenada é a ordem dos irmãos (simples, mas reordenar muda muitas linhas) **ou** `order` fracionário/`index` por pai. Impacta render (3.5 ordenação por z) e diff.
3. **IDs estáveis: formato, geração e colisão.** O exemplo do PLANO usa `"id":"player"` (legível). Para o editor é preciso: geração automática única (UUID curto ou contador por cena?), renomeação sem quebrar referências (`entity refs` em componentes: alvo de câmera, junta, "follow"), e **referências entre entidades por ID** no schema (tipo de campo `EntityRef`) para que o inspetor tenha um seletor e para que deletar/duplicar atualize referências. O Godot sofre aqui: `NodePath` em propriedades é a fonte dos piores bugs de duplicar/reparentar; usou `PROPERTY_USAGE_NODE_PATH_FROM_SCENE_ROOT`, `unique_id` por nó (adicionado depois, `SceneState::get_node_unique_id` [V]) e `update_node_reference`. **Decisão:** ID separado de nome de exibição; `EntityRef` tipado desde o v1.
4. **Prefabs: modelo de override (1.5).** Precisa definir *agora* operações de override além de "setar campo": **adicionar componente**, **remover componente**, **remover entidade filha do prefab**, **adicionar filha na instância**, **reordenar**. O Godot só permite overrides de propriedade + adicionar filhos (não deleta nós herdados) [I: regra conhecida do editor; não reverificei]. Se o Forge permitir deleção de filhos herdados precisa de "tombstones" no formato. Também "editar prefab afeta instâncias" (live edit espelhado, 3a-4) e "aplicar ao prefab" (6.10).
5. **Valor padrão por campo no registro (1.3).** Sem isso: não há "resetar", não há serialização incremental (só gravar o que difere do padrão / do prefab), e o diff mínimo é impossível ao adicionar um campo novo com valor padrão (ou grava todos os campos sempre, e cada novo campo reescreve todas as cenas). Decidir: "sempre grava tudo" (simples, diff maior quando o schema evolui) vs "só não-padrão" (diff menor, exige default estável e migração se o default mudar — isto é um problema real no Godot: mudar o padrão de uma propriedade altera cenas antigas).
6. **Registro com `get/set` dinâmico, hints e `usage`** (3c).
7. **Caminho de campo (`FieldPath`)** padronizado: `entityID/component/field[.sub][index]` para comandos, animação (ANI), live edit e mensagens de erro do validador (1.4 já tem caminhos `entities[3].sprite.texture`, mas por *índice*, que não é estável: use ID).
8. **Serialização incremental/diff:** o escritor determinístico (1.2) escreve o arquivo inteiro; aceitável para salvar, **mas** o live edit precisa de mensagens incrementais (3a). Além disso, ter "diff entre dois SceneFile" como função de biblioteca (gera `[EditCommand]`) serve para: recarregar após mudança externa no git/Xcode, e para o fallback de hot reload. Pôr essa função na Fase 1 (nova etapa 1.11) e testar com os fixtures.
9. **UID de assets** (seção 1, EDT-10).
10. **Vista/metadados do editor**: guias, trava, agrupamento, zoom salvo, dobras: onde ficam? No Godot `_edit_lock_` vai na própria cena; guias vão em `metadata/_edit_vertical_guides_` da cena. Decidir um bloco `"editor": {...}` reservado no schema (preservado pelo jogo, ignorado em release) para evitar schema-break depois.
11. **Componentes desconhecidos preservados (1.3):** já previsto. Confirmar que o editor **mostra** desconhecidos (JSON cru, somente leitura) e não os perde ao editar.
12. **Fase 3.1-3.7:** o `GlobalTransform` e o renderer precisam de **picking** (API `entities(at: point)`/`(in: rect)` ordenado por z, com teste de alfa opcional), **overlay/debug draw** (linhas/formas em espaço de mundo e de tela, DBG-02) e **render de World a textura offscreen a pedido** (já em 3.2) — o viewport do editor usa isso. Nada disso está nas etapas 3.x.
13. **Edição não pode depender do loop do jogo:** `ForgeView` (3.3) deve permitir um modo "editor" (sem passo de simulação; redesenha sob demanda; `Schedule` só com sistemas de preparação de render: transformações e animação de pré-visualização).
14. **Concorrência:** mensagens do protocolo chegam numa thread; o `World` do jogo só pode ser escrito na fila da simulação: definir *ponto de aplicação* dos comandos recebidos (entre quadros, antes de `update`), equivalente ao `Commands.apply`. Documentar em ECS.md (hoje nada).

---

## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA

Base: PLANO.md (Fases 1, 3, 6, 7, 8) e ROADMAP_POS_MVP.md (§3, §4).

**P-1. "Editor começa após o Gate da Onda 3" (PLANO §"Fases 5 em diante"; ROADMAP §3 e §4 "a partir do Gate 3").** Observação sobre a sigla: no ROADMAP, "Gate 3" na trilha do editor parece ser o gate da Onda 3 (física dinâmica), enquanto no PLANO.md "Gate 3" é o gate da **Fase 3** (renderer). O texto do ROADMAP §3 diz "depois do Gate da Onda 3", e o §4 diz "a partir do Gate 3": ambíguo. Precisa ser uniformizado (chamar "Gate O3").
Por que começar o editor só depois da Onda 3 é errado: ~27 a 32 semanas (Ondas 1-3 ≈ 24-29 semanas pelo resumo) de componentes, formato e registro serão escritos **sem nenhum consumidor real do editor**. As "decisões" de 3e (ID estável, ordem, defaults, EntityRef, overrides de prefab, FieldPath, `set` dinâmico) só mostram seus defeitos quando algo tenta editar. Corrigir o formato depois de 30+ componentes (colisão, juntas, animação com referência a entidades) é retrabalho em cadeia e exige migrações v1→v2 reais.
**Recomendação:** **editor mínimo logo depois do Gate 3 do PLANO (Fase 3: renderer)**, antes ou em paralelo ao Gate 4/MVP, com escopo apenas: abrir/salvar `SceneFile` (6.1), hierarquia (6.3), inspetor gerado (6.5), mover/escalar/girar com undo por comandos (6.4/6.6 reduzidos), viewport com pan/zoom e picking (6.2). Sem tilemap, animação, assets, prefabs. Custo estimado: 6-8 semanas (M+L). Benefício: valida 1.1-1.8 e o Gate 1 com uso real; o "demo game" da 4.1 pode ser montado nele (e fornece teste de usabilidade). A trilha completa (6.7-6.10, editores de tilemap/animação) continua depois do MVP, conforme a necessidade.
Ponto a favor do PLANO: "Sem tração, ajustar a API antes de construir o editor" (Gate 4) é prudente para o editor *completo*; mas isso não impede um editor interno mínimo para validar o formato (que é ferramenta de desenvolvimento, não produto).

**P-2. 1.3 (Registro de componentes).** Hoje diz "expõe metadados (nome, campos, tipos)". Insuficiente: faltam **valor padrão, hints (range/enum/arquivo/recurso), `usage`/visibilidade, get/set dinâmico, EntityRef, grupos, versão por componente para migração**. Sem isso 6.5 "inspetor gerado" é inviável ou vira reescrita. Mover a decisão (macro vs Mirror) para spike na Fase 0B ou início da Fase 1. (Ver 3c.)

**P-3. 1.5 (Prefabs) e 6.10 (Prefabs no editor).** O modelo de override (remover componente/entidade, adicionar, reordenar) deve ser decidido em 1.5, não em 6.10. Hoje 1.5 só menciona "resolução com overrides", "prefixo de IDs". E "ID estável prefixado pelo caminho da instância" é frágil (3e-3). Mover a parte de design de overrides para o início de 1.5 e escrever os casos de teste do editor (aplicar ao prefab, reverter override) já lá.

**P-4. 1.8 (Cena ⇄ World) e 6.1.** "Salvar um World como cena" não é ida e volta na presença de prefab, ordem e campos padrão (3e-A). 1.8 deve ser reescrita como: (a) **SceneFile → World incremental** (aplicar comando/diff) e (b) World → SceneFile apenas como *exportar snapshot de jogo* (sem autoria), com teste explícito das perdas. O Gate 1 ("ida e volta idêntica") valida só a serialização textual, não a edição.

**P-5. Falta uma etapa de "comandos de edição" (`EditCommand`, `EditTarget`) em lugar nenhum.** 6.6 "Desfazer/refazer por comandos sobre o modelo de cena" está na Fase 6, mas Fase 7 (7.2 "Diff e aplicação da cena no World por ID estável") depende do mesmo vocabulário, e o editor mínimo (P-1) também. Criar etapa **1.11 "Comandos de edição e diff de cenas"** (inversíveis, serializáveis, aplicáveis ao `SceneFile` e ao `World`; função `diff(a,b) -> [EditCommand]`), antes de 6.x.

**P-6. 7.1-7.4 (Hot reload) depende de 6.6 (comandos) e de ter o protocolo de mensagens.** O PLANO 7.2 fala em "diff e aplicação da cena" (modelo de recarregar o arquivo); o Godot prova que o caminho robusto é mensagens incrementais geradas pelo sistema de undo (3a-3). Reescrever 7.1/7.2: "Protocolo editor↔jogo (com versão)", "Aplicador de comandos no World", "Fallback de recarga total via diff". Também adicionar `reload_cached_files` (textura/atlas modificados) como 7.5, que é o caso mais comum do dia a dia e **não** aparece na Fase 7.

**P-7. Fase 7 (≈ 3 semanas) vem DEPOIS do editor completo (Fase 6, 10-14 semanas) mas o core do hot reload é independente de 6.7-6.10.** 7.1-7.3 só precisam de 6.1, 6.5, 6.6. Puxar para junto do editor mínimo (P-1). O hot reload é a principal razão de ser do editor separado do Xcode (o PLANO diz "editor separado") e deve estar na lista de validação do formato cedo.

**P-8. Fase 8 (templates Xcode, plugin SwiftPM) vs. 6.7 "Navegador de assets (importar imagens, gerar atlas)" e 3.4 (`forge atlas`).** O plugin SwiftPM de build (8.2: empacota assets e gera atlas) é o lugar onde UIDs/`.import` e dependências de assets se materializam; se 8.2 só vier depois do editor, 6.7 terá que inventar o próprio pipeline de importação. Puxar o esboço de 8.2 (manifesto de assets + UID) para antes de 6.7, ou tratar o "pipeline de assets" como etapa 3.4b. Além disso **o editor tem que falar com o projeto Xcode**: onde ficam as cenas (pasta do pacote/bundle), como o editor lança o jogo (Xcode run? `swift run`? binário já compilado?) e como registra os **componentes do usuário** (código Swift compilado, só existe no app do jogo!). Esta última é a questão mais difícil e **não aparece em nenhum documento**: o editor é um app separado e não conhece os tipos `Component` do jogo do usuário, então não consegue gerar o inspetor deles. Opções: (i) o jogo exporta o esquema do registro (`forge export-schema` → JSON Schema/metadata, já previsto em 1.10) e o editor o lê, com atualização ao recompilar; (ii) o editor carrega um `.dylib`/framework do jogo (frágil com Swift 6/ABI); (iii) processo auxiliar "schema host" do jogo que responde ao protocolo. Recomendo (i)+(iii). Isso precisa ser decidido antes de 6.5 e implica que 1.10 (JSON Schema gerado do registro) é pré-requisito do editor, não "ferramentas".

**P-9. ROADMAP §4 — tabela "Ferramenta → Depende de".** Alguns problemas: "Editor de animação depende de F2.06" sem o pré-requisito **FieldPath/EntityRef** (P-3/3e-7); "Editor de tilemap depende de F5.10, F5.11" (Onda 5, 10-12 semanas, bem depois); "Gizmos de física (F1.08, F3.06)" ok; "Depurador / inspetor remoto depende de Fase 7" ok, mas o inspetor remoto é barato se o protocolo existir e deveria entrar com o editor mínimo. Faltam na tabela: **viewport/picking/overlay** (dependência de render 3.x), **editor de polígonos de colisão** (necessário para F1.x colisão poligonal), **editor de curvas/gradientes** (ANI-09), e **editor de atlas de sprites/SpriteFrames** cedo (sem ele o importador de `.sks` gera dados que ninguém edita).

**P-10. "Para cada feature das ondas 4-10, a definição de pronto inclui: campos no inspetor, gizmo, item no menu, hot reload" (ROADMAP §4) mas as Ondas 1-3 ficam de fora dessa regra** (a trilha começa "a partir do Gate 3"). Isso cria uma dívida de 35 features (Ondas 1-3) sem editor. Ou a regra vale desde a Onda 1 (com o editor mínimo em paralelo, P-1), ou cada feature das ondas 1-3 entrega "metadados de registro completos" (que é a única parte não-adiável), e o resto é dívida registrada.

**P-11. Fase 6 estimada em 10-14 semanas contém 6.2 a 6.10 sem itens de: diálogos de arquivo/abas de cena, play/stop + jogo embutido ou lançado, console de log (EDT-09), configurações de projeto (EDT-19), árvore de dependências de assets.** EDT-05/09 só aparecem como "Fase 7". Reclassificar: "Play + console" pertencem ao editor mínimo (P-1).

**P-12. PLANO 3.13/3.14 e 3.6 são pré-requisitos do editor mas sem o requisito de picking/overlay** (3d). Acrescentar um critério em 3.5/3.6: "API de picking e de linhas de depuração".

---

## 5. ESFORÇO (evidência `wc -l`, todos medidos nesta máquina [V])

| Componente do Godot | Linhas (.cpp) | Observação |
|---|---|---|
| `editor/scene/canvas_item_editor_plugin.cpp` | **5 364** (+ `scene/debugger/canvas_item_manipulator.cpp` **2 311**, extraído recentemente) | Viewport 2D completo: ferramentas, snap, guias, réguas, pivô, lock/group, gizmos, scrollbars, atalhos. ≈ 7,7 mil linhas somando o manipulador. |
| `editor/inspector/editor_inspector.cpp` | **6 577** (+ `editor_properties.cpp` **4 428**, `_array_dict` 1 842, `_vector` 267 = **13 114** total) | Inspetor + ~50 tipos de editor de propriedade; não inclui `multi_node_edit` (378), `editor_resource_picker`, previews. |
| `editor/animation/animation_track_editor.cpp` | **10 084** (+ `_plugins` 1 397, `animation_bezier_editor` 2 757, `animation_player_editor_plugin` 2 548 = **16 786**) | Maior arquivo da área. AnimationTree (blend tree/state machine/blend space) não contado. |
| Editor de tiles (`modules/tilemap/editor/*`) | **14 834** cpp + 2 031 h ≈ **16 865** | `tile_map_layer_editor` 4 712; `tile_set_atlas_source_editor` 3 073; `tile_data_editors` 3 068; `tile_set_editor` 1 077; mais diálogos (atlas merging, proxies, scenes collection). Runtime associado: `tile_set.cpp` 7 200 + `tile_map_layer.cpp` 3 917. |
| `editor/docks/scene_tree_dock.cpp` | **5 504** (+ `scene_tree_editor.cpp` 2 732) | 8 236: dock de cena. |
| `editor/docks/filesystem_dock.cpp` | **4 874** (+ `editor_file_system.cpp` 3 815, `dependency_editor.cpp` 1 253) | Navegador + indexação + dependências ≈ 9,9 mil. |
| `editor/editor_node.cpp` | **9 879** (+ `editor_data.cpp` 1 463) | Casca do app, abas de cena, salvar/abrir, execução, menus. |
| Undo/redo | `core/object/undo_redo.cpp` **562** + `editor/editor_undo_redo_manager.cpp` **595** | Pequeno! ≈ 1,2 mil linhas: é o mais barato e o mais valioso. |
| Editores 2D específicos (`editor/scene/2d/*` + `physics`) | **7 939** | polígonos (992+1 613), Path2D 1 010, colisão 750, Sprite2D 746, partículas 757, SpriteFrames (fora, 2 853)… |
| Depuração/live edit (`core/debugger` 2 059 + `scene/debugger` 6 893 + `editor/debugger` ≈ 7 700) | **≈ 16 981** no total | Live edit propriamente dito: `scene_debugger.cpp` 1 436 + partes de `script_editor_debugger.cpp` (2 546). O resto é profilers, DAP, seleção em runtime (1 915), manipulador. |
| Execução (`editor/run/*`) | **4 205** | game view embutido 2 016. |
| Configurações, projeto, exportação | 11 080 (settings) / 5 999 (project manager) / 16 748 (export) | Export é APPLE/Xcode no Forge. |

**Onde o Forge subestimou (minha avaliação, baseada nessas magnitudes; o tamanho do Forge é de mais ou menos 1/10 do Godot por decisões ECS/SwiftUI [I])**

| Item do Forge | Estimativa do Forge | Minha estimativa | Justificativa |
|---|---|---|---|
| Fase 6 inteira | 10-14 semanas | **28-40 semanas** para 6.1-6.10 com qualidade; **6-8 semanas** só o núcleo mínimo (P-1) | Só o conjunto viewport+inspetor+cena+undo do Godot soma ≈ 30 mil linhas C++; SwiftUI corta ~2-4x, mas não zera. |
| 6.4 Seleção e gizmos (snap, múltipla seleção) | parte de 6.x | **L a XL** (3-5 semanas) | canvas_item_editor + manipulador ≈ 7,7 mil linhas; hit-test por z, alfa, travas, grupos, snap combinado. |
| 6.5 Inspetor gerado | parte de 6.x | **L** (2-4 semanas) para os tipos básicos; **XL** com arrays/dicts/recursos/arrastar | 13 mil linhas no Godot (grande parte array/dict e recursos). |
| 6.6 Undo/redo | parte de 6.x | **M** (1 semana) o núcleo; **M a L** a integração (agrupamento, abas, estado "sujo") | núcleo Godot 1,2 mil linhas, barato se o modelo de comandos for bem-feito (3b). |
| 6.8 Editor de tilemap | parte de 6.x | **XL** (6-10 semanas), isolado | ≈ 16,9 mil linhas (pincel/balde/terreno + editor de TileSet). O Forge só menciona "pincel, balde, camadas" (TIL-19) e esquece o **editor de TileSet** (atlas, colisões/oclusão/navegação por tile, terrenos). Isso é mais da metade do trabalho. |
| 6.9 Editor de animação | parte de 6.x | **XL** (6-10 semanas) | 16,8 mil linhas (trilhas, Bézier, chaves pelo viewport, onion skin). |
| EDT-15 Editor de SpriteFrames | "editor de sprites" | **L** (2-3 semanas) | 2,8 mil linhas. |
| Fase 7 Hot reload | ≈ 3 semanas | **M a L** apenas se o modelo de comandos (1.11) e o protocolo existirem; **XL** (6+ semanas) se forem inventados aqui + jogo embutido | O live edit é pequeno (≈ 1,4 mil linhas + 400 no editor), mas pressupõe comandos/paths/undo e tem política de estado. |
| 6.7 Navegador de assets + importação | parte de 6.x | **L** (3-4 semanas) | `filesystem_dock` 4,9 mil + dependências 1,3 mil + importação. Mover/renomear corrigindo referências exige UID. |
| EDT-05/09 Play + console | Fase 7 (sem estimativa) | **M** (1-2 semanas) | editor_run + run_bar ≈ 1,1 mil; jogo embutido sem IOSurface/CAContext é mais. |
| EDT-08 Depurador | P2 "Fase 9" | **L** árvore/inspetor remoto (barato se protocolo pronto); profilers = Instruments | ver seção 1. |
| 1.3 Registro de componentes + macros | 1 etapa de 1-5 dias | **L** (2 semanas) | precisa de get/set dinâmico, hints, defaults, EntityRef, usage: é o "ClassDB + PropertyInfo" do Forge. |
| 1.5 Prefabs | 1 etapa | **L** | overrides com adição/remoção, propagação, IDs estáveis (P-3). |
| Etapa nova 1.11 Comandos+diff | — | **M a L** | ver P-5. |

Observação: a tabela "Tamanhos" do ROADMAP tem XL = "> 3 semanas", portanto os itens 6.8 e 6.9 são XL por definição; não há XL nas etapas 6.x do PLANO (todas são linhas de 1 bullet), o que esconde o risco.

---

## Resumo do que foi verificado vs inferido

- **Verificado [V]**: todos os `wc -l`; a existência e o conteúdo dos arquivos citados; o protocolo de mensagens do `SceneDebugger`/`LiveEditor` (nomes, roteamento por caminho, caches, `keep_transform`); hook `set_property_notify_callback`; `UndoRedo` (ações, merge 800 ms, `backward_undo_ops`); `EditorUndoRedoManager` (histórico por objeto, `REMOTE_HISTORY`); `PropertyInfo`/`PROPERTY_HINT_*`/`PROPERTY_USAGE_*`; `MultiNodeEdit`; `CanvasItemManipulator` (ferramentas, drag types, snap); ausência de "safe area" no editor 2D; metas `_edit_lock_`/`_edit_group_`; flags de lançamento (`--debug-*`, `--editor-pid`, `--remote-debug`); lista de monitores de `Performance`.
- **Inferido [I]**: ausência de handshake de versão no protocolo; detalhes do loop pausado do depurador; regras de override de instâncias (não deletar nós herdados); formato de trilhas de animação (`NodePath:prop`); nomes das abas de Project Settings; nomes de pastas de cache de importação; estimativas de esforço do Forge (minhas); viabilidade de `CAContext`/IOSurface para embutir o jogo.
- Não li: o conteúdo de `editor/version_control`, `animation.cpp`, nem as páginas `doc/classes` (EditorPlugin, EditorDebuggerPlugin, EngineDebugger etc.); as afirmações sobre essas classes vêm dos cabeçalhos/fontes lidos, não da doc XML.
