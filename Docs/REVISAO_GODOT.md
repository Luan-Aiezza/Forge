# Revisão do plano contra o código-fonte do Godot

**Base:** Godot 4.8-dev, commit `c016f22009aa773f0b2e6fce72baec168746491f` (`/Users/luan/Documents/GitHub/godot`), lido em 2026-10-05.
**Método:** 10 revisores (um por área) compararam `GODOT_PARITY.md`, `ROADMAP_POS_MVP.md` e `PLANO.md` com o código real. Cada relatório está em `Docs/revisao-godot/` com evidência (`arquivo:linha`), marcando o que foi **[V]erificado** no código e o que é **[I]nferência**. Conferi pessoalmente, no código, as afirmações mais decisivas (ver §8).

**Veredito curto.** O plano estava certo no escopo e errado em três coisas que custam caro: (1) **decisões de formato e de API que precisavam ser tomadas antes da Fase 1** e só apareciam nas Ondas 5 e 6; (2) **inversões de dependência** (coisas usadas antes de existirem); (3) **estimativas de duração que não somavam com o tamanho das próprias etapas** (o plano estava 2× a 4× abaixo do real). **175 dos 308 itens do catálogo receberam correção ou complemento** (parte erros factuais de nome, semântica e default; parte omissões), todos listados em `GODOT_PARITY.md` → *Errata*, e **137 itens novos** foram adicionados.

---

## 1. As 15 decisões que precisam ser tomadas ANTES de escrever a Fase 1

Todas mudam o formato de arquivo ou a API pública. Corrigi-las depois exige migração de schema e retrabalho em cadeia. Estão agora na etapa **0B.3b (ADRs)** do `PLANO.md`.

| # | Decisão | Por quê (evidência no Godot) | Recomendação |
|---|---|---|---|
| 1 | **Como a cena referencia um asset**: só caminho, só UID, ou os dois | O Godot guarda `uid` **e** `path`; se o UID falha, cai no caminho. UIDs vivem no cabeçalho da cena, no `.import` e num arquivo `.uid` lateral (`resource_format_text.cpp:478-505`). O PLANO fixava só caminho; o UID (RES-04) só chegaria na Onda 5 e forçaria migrar todas as cenas. | Referência `{uid, path}` desde o v1. Caminhos relativos à raiz do projeto. |
| 2 | **UID como texto no JSON** | O JSON do Godot lê todo número como `double` (`core/io/json.cpp:393`): inteiros > 2⁵³ se corrompem. | UIDs e IDs grandes sempre como **string**. |
| 3 | **Um envelope para cena e recurso?** | `.tscn` e `.tres` são o mesmo formato com cabeçalhos diferentes; `PackedScene` é um `Resource`. O catálogo propunha dois schemas. | Um envelope `{ kind, version, uid, … }`. Prefab = cena. |
| 4 | **Existem sub-recursos embutidos?** (SpriteFrames, AnimationClip, TileSet, Curve, formas de colisão compartilhadas) | O Godot usa `sub_resource` constantemente. As Ondas 2, 4 e 5 dependem de "objeto complexo referenciado por várias entidades". | Sim: embutido com id local **ou** arquivo externo, mesma sintaxe de referência. |
| 5 | **Identidade da entidade** | O Godot teve de adicionar `unique_scene_id` para os overrides sobreviverem a renomear/mover o nó-base (`packed_scene.cpp:349-375`). O PLANO prefixava o ID com o caminho da instância, o que quebra ao reparentar. | ID próprio, **separado do nome**; identidade de filho de prefab = par `(id da instância, id local no prefab)`, nunca concatenação de caminho. |
| 6 | **Ordem dos irmãos** | Define ordem de desenho (desempate de Z), de processamento e de resultados de grupos (`node.cpp`, `scene_tree.cpp:352`). O ECS não tem ordem. | A ordem no array `entities` **é** a ordem dos irmãos; `ChildOrder` explícito em runtime; teste "ida e volta preserva ordem". |
| 7 | **Referências entre entidades** | `NodePath` em propriedades é a maior fonte de bugs de duplicar/reparentar no Godot; resolve em 2ª passada (`deferred_node_paths`). | Tipo de campo `EntityRef` no registro; resolvido depois de criar tudo; duplicar/deletar atualiza referências. |
| 8 | **Modelo de overrides de prefab** | Overrides e herança são o **mesmo mecanismo**: delta contra a pilha de estados (`packed_scene.cpp:908, 1049-1065`). | Projetar herança já na etapa 1.5. Operações: setar campo, adicionar/remover componente, adicionar/remover entidade (com remoção **explícita** no JSON), reordenar, tags. |
| 9 | **Regras de serialização** | O `.tscn` omite valores padrão, grava 1 propriedade por linha, usa a menor representação que faz ida e volta exata, grava `-0` como `0` (`resource_format_text.cpp:2105-2122`, `variant_parser.cpp:1853`). "Precisão fixa" do PLANO perde dados. | Omitir defaults; folha inline (vetor/cor numa linha); número = menor representação exata, `Float` como `Float`, sem `-0`/NaN/Inf; ordem = ordem de declaração do registro. |
| 10 | **Registro de componentes (1.3)** | O inspetor, o undo, a animação e o live edit precisam de `get/set` dinâmico por `FieldPath`, valor padrão, dicas (range/enum), `usage` (persistido/runtime/editor/somente leitura), subcampos (`modulate.a`), marca "interpolável/ângulo", gancho `didMutate`, `EntityRef`, versão e aliases. `WritableKeyPath` não serializa nem lista campos. | Macro `@Component` que gera tudo isso. Vira a etapa mais importante da Fase 1 (L). |
| 11 | **Como o editor conhece os componentes do usuário** | O editor é um app separado; os tipos do jogo só existem no app do jogo. **Nenhum documento cobria isso.** | O jogo exporta o esquema do registro (`forge export-schema`) e um "schema host" responde ao editor. 1.10 passa a ser pré-requisito do editor. |
| 12 | **Modelo de edição** | O Godot edita a árvore viva. O World do Forge perde prefabs, overrides, ordem, componentes desconhecidos e metadados de editor. | Documento = `SceneFile`; **comandos inversíveis e serializáveis** (`EditCommand`); World é projeção incremental. Nova etapa 1.11. |
| 13 | **Espaço de cor e formato de pixel do alvo** | O Godot carrega `use_linear_colors` em todo o caminho 2D; `use_hdr_2d` muda formatos (`renderer_canvas_render_rd.cpp`). Difícil de reverter. | Decidir na 3.2 (BGRA8 sRGB vs RGBA16F) e documentar em `CONVENCOES.md`. |
| 14 | **Unidades e coordenadas** | A física do Godot é em pixels com defaults como gravidade 980 e limites "0,3" em px (`physics_server_2d.cpp:354-368`). | Pixels, Y para baixo (paridade), gravidade 980; documentado em `CONVENCOES.md`. |
| 15 | **Contrato do quadro** | A ordem real do quadro, os pontos de flush, o descarte acima de `max_physics_steps`, a ordem de notificações e a semântica de pausa definem o comportamento de todo o jogo (ver §3). | Tabela "o quadro do Forge" em `ECS.md`, com relógio injetável para testes. |

---

## 2. O que mudou de ordem (inversões de dependência encontradas)

| Problema | Antes | Agora |
|---|---|---|
| **Canal de eventos tipado** era usado por Timer, Area, picking, SpriteFrames, AnimationPlayer e método-de-animação, mas só existia em F5.04 (Onda 5) | Onda 5 | **Fase 3** (junto do loop, 3.3) |
| **`forge.project.json`** era usado por camadas de física, ticks, stretch, input e cena principal, mas só existia em F5.16 | Onda 5 | **3.3** |
| **Pipeline de importação (RES-05 / F5.08)** era necessário para o Aseprite (F2.04) e para o `forge atlas` | Onda 5 | **3.4b** |
| **UID de assets (RES-04)** | Onda 5 | **Fase 1** (decisão e tipo); implementação completa depois |
| **Herança de cena (F5.14)** | Onda 5 | **1.5** (mesmo mecanismo dos overrides) |
| **Instanciar prefab em runtime e `clone`** compartilham a mesma máquina | 1.5 e F5.05 separados | Uma só implementação em 1.5/1.8 |
| **Hooks de ciclo de vida, prioridade, recursos de mundo** (F1.03, F1.05, F1.06) eram pré-requisito de 3.1, 1.5 e 3.3 | Onda 1 | **3.1/3.3** |
| **Driver de simulação determinístico** (`Simulation.step`, relógio injetável) era necessário para todos os testes | F5.15 (Onda 5) | **0B.4** (a CLI `forge run --headless` fica em F5.19) |
| **SceneManager mínimo** (o jogo de demonstração troca de tela) | Onda 5 | **3.7** |
| **Núcleo de janela/escala Retina/resize/ciclo de vida** eram "Onda 7" | F7.08 | **3.3** (o Godot os acopla à view; é a fonte dos primeiros bugs) |
| **Material e chave de pipeline** estavam depois do batch e do tilemap | 3.10 | **3.5** (parte base) |
| **Abstração de comandos de desenho (`DrawCommand`)** e a decisão desenho retido × imediato | F1.19 | **3.5** |
| **Triangulação de polígonos** (Polygon2D, `draw_colored_polygon`, oclusores, colisão de tilemap) | F10.02 (Onda 10) | **3.0 / antes de F1.17** |
| **Esqueleto do passo de física** (ordem fixa, ilhas, constraints) | não existia | **F1.11 (novo)**, antes de Area e plataformas móveis |
| **Gravidade por Area** é consumida pelo integrador | F3.08 depois de F3.01 | **F3.01 depende de F3.08** |
| **Dados de física do TileSet** (polígonos, camadas) eram necessários para a colisão de tilemap (F1.17) mas só nasciam em F5.10 | Onda 5 | **F1.17a** (Onda 1) |
| **SpriteFrames** não depende do registro e dá entrega visível | depois do Tween | **antes do Tween** |
| **Álgebra de valores** (`+ − × interpolar`) é comum a Tween e Animation | implícita | **F2.01** |
| **Trilha de áudio da animação** dependia de um 3.12 insuficiente | F2.07 (Onda 2) | **Onda 6** |
| **AStarGrid** não depende de tilemap | F8.01 (Onda 8) | **Onda 5** (independente) |
| **Editor** só depois da Onda 3 deixaria 25–30 semanas de formato sem consumidor | Fase 6 | **Editor mínimo logo depois do Gate 3** |

---

## 3. "O quadro do Forge": o que o Godot realmente faz (vira contrato)

Derivado de `Main::iteration` e `SceneTree` (`main/main.cpp:4948-5200`, `scene/main/scene_tree.cpp`).

```
por quadro de render:
  acumulador → N passos físicos (descarta o excedente acima de max_physics_steps = 8; jitter_fix; delta suavizado)
  para cada passo físico:
    flush de input · prev := curr dos transforms movidos · sync do servidor de física (entrega contatos do passo ANTERIOR)
    physics_process dos nós (ordem = prioridade, depois ordem da árvore)
    flush de mensagens · timers e tweens (modo físico) · queue_free · 
    PASSO DO SERVIDOR DE FÍSICA (simula DEPOIS do código do jogo)
  process dos nós → troca de cena → timers/tweens (idle) → queue_free → render
```

Consequências: (a) contatos chegam no início do tick seguinte; (b) `queue_free` executa várias vezes por quadro e o nó continua processando até lá; (c) pausar a árvore também desliga a física para todos, inclusive nós `ALWAYS`; (d) `process_step` entregue aos nós não é o tempo real; (e) `_ready` dos filhos roda antes do pai, `enter_tree` do pai antes dos filhos; (f) mutar a hierarquia durante a propagação é erro. Tudo isso entra em `ECS.md`.

**Armadilha de ECS:** no Godot a ordem de processamento é por instância (prioridade, depois ordem da árvore). Um `forEach` sobre um conjunto esparso **não** respeita isso, e gera atraso de 1 quadro (câmera atrás do jogador). Sistemas que dependem de ordem (seguir, transform, desenho) precisam de uma **lista pré-ordenada por árvore** mantida como cache.

---

## 4. Decisões de arquitetura confirmadas ou corrigidas pelo código

| Tema | Achado | Efeito |
|---|---|---|
| **Física** | **Não existe Box2D no Godot.** Só o `godot_physics_2d` próprio (11.478 linhas; SAT, sem GJK/EPA). A paridade só é verificável contra ele. O `move_and_slide` vive na cena, por cima de `body_test_motion` (recuperação + varredura por bisseção + rest info); Box2D não entrega isso. Damping, atrito (`abs(min)` com `rough` negativo), quique (soma) e máscara (assimétrica) divergem do Box2D. | **Física própria**, portando o GodotPhysics2D, atrás de uma fronteira `PhysicsBackend`. Spike S6 passa a comparar `move_and_slide` com o Godot, não a checar se compila. |
| **Render 2D** | Ordenação = **counting sort por Z (8193 listas) + ordem DFS da árvore; nunca por textura.** Batch = corrida de itens consecutivos com o mesmo estado. Instância fixa de 128 bytes, quads sem vertex buffer. Polígono/Line/Mesh **não** entram em batch. Z não cruza `CanvasLayer`. | Corrigir 3.5. Chave única `(camada, z, ordem)`. |
| **Luz 2D** | Laço por fragmento com até 16 luzes/item (256/render), sem passe de luz; sombra em mapa polar 2048×512 em 4 quadrantes; ≈2,2 mil linhas. **Não depende de SubViewport.** PointLight sem textura não renderiza. | F4.13 vira 5 partes; dependência de F4.08 removida. |
| **Shader** | O usuário escreve um **trecho** (ganchos `vertex/fragment/light`) injetado num template, com built-ins. | Em MSL, precisa de um prelúdio com built-ins; senão o usuário reescreve o pipeline inteiro. |
| **Câmera** | O smoothing do Godot é `lerp(speed·dt)` instável (o código tem um FIXME). `Camera2D.priority` **não existe**. | Comportamento estável por padrão; paridade exata atrás de flag; prioridade = extensão do Forge. |
| **Tilemap** | Está em `modules/tilemap/`. Um `CanvasItem` por quadrante; um comando por tile; "um draw call por camada" é falso. Colisão = corpos por quadrante com **polígonos fundidos por Clipper**. Terrenos: solver **guloso e dependente de ordem**, sem backtracking, sem oráculo externo. | Fatia mínima para o MVP definida (§5). Chunks densos em vez do mapa de células do Godot. |
| **Partículas** | CPU e GPU são classes separadas com defaults diferentes. Colisão de partícula usa o **SDF de oclusores de luz**, não a física. Attractors não existem em 2D. | Começar na **CPU** (SoA, PRNG com semente), buffer de instâncias já como `MTLBuffer`; migrar para Metal compute depois. |
| **Animação** | O blend **soma deltas sobre o valor de RESET**, não interpola A↔B. Tween e Animation compartilham a aritmética de valores. 7 modos de interpolação (Makima novo); cada chave tem easing próprio. | Protocolo de álgebra de valores antes do Tween; registro com acessores por campo. |
| **Áudio** | Mixagem na thread do SO em blocos de 512; a thread não conhece a cena. Todo player tem `bus`. O ouvinte 2D padrão é o **centro da tela**, não a câmera. `AudioStreamPolyphonic` é a referência do "tocar e esquecer". Sample playback só existe para Web. | `AudioSource.bus` desde o v1; decidir cedo o modelo de voz (pool de `AVAudioPlayerNode` × `AVAudioSourceNode`). |
| **Input** | **O Godot não usa GCController**: usa SDL3 (que por baixo usa GC). O estado de polling é atualizado **antes** do dispatch: a UI nunca bloqueia `is_action_pressed`. `just_pressed` depende da fase (físico × quadro). Picking é adiado para o tick de física. `VirtualJoystick` já existe. tvOS e Game Mode **não existem** no Godot. | Contrato de tempo do input na 3.3; política explícita de polling com `TextField` focado. |
| **Ciclo de vida Apple** | Perder foco invalida o `CADisplayLink`, para o áudio e solta teclas presas. Resize ao vivo força uma iteração dentro de `displayLayer:`. A escala Retina usa a **maior** escala entre as telas (armadilha). | Tudo isso nasce com o `ForgeView` na 3.3. |
| **Editor** | O live edit do Godot **não é diff de cena**: são mensagens por operação, geradas pelo próprio undo/redo (`UndoRedo::set_property_notify_callback`), sem versão de protocolo. O undo/redo central tem só ≈1,2 mil linhas. | 7.2 reescrita: protocolo versionado de comandos. |
| **Texto** | O Godot usa HarfBuzz+ICU+FreeType; Core Text só enumera fontes. O oversampling vem do viewport, não do zoom da câmera. `rich_text_label.cpp` tem 8.745 linhas. | 3.9 é L (não M); RichText é XL. |

---

## 5. Menor fatia útil de cada área grande (para o MVP)

- **Tilemap (3.8):** atlas em grade (com padding de textura), forma quadrada (a matemática iso/hex é parametrizável, ≈230 linhas), API de células, bits de flip por célula, dados customizados tipados (`get_cell_tile_data`), chunks densos com sujo-por-chunk e culling, formato JSON. **Fica para depois:** colisão, animação, alternativos, y-sort, terrenos, Tiled, padrões, tiles-cena.
- **Mixer de animação v1:** trilhas `value` e `method→evento`; blend por soma de deltas sobre RESET com normalização ligada; crossfade no player; sem captura, sem `callback_mode_discrete` configurável; guardar no formato os campos que o Godot tem (`transition` por chave, `interpolation`, `loop_wrap`, `update_mode`).
- **Áudio (3.12):** `AudioSource` com `bus`, Master + buses nomeados (volume, mute, send), `max_polyphony` com política "mata a mais antiga", `playOneShot(bus:)`, loop com pontos, música em stream, sessão de áudio (interrupção, mudança de rota).
- **Editor mínimo:** abrir/salvar `SceneFile`, hierarquia, inspetor gerado, mover/girar/escalar com undo por comandos, viewport com picking e overlay, Play + console, protocolo de live edit versionado.

---

## 6. Esforço: como as estimativas mudaram

Os revisores mediram o código do Godot (`wc -l`) e compararam. As maiores subestimativas:

| Item | Antes | Agora | Evidência |
|---|---|---|---|
| Fase 1 | ≈3 sem | **12–23 sem** | registro (L), prefabs (L), escritor (M), comandos/diff (M–L), decisões de formato |
| Fase 3 | 8–10 sem | **23–38 sem** | 3.3 (L), 3.4 (L–XL, dividida), 3.5 (L), 3.9 (L), 3.10 (L), 3.11 (XL em 3 partes), 3.13 (L) |
| Física (Ondas 1+3) | 16–20 sem | **≈ 38–63 sem** (soma das etapas) | GodotPhysics2D ≈11,5 mil linhas + servidor 5,1 mil + cena 6,7 mil |
| Animação (F2.01–F2.08) | parte de 8–9 sem | **≈ 9–18 sem** | núcleo 12,3 mil linhas; `AnimationMixer` sozinho 3,1 mil |
| Luz 2D (F4.13) | XL | XL dividida em 5 | ≈2,2 mil linhas em 7 lugares |
| Tilemap (3.8 → F5.13) | 4 itens L | fatia L + várias L/XL | runtime 12,8 mil + editor 14,8 mil linhas |
| Editor (mínimo + completo) | 10–14 sem | **≈ 29–47 sem** (8–15 só o mínimo) | viewport 7,7 mil + inspetor 13,1 mil + tiles 16,9 mil + animação 16,8 mil linhas |
| Áudio (Onda 6) | 5–6 sem | **≈ 12–21 sem** | núcleo ≈13 mil linhas; só o Interactive tem 1.052 |
| Texto/localização (Onda 9) | 4–5 sem | **≈ 12–20 sem** | RichText 8,7 mil; servidor de texto 18 mil |
| Navegação (Onda 8, sem o AStarGrid) | 4–5 sem | **≈ 13–21 sem** | ≈9 mil linhas + Clipper2 + RVO2 |

**Nota de consistência (importante).** As estimativas por fase/onda da primeira versão do plano e as que os revisores sugeriram para "a onda inteira" **não somavam** com o tamanho das etapas individuais (ex.: a Onda 1 de física tem 5 etapas L/XL, que já dão mais de 25 semanas, e não 12–16). Refiz tudo com uma régua única (S 0,3–0,6 · M 0,6–1,2 · M–L 1–2,5 · L 2–3 · XL 3,5–5 semanas) e somei etapa por etapa:

| Bloco | Semanas (otimista–pessimista) |
|---|---|
| MVP até o Gate 4 (Fases 0B, 1, 2, 3, 3E, 4) | **≈ 65–125** (1,3 a 2,4 anos) |
| Ondas 1–11 (133 features) | **≈ 142–254** |
| Editor completo + hot reload + distribuição | **≈ 27–47** |
| **Total** | **≈ 234–426** (**4,5 a 8 anos**) |

Não desconta o ganho de produtividade com assistência de IA (não medido). Isso é consequência direta da meta "paridade de comportamento com o Godot". Para reduzir: tratar o Gate 4 como decisão real (continuar, reduzir escopo ou parar); adiar as Ondas 6–11 até haver usuários; usar o recorte v1 do mixer de animação; manter AnimationTree, Skeleton2D, luz com sombras, RichText e navegação com bake no backlog; aceitar paridade "de resultado" onde o custo de paridade "de código" for alto; e medir o ganho real com IA nas primeiras etapas para recalibrar.

---

## 7. Onde o Forge deve ser diferente do Godot (de propósito)

Registrar como "diferença deliberada" em cada spec: smoothing de câmera estável; `Timer` que acumula em vez de perder timeouts (ou flag de paridade); eventos tipados em vez de sinais por string; remoção de entidade herdada **explícita** no JSON (o Godot só registra por ausência); payload em `change_scene`; aritmética de valores em arrays tipados (sem `Variant`); chunks densos no tilemap; partículas com 48 bytes por partícula (o Godot usa 112); RNG com semente nos terrenos (o Godot usa `Math::random`); IDs de UID como string; entidade sem `Transform2D` entre duas com `Transform2D` é **transparente** (no Godot um `Node` puro quebra a cadeia).

---

## 8. O que eu conferi pessoalmente no código (não só nos relatórios)

| Afirmação | Resultado |
|---|---|
| Não existe Box2D no Godot (`modules/` só tem `godot_physics_2d/3d` e `jolt_physics`) | ✅ confirmado |
| `godot_physics_2d` tem 11.478 linhas | ✅ confirmado (`wc -l`) |
| O tilemap está em `modules/tilemap/`, não em `scene/` | ✅ confirmado |
| `VirtualJoystick` existe em `scene/gui/` | ✅ confirmado |
| Não há `joypad_apple`; o Godot usa `drivers/sdl/joypad_sdl.cpp` | ✅ confirmado |
| `MODULATE` só existe em `SHADER_TEXTURE_BLIT`, não em `canvas_item` | ✅ confirmado (`shader_types.cpp:538`) |
| `Camera2D` não tem `priority` | ✅ confirmado (0 ocorrências em `Camera2D.xml`) |
| `process_priority` é por nó, desempate pela ordem da árvore | ✅ confirmado (`node.h:190-196`) |
| `Timer` emite no máximo um `timeout` por quadro | ✅ confirmado (`timer.cpp:60-90`, `if` e não `while`) |
| Driver Metal do Godot tem 14.133 linhas | ✅ confirmado |

Os outros achados têm evidência `arquivo:linha` nos relatórios; onde um revisor marcou [I] (inferência), tratei como hipótese. Limites declarados pelos próprios revisores: não leram em detalhe o parser de `.tscn`, `viewport.cpp`/`window.cpp`, `animation_tree.cpp` e `font.cpp`/`rich_text_label.cpp`; o rótulo de versão "4.3+" de CORE-07 não foi confirmado.

---

## 9. Próximos passos

1. **Fase 0B** passa a incluir a tomada das 15 decisões (ADRs) e os spikes revisados (S3 texto, S5 input ≈1 semana, S6 física contra o Godot, S7 transporte do live edit, S8 schema host).
2. **Antes de qualquer feature**, escrever `Docs/features/<id>.md` conferindo a classe correspondente em `doc/classes/*.xml` **e o código** (regra já salva na memória do projeto).
3. Considerar **compilar o Godot headless** para gerar valores de referência (física, terrenos, animação): é a única forma de ter um oráculo para paridade de comportamento.
