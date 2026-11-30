# Roadmap pós-MVP — uma feature por vez

Derivado de [`GODOT_PARITY.md`](GODOT_PARITY.md) e **revisado contra o código do Godot 4.8-dev** (ver [`REVISAO_GODOT.md`](REVISAO_GODOT.md)). O MVP é o [`PLANO.md`](PLANO.md) até o Gate 4; este documento é a execução **depois dele**: cada linha é uma feature que se especifica, implementa, testa e fecha antes da próxima.

Os IDs entre parênteses (`PHY-14`) apontam para o catálogo. Onde uma linha diz `3.x` ou `1.x`, é uma etapa do `PLANO.md` (já no MVP).

## 1. Princípios

1. **Uma feature por vez (WIP = 1).** Só abre a próxima quando a anterior cumpre a definição de pronto.
2. **Especificar antes de codar, conferindo o Godot.** Cada feature tem `Docs/features/<id>.md`, escrito **depois de ler a classe em `doc/classes/*.xml` e o código em `scene/`, `servers/` ou `modules/`** (citar os caminhos). O catálogo original foi escrito de memória e teve correção ou complemento em 175 dos 308 itens; não confiar nele sem conferir.
3. **Paridade não é cópia.** Copiamos o comportamento que o desenvolvedor espera; onde o ECS ou o Swift permitem algo melhor, fazemos melhor e registramos a diferença (`REVISAO_GODOT.md` §7).
4. **Ordem por dependência e por valor.** Primeiro o que destrava jogos (mover, colidir, animar), depois o que embeleza, depois o nicho.
5. **Toda feature nasce serializável e editável:** componente registrado (com valor padrão, dicas, `usage`), `Codable`, campos no inspetor, comando de edição.
6. **Oráculo.** Quando o comportamento é sutil (física, terrenos, animação, ordem de desenho), os testes de paridade usam valores gerados pelo próprio Godot (etapa 0B.8).
7. **Medir.** Toda feature com custo por quadro ganha benchmark na linha de base.

### Template de especificação (`Docs/features/<id>.md`)

```
# <ID> — <nome>
Classe(s) do Godot: <doc/classes/X.xml> · Código: <caminho:linha> · Versão: 4.8-dev (commit …)
Comportamento esperado (com casos de borda e defaults reais)
Diferenças deliberadas em relação ao Godot (e por quê)
API proposta (Swift) + componente(s) + JSON no .forge.json
Sistema(s) e fase do quadro (fixedUpdate/update) e pontos de flush de Commands
Integração: renderer · editor/inspetor · live edit · importador
Plano de testes: unitário · propriedade/fuzz · oráculo do Godot · golden image · benchmark
Exemplo mínimo (< 30 linhas)
Riscos e perguntas em aberto · Tamanho: S/M/L/XL
```

### Tamanhos (semanas de trabalho focado de uma pessoa, faixa otimista–pessimista)

| Tam. | Semanas |
|---|---|
| S | 0,3–0,6 |
| S–M | 0,4–1,0 |
| M | 0,6–1,2 |
| M–L | 1,0–2,5 |
| L | 2,0–3,0 |
| L–XL | 2,5–4,5 |
| XL | 3,5–5,0 |

Essas faixas **não descontam ganho de produtividade com assistência de IA** (não medido). Os totais abaixo são a **soma** dos tamanhos; as estimativas agregadas por onda que apareciam na primeira versão deste documento e nos relatórios de revisão não somavam com os tamanhos individuais e foram descartadas.

### Definição de pronto por feature
A do `PLANO.md`, mais: spec preenchida e conferida contra o Godot; componente no registro com metadados; exemplo e DocC; teste do caso de borda de cada item da spec; benchmark (se aplicável); item marcado `feito` aqui e no catálogo.

## 2. O que saiu deste roadmap e já está no MVP (`PLANO.md`)

| Antes | Agora | Motivo |
|---|---|---|
| F1.01 Passo fixo, F1.03 prioridade, F1.05 hooks de ciclo de vida, F1.06 recursos de mundo | 3.1, 3.3 | 1.5, 1.8, 3.1 e 3.3 já precisavam deles |
| F5.04 Canal de eventos | 3.3 | usado por Timer, Area, picking, SpriteFrames, AnimationPlayer |
| F5.16 `forge.project.json` | 3.3 | usado por camadas de física, ticks, stretch, input |
| F5.08 Protocolo de importadores, RES-05 | 3.4b | necessário ao Aseprite, `forge atlas`, áudio |
| RES-04 UID de assets | Fase 1 (ADR + 1.3b) | mudar depois exige migrar todas as cenas |
| F5.14 Herança de cena, F5.05 clone (máquina de instanciar) | 1.5, 1.8 | mesmo mecanismo dos overrides |
| F5.15 (driver determinístico) | 0B.4 (`Simulation.step`); CLI em F5.19 | todos os testes precisam |
| SceneManager mínimo | 3.7 | a demo troca de tela |
| F7.08 núcleo (escala Retina, resize, safe area, orientação) | 3.3 | o Godot acopla isso à view |
| Material e chave de pipeline | 3.5 | a chave do batch depende do material |
| Abstração de comandos de desenho, decisão retido × imediato | 3.5 | tilemap, texto, linha, debug usam |
| Triangulação de polígonos | 3.0 | Polygon2D, oclusores, colisão de tilemap |
| Áudio: campo `bus`, polifonia, sessão | 3.12 | mudar depois quebra a API e o formato |

## 3. Ondas


### Onda 1 — Colisão e movimento (≈ 26–43 semanas, 18 features)

Um jogo de plataforma básico: andar, pular, plataformas móveis, one-way, gatilhos. **Física própria**, portando o comportamento do GodotPhysics2D (`modules/godot_physics_2d`, 11,5 mil linhas; `scene/2d/physics`, 6,7 mil) atrás de uma fronteira `PhysicsBackend`. O passo, a broadphase, a narrowphase, os pares e os cinemáticos são o **mesmo código** da Onda 3: por isso o esqueleto do passo (F1.09) nasce aqui.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F1.01 | Time, pausa e `timeScale` (CORE-02, 03, 06) | M | 3.3 | pausa congela os sistemas pausáveis **e a física** (um corpo `always` não é simulado); `timeScale` 0,5 altera `dt`; `ProcessMode` resolvido por herança com cache |
| F1.02 | Interpolação de física (CORE-07, XFM-24) | L | 3.1, 3.3 | `prev`/`curr` do transform **local**, interpolados no snapshot e só então compostos com a hierarquia; reset automático em spawn/reparent/`TopLevel`; modo por entidade; sem tremor com relógio injetável |
| F1.03 | Tags e grupos em ordem de árvore (CORE-11) | S | 3.1 | consulta por tag devolve na ordem da árvore; tags serializam |
| F1.04 | `Timer` (CORE-10) | S | 3.3 | `timeout` por evento; **decisão registrada**: o Godot emite no máximo um por quadro (paridade por padrão, flag para acumular); `ignore_time_scale` |
| F1.05 | Geometria 2D essencial (MTH-09 parcial) | L | 3.0 | união e decomposição convexa de polígonos, offset, ponto em polígono, interseção de segmentos; validado contra implementação de referência (fuzz) |
| F1.06 | Formas e SAT (PHY-11, 12) | XL | 3.0, 0B.8 | círculo, retângulo, cápsula, segmento, convexo, côncavo (segmentos), `WorldBoundary`, `SeparationRay`; **contato (normal, profundidade, supports) e cast** já aqui; casos comparados ao Godot |
| F1.07 | Camadas, máscaras, exceções, materiais e configurações (PHY-13, 18, 19, 27) | S–M | F1.06, 3.3 | 32 bits; **regra de máscara assimétrica** testada; exceções por par; tipos de `PhysicsMaterial`; todas as configurações de `physics_server_2d.cpp:354-368` |
| F1.08 | Broadphase BVH e pares persistentes (PHY-01) | M | F1.06 | criar/desfazer pares com dado persistente; 10 mil colliders em benchmark |
| F1.09 | **Esqueleto do passo de física** (novo) | L | F1.08, 3.3 | ordem fixa (integrate forces → broadphase → setup de constraints com narrowphase → solve → integrate velocities → sono); corpos ativos; interface `Constraint` única para contato/junta/área; velocidade de cinemático = Δposição/dt; fronteira `PhysicsBackend` |
| F1.10 | Consultas espaciais e `RayCast` (PHY-14, 16) | L | F1.06, F1.08 | `intersect_ray/point/shape`, `cast_motion`, `collide_shape`, `get_rest_info`; máscaras, exceções, teto de 32 resultados |
| F1.11 | `StaticBody` e `Area` (PHY-02, 10 parcial) | L | F1.09, canal de eventos | `entered/exited` por forma, área↔área, eventos vindos da **diferença de conjuntos** entre passos, sem duplicar; contatos entregues no início do tick seguinte |
| F1.12 | `body_test_motion` e `moveAndCollide` (PHY-09, 25, 26) | L | F1.10 | recuperação (4 tentativas, fator 0,4), varredura por bisseção (8), rest info, one-way, exclusões, `cancel_sliding`; `KinematicCollision` completa |
| F1.13 | `moveAndSlide` (PHY-06, 07) | XL | F1.12, 0B.8 | modos grounded/floating, snap, rampas, `floor_stop_on_slope`, `floor_block_on_wall`, `max_slides`; **suíte de paridade** gerada do Godot (rampas, quinas, teto) |
| F1.14 | Plataformas móveis e one-way (PHY-08, 12, 20, 30) | M–L | F1.09, F1.12 | acompanha a plataforma; one-way com **direção** e margem; `AnimatableBody` com `sync_to_physics`; máscaras de plataforma |
| F1.15 | Dados de física do TileSet (TIL-04, parte) | M | 3.8 | camadas de física, polígonos por tile, one-way por polígono, material, velocidades constantes |
| F1.16 | Colisores de tilemap (TIL-14, 24) | L–XL | F1.05, F1.11, F1.15 | corpos por quadrante e por chave (camada, velocidade, one-way, margem), **polígonos fundidos e re-decompostos** (sem colisão fantasma nas emendas), bits de flip, mapeamento corpo→célula |
| F1.17 | Picking de objetos (PHY-23) | S–M | F1.10, F1.11, 3.6 | feito no nível do viewport, adiado para o tick de física, ordenado, respeitando a UI |
| F1.18 | Depuração de física e `DebugDraw` (PHY-22, XFM-16) | M | 3.5, 3.6 | formas, contatos e raios visíveis com um toggle |

### Onda 2 — Game feel, animação e câmera (≈ 13–27 semanas, 15 features)

O mesmo jogo, agora com animação e câmera profissionais. A animação do Godot soma deltas sobre o valor de `RESET` (não interpola A↔B) e compartilha a aritmética de valores com o Tween: por isso a álgebra vem primeiro. **Recorte do mixer v1:** trilhas `value` e `method→evento`; soma de deltas com normalização; crossfade no player; sem captura e sem `callback_mode_discrete` configurável; o formato já guarda `transition` por chave, `interpolation`, `loop_wrap` e `update_mode`.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F2.01 | Álgebra de valores, easing, `Math.ease`, `Curve`, `Gradient` (ANI-08, 09, 15, 24, 26) | M–L | 3.0 | `add/sub/scale/zero/interpolate` para todos os tipos; 12 transições × 4 easings com valores de `easing_equations.h`; `duration == 0` devolve o final |
| F2.02 | `SpriteFrames` e `AnimatedSprite` (SPR-02) | M | 3.5, 3.3 | várias animações, fps por animação, duração relativa por quadro, `loop_mode` (none/linear/pingpong), `frame_progress`, `play_backwards` |
| F2.03 | `Tween` e tweeners (ANI-07, 21) | M–L | F2.01, 3.3 | encadear/paralelo/loops (`0` = infinito), resto de `delta` propagado entre passos, `custom_step`, morre com a entidade, `SubtweenTweener`; escreve direto (não briga com o mixer) |
| F2.04 | Importador Aseprite (ANI-14) | M | F2.02, 3.4b | `.aseprite` → atlas + `SpriteFrames`; tags com direção mapeadas para `loop_mode` |
| F2.05 | `AnimationClip`, trilha de valor e mixer v1 (ANI-01, 02, 05, 23) | XL | F2.01, 1.3, 3.3 | anima qualquer campo por `FieldPath`; RESET; soma de deltas com peso normalizado; `nearest/linear/cubic/angulares`; easing por chave; campos não interpoláveis viram discretos; `AnimatedSprite.frame` animável |
| F2.06 | `AnimationPlayer` e `AnimationLibrary` (ANI-04, 20) | M–L | F2.05 | `play/queue/seek/advance`, crossfade com tempos por par, `animation_set_next`, sinais `started/finished/changed`, `speed_scale`, modo manual |
| F2.07 | Trilhas de método→evento e Bézier (ANI-03, 12) | M | F2.06, canal de eventos | regras de disparo de chave (flags de loop, seek); Bézier é um float por trilha |
| F2.08 | `Curve2D` e `PathFollow` (ANI-09, 10, 27) | M | F2.01, 3.1 | `progress_ratio`, `rotates`, `loop`, offsets, `cubic_interp`, `tessellate_even_length` |
| F2.09 | Câmera: limites, suavização, arrasto, tremor (CAM-02…05, 07) | M–L | 3.6, F1.02 | dois caminhos de limite (`limit_smoothed`); suavização **estável** por padrão e a fórmula do Godot atrás de flag; tremor determinístico por semente |
| F2.10 | Prioridade e transição de câmeras (extensão do Forge) | S–M | F2.09 | o Godot não tem `Camera2D.priority`; registrado como extensão |
| F2.11 | `InputBuffer` e `CoyoteTimer` (INP-12) | S | 3.11a, F1.04 | pulo registrado N ms antes de pousar e N ms depois de sair da borda; usa o contrato de tempo do input |
| F2.12 | `Parallax` e repeat no renderer (SPR-09, XFM-23) | M | F2.09 | `scroll_scale`, `repeat_size/times`, `autoscroll`, limites; atualiza depois da câmera |
| F2.13 | `Line` (SPR-07) | M–L | 3.5, F1.05 | largura variável, gradiente, juntas e pontas, `sharp_limit`; não entra em batch (custo documentado) |
| F2.14 | Y-sort por subárvore e pixel snap (XFM-04, 17) | M | 3.5 | só ordena itens do mesmo `z`; Y relativo ao dono do sort; snap aplicado por nível da hierarquia |
| F2.15 | `AmbientTint` e notificador de tela (XFM-12, 15) | S–M | 3.6, F1.01 | um `AmbientTint` por camada; `screen_entered/exited` como efeito do culling; enabler liga/desliga processamento |

### Onda 3 — Física dinâmica (≈ 12–20 semanas, 11 features)

Corpos rígidos, juntas e áreas com gravidade. Depende do esqueleto do passo (F1.09). As regras que divergem do Box2D e que a paridade exige: damping `1 − dt·d` com piso em 0, atrito `abs(min)` com `rough` negativo, quique **somado** com `absorbent` negativo, 16 iterações, `contact_bias` 0,8, reciclagem de contatos.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F3.01 | `Area`: gravidade e damping por área (PHY-10 completo) | M | F1.11 | **três** overrides independentes (gravidade, damping linear, damping angular), 5 modos, prioridade, gravidade pontual |
| F3.02 | Integrador de corpo rígido (PHY-03, 31, 32) | L | F3.01, F1.09 | massa, inércia, damping, gravidade, `custom_integrator`, `RIGID_LINEAR`, `lock_rotation` |
| F3.03 | Solver de contato, atrito e quique (PHY-18) | XL | F3.02 | interface `Constraint` compartilhada; pilha de caixas estável por 60 s; regras de combinação de material do Godot |
| F3.04 | Forças, impulsos e `integrate_forces` (PHY-04) | M | F3.02 | `apply_*`, forças constantes, estado direto do corpo |
| F3.05 | Relatório de contatos e sinais do `RigidBody` (PHY-05) | M | F3.03 | só com `contact_monitor` e `max_contacts_reported > 0`; por forma |
| F3.06 | `freeze` (static/kinematic) | S | F3.02 | transições sem perder velocidade |
| F3.07 | Sono e ilhas (PHY-35) | M | F3.03 | `time_before_sleep`, limiares, ilha dorme e acorda junta |
| F3.08 | CCD por cast de raio/forma (PHY-21) | M | F3.03 | só `RigidBody`; sem tunelamento a alta velocidade |
| F3.09 | Juntas (PHY-17) | L | F3.03 | pino, ranhura, mola; ponte e pêndulo estáveis; `disable_collision` |
| F3.10 | `ShapeCast` (PHY-15) | M | F1.10 | resultados múltiplos, frações seguras e inseguras |
| F3.11 | `collision_priority`, `disable_mode` (PHY-28, 29) | S–M | F1.07, F3.02 | peso na recuperação; remover/tornar estático/manter ativo |

### Onda 4 — Efeitos visuais (≈ 16–29 semanas, 19 features)

Partículas **na CPU primeiro** (SoA, SIMD, PRNG com semente), com o buffer de instâncias já como `MTLBuffer` para migrar a Metal compute (turbulência, SDF, trails). Luz 2D **não depende de SubViewport** no Godot: é um laço por fragmento com até 16 luzes por item e sombra em mapa polar.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F4.01 | Partículas: núcleo (PTC-01, 09, 14) | L | 3.5, F2.01 | emissão, vida, `one_shot`, `restart`, `explosiveness`, `local_coords`, `preprocess`, semente; 100 mil partículas; mesma semente → mesma sequência |
| F4.02 | Partículas: `fixed_fps`, `interpolate`, `draw_order` (PTC-01) | M | F4.01 | ordenação por vida ou ring buffer; interpolação com o resto do passo |
| F4.03 | Partículas: formas de emissão e curvas (PTC-02, 03, 04) | M–L | F4.01, F2.01 | ponto/círculo/retângulo/anel/pontos; aceleração, amortecimento, escala/cor/alfa ao longo da vida; **um só** `ParticleParams` |
| F4.04 | Partículas: sprite sheet e blend (PTC-05, 10) | S–M | 3.5, F4.01 | animação por quadros por partícula; blend por material |
| F4.05 | Partículas: sub-emissores (PTC-08) | M | F4.03 | `CONSTANT`, `AT_START`, `AT_END` (sem `AT_COLLISION`) |
| F4.06 | Partículas: presets (PTC-12) | S | F4.03, F4.04 | fogo, fumaça, faíscas, explosão |
| F4.07 | Parâmetros de material, includes, globais e por instância (SHD-02, 04, 10) | M–L | 3.10 | uniformes tipados por anotação; `#include`; uniforme global; por instância sem quebrar batch |
| F4.08 | Erros de shader e recarga (SHD-07, 11) | S | 3.10 | erro com linha na tela; recompila ao salvar; o material cai no shader padrão |
| F4.09 | `BackBufferCopy` e textura da tela (CAM-14, SHD-03) | M | 3.5 | **uma** cópia por canvas, cacheada, que encerra o draw list |
| F4.10 | `RenderTarget` e `ViewportTexture` (CAM-10) | M | 3.2, 3.6 | minimapa; textura como asset |
| F4.11 | `RenderTarget`: `update_mode`, ordem e mundo próprio (CAM-10) | M | F4.10 | `WHEN_VISIBLE` com 1 quadro de atraso; ordenação reversa de dependências; `canvas_cull_mask` |
| F4.12 | Cadeia de pós-processamento (extensão do Forge, SHD-06) | M | F4.09, F4.10 | vinheta/CRT como passes encadeados; marcado como extensão |
| F4.13 | `RenderGroup` e `clip_children` (XFM-09, 11, 21) | M | F4.09 | cópia de retângulo do framebuffer; modos `ONLY`/`AND_DRAW` |
| F4.14 | `ForgeEffects` (SHD-08) | M | F4.07 | contorno, flash, dissolução, onda, paleta, cinza, pixelização, blur, vinheta, CRT |
| F4.15 | Imagem em runtime, `BitMap`, `DrawableTexture` (SPR-15, 16, 17, 19) | M | 3.4a | `get/set_pixel`, blit, gradiente e ruído; bitmap→polígono |
| F4.16 | Luz 2D (a): pontual sem sombra, máscaras e ambiente (LIT-01, 07, 08) | L | F2.15, 3.5 | laço por fragmento, 16 luzes/item, 256/render, sem `texture` não renderiza; `light_mask`, faixas de z e camada |
| F4.17 | Luz 2D (b): oclusores e sombra (LIT-03) | L | F4.16, F1.05 | mapa polar 2048×512 em 4 quadrantes; PCF5/PCF13; `cull_mode` no polígono |
| F4.18 | Luz 2D (c): normal e specular (LIT-04) | M | F4.16 | `CanvasTexture`; Blinn |
| F4.19 | Luz 2D (d): direcional e modos (LIT-02, 05) | M | F4.16 | direção pela rotação do nó; até 8 direcionais; `unshaded`, `light_only` |

### Onda 5 — Mundo e conteúdo (≈ 18–36 semanas, 19 features)

Cenas, assets, save, tilemap completo e importadores. O tilemap é um núcleo acoplado (`TileSet`: camadas × fontes × dados × terrenos); a ordem é modelo do TileSet → (animação | terrenos | padrões) → importadores. O solver de terrenos do Godot é guloso e dependente de ordem, sem oráculo externo.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F5.01 | `SceneManager` completo (SCN-06, 13, 14) | M | 3.7 | payload, troca pendente, cancelamento, persistentes (extensão: o Godot não tem payload) |
| F5.02 | Carga assíncrona com progresso (SCN-12) | M–L | 3.4a | dependências em paralelo, progresso monotônico, cancelamento |
| F5.03 | Transições de cena (SCN-15) | S | F5.01, F2.03 | fade e wipe |
| F5.04 | Clonar e consultar por nome/caminho (SCN-08, 11) | M | 1.5, 1.8 | `clone(subtree:)` com IDs novos (mesma máquina de instanciar) |
| F5.05 | `DataAsset` (RES-03) | M–L | 1.3 | itens/inimigos em recursos; referência por UID |
| F5.06 | Verificador de dependências e mover/renomear (RES-07) | M–L | 3.4b | assets ausentes listados; mover sem quebrar via UID |
| F5.07 | `SaveStore`, configurações e escrita atômica (DAT-02, 04, RES-21) | M | 1.7 | save versionado com migração; grava em arquivo temporário e renomeia |
| F5.08 | `TileSet` completo (TIL-02, 04, 06, 21) | L | 3.8 | camadas de navegação/oclusão/dados customizados; alternativos; tiles multi-célula |
| F5.09 | Animação de tile no GPU (TIL-05) | M | F5.08 | sem rebuild; início aleatório por hash |
| F5.10 | Terrenos / autotile (TIL-07, 10, 27, 28) | L | F5.08, 0B.8 | solver guloso com a **mesma ordem** do Godot; RNG com semente; comparado ao Godot em cenários pequenos |
| F5.11 | Padrões hex-aware (TIL-11) | S–M | F5.08 | `map_pattern` correto em hexagonal/isométrico |
| F5.12 | Override por célula / atualização em runtime (TIL-12) | M | F5.08 | tabela de override consultada no desenho e na física (não copia o `TileData`) |
| F5.13 | Y-sort de tiles (TIL-13, XFM-04) | M | F2.14, 3.8 | quadrante por linha Y; intercala com sprites |
| F5.14 | Importador Tiled (TIL-18) | L–XL | F5.08, 3.4b | `.tmx/.tmj`, flips, animação, camadas de objetos, tilesets externos, mapas infinitos; relatório |
| F5.15 | Importador LDtk (TIL-18) | L | F5.08, 3.4b | `.ldtk` com relatório |
| F5.16 | Tiles como cenas (TIL-02) | M–L | F5.08, 1.5 | id da cena = alternativo; ciclo de vida por célula suja |
| F5.17 | Proxies de tile (TIL-25) | S–M | F5.08 | redirecionar ids antigos ao reorganizar atlas |
| F5.18 | `AStar` e `AStarGrid` (NAV-01) | M | 3.0 | 4 heurísticas, 4 modos de diagonal, formas de célula, pesos, regiões; **independe de tilemap** |
| F5.19 | CLI `forge run --headless` e captura de tela (CORE-16, DBG-08) | S–M | 3.3 | usa o `Simulation.step` (0B.4); PNG do quadro N |

### Onda 6 — Áudio completo (≈ 12–21 semanas, 12 features)

O áudio básico (3.12) já tem `bus`, polifonia e sessão. Decisão de arquitetura (S9): `AVAudioPlayerNode` por voz × `AVAudioSourceNode` com mixer próprio. Apenas ≈ 6 dos 17 efeitos do Godot existem como `AVAudioUnit`; o resto é DSP próprio (≈ 4,6 mil linhas no Godot).

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F6.01 | Mixer com buses completo (AUD-06, 16, 18) | L | 3.12 | solo que **propaga pelos sends**, pico via tap, bypass, layout como asset, desligar bus silencioso |
| F6.02 | Crossfade simples e fade-out curto (AUD-10, 17) | S–M | F6.01 | troca de música sem corte; 64 frames de rampa ao parar |
| F6.03 | Áudio posicional e ouvinte (AUD-02, 03) | M | F6.01, F2.09, F1.11 | `pow(1−d/max, attenuation)`; pan pela **largura da tela**; ouvinte padrão = centro do viewport; `area_mask` → bus da área |
| F6.04 | Importação de áudio (AUD-08, 15) | M | 3.4b | trim, normalizar, loop, `bpm`, `beat_count`, `bar_beats` |
| F6.05 | Randomizer, playlist e sincronizado (AUD-05) | M | F6.01 | variação de pitch/volume evitando repetir |
| F6.06 | Música interativa (AUD-05, 10) | L | F6.04, F6.05 | transições por par de clipes sincronizadas ao beat/compasso |
| F6.07 | Efeitos com `AVAudioUnit` (AUD-07 parcial) | M | F6.01 | reverb, delay, distorção, EQ, pitch shift |
| F6.08 | Efeitos com DSP próprio (AUD-07, 14) | XL | F6.07 | chorus, phaser, compressor, `HardLimiter`, stereo enhance, panner (P2) |
| F6.09 | Gerador procedural (AUD-05) | S–M | F6.01, S9 | PCM empurrado em ring buffer sem alocar na thread de áudio |
| F6.10 | Trilha de áudio de animação (ANI-03) | M | F2.06, F6.01 | áudio com offsets por chave; para ao fazer seek |
| F6.11 | Microfone, `Capture`, `Record`, espectro (AUD-05, 14) | M | F6.01 | permissão de microfone; taps (P3) |
| F6.12 | Dispositivos de áudio e latência (AUD-16, 19) | S–M | F6.01 | listar/trocar saída; `output_latency` |

### Onda 7 — Input, plataforma e UI (≈ 11–21 semanas, 12 features)

O núcleo de janela, escala, ciclo de vida e input já está na Fase 3. Aqui ficam os refinamentos. O Godot não tem tvOS nem Game Mode: esses itens são extensão do Forge.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F7.01 | Modos do mouse, `warp` e cursores por forma (INP-05) | M–L | 3.3 | 5 modos (incl. `CONFINED_HIDDEN`); captura solta ao perder foco |
| F7.02 | Botões e joystick virtuais (INP-07, 26) | M | 3.13, 3.11a | `passby_press`, `visibility_mode`, modos fixed/dynamic/following; overlay SwiftUI |
| F7.03 | Haptics (CoreHaptics) e luz do controle (INP-09, PLT-04) | M–L | 3.11b | padrões, recuperação do engine após o background |
| F7.04 | Sensores do dispositivo (INP-10) | S–M | 3.3 | gira pelo `interfaceOrientation` |
| F7.05 | Menu, atalhos macOS e `command_or_control_autoremap` (INP-14, 25) | S–M | 3.13 | `Commands` do SwiftUI ligados a ações |
| F7.06 | Trackpad, caneta, teclado virtual, layouts (INP-11, 20, 21, 23, 24) | L | 3.11a | `magnify/pan`, pressão/inclinação, `key_label`/`location`, altura do teclado virtual |
| F7.07 | Sensores e touchpad do controle (INP-22) | M | 3.11b | calibração de giroscópio (P2) |
| F7.08 | Fullscreen (2 modos no macOS), telas e janelas (CAM-11, PLT-19, 21) | M–L | 3.3 | Space nativo × exclusivo; mudança de DPI ao trocar de tela; manter tela ligada |
| F7.09 | Tema escuro, reduzir movimento, acessibilidade (PLT-16, 20) | M | 3.13 | responde às preferências do sistema |
| F7.10 | Auxiliares de UI (UIX-07, 08, 09, 12) | M | 3.13, F5.02 | HUD ancorado ao mundo, menu de pausa, diálogo, loading |
| F7.11 | tvOS: Siri Remote e foco (INP-15, PLT-14) | L | 3.13, SDK tvOS no CI | **não é paridade**; só depois de ter SDK e CI |
| F7.12 | Game Mode, Metal HUD, Info.plist, privacidade (PLT-10, 11, 17, 18) | S–M | 8.1 | templates com os ajustes (extensão) |

### Onda 8 — Navegação (≈ 13–21 semanas, 7 features)

`AStarGrid` já saiu para a Onda 5. O restante é o servidor de navegação (137 métodos no Godot), que é a base de regiões, agentes e links, não um extra.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F8.01 | Servidor de navegação: mapa, sincronização, iteração imutável (NAV-06) | L | F1.05 | mudanças só valem no passo seguinte; dupla iteração |
| F8.02 | Regiões e polígono de navegação, merge de arestas (NAV-02) | L–XL | F8.01 | regiões desenhadas/importadas se unem por aresta dentro de `edge_connection_margin` |
| F8.03 | Consulta de caminho: A* sobre polígonos e funnel (NAV-07) | L | F8.02 | `CORRIDORFUNNEL`, `EDGECENTERED`; parâmetros de consulta |
| F8.04 | Bake automático (NAV-08) | XL | F8.02, F5.08 | Clipper2/polypartition (ou equivalentes) a partir de tilemap/colisão (P3) |
| F8.05 | `NavAgent`: seguimento de caminho (NAV-03) | M | F8.03, F1.13 | `target_reached`, `waypoint_reached`, `path_changed` |
| F8.06 | Avoidance RVO (NAV-03) | L | F8.05 | camadas/máscara de avoidance, `time_horizon_agents/obstacles`, `velocity_computed` |
| F8.07 | Links e obstáculos (NAV-04) | M | F8.06 | obstáculo circular e poligonal; `carve` exige novo bake |

### Onda 9 — Texto e localização (≈ 12–20 semanas, 11 features)

O Godot renderiza texto com HarfBuzz + ICU + FreeType (Core Text só enumera fontes), e `rich_text_label.cpp` tem 8,7 mil linhas. O Forge usa Core Text + atlas próprio.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F9.01 | Máquina de escrever e propriedades de `Label` (TXT-01, 03) | S–M | 3.9 | `visible_characters` conforme `visible_characters_behavior` |
| F9.02 | Fontes bitmap: BMFont e ImageFont (TXT-04, 15) | M | 3.4b | `.fnt` e grade de imagem |
| F9.03 | Fontes MSDF (TXT-04) | L | 3.9 | contorno de glifo via `CGPath` + gerador MSDF; nítido em qualquer zoom |
| F9.04 | Texto complexo: bidi, quebra, justificação, emoji (TXT-05, 13) | M–L | 3.9 | árabe/hebraico/emoji corretos |
| F9.05 | `TextLine`/`TextParagraph`, cache LRU, medição (TXT-09, 10, 14) | M | 3.9 | `draw_string` sem reprocessar todo quadro |
| F9.06 | `RichText` (TXT-06) | XL | F9.05 | BBCode (~30 tags), efeitos (`wave`, `shake`, `pulse`…), tabelas, links |
| F9.07 | String Catalogs, extração de strings da cena, troca em runtime, plural (I18N-01, 02, 07, 08) | L | 1.3 | o Xcode **não** extrai strings de `.forge.json`: extrator e camada de lookup próprios |
| F9.08 | Fallback de fonte por idioma e RTL (I18N-04) | M | F9.04 | cascata do Core Text |
| F9.09 | Remapeamento de assets por idioma (I18N-03) | S–M | F9.07, F5.05, F6.04 | textura e áudio por idioma; recarga ao trocar |
| F9.10 | Pseudo-localização (I18N-06) | S | F9.07 | ferramenta de QA |
| F9.11 | Texto por código (TXT-07) | S | 3.9, F1.18 | `DebugDraw.text` |

### Onda 10 — Utilidades (≈ 3–5 semanas, 5 features)

Itens pequenos e independentes.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F10.01 | `Random` reprodutível (MTH-07) | S | 3.0 | mesma semente → mesma sequência em todas as plataformas |
| F10.02 | Geometria 2D restante (MTH-09) | M | F1.05 | offset de polilinha, Bresenham, empacotamento de atlas, ponto mais próximo |
| F10.03 | `Noise` (MTH-08) | M | F10.01 | Perlin/Simplex/Cellular, fractal |
| F10.04 | Vídeo (RES-11) | M | 3.4a | H.264/HEVC como textura |
| F10.05 | Compressão de textura (RES-10) | M | F5.06 | ASTC e mipmaps no importador |

### Onda 11 — Serviços Apple (≈ 6–10 semanas, 4 features)

Independentes do resto e grandes por natureza; não existem no Godot nativo.

| # | Feature (catálogo) | Tam. | Depende | Saída verificável |
|---|---|---|---|---|
| F11.01 | StoreKit 2 (PLT-05) | L | F5.07 | compra, restauração, recibo |
| F11.02 | GameKit: conquistas, placares, jogos salvos, multiplayer (PLT-06) | L | F5.07 | Game Center |
| F11.03 | iCloud: KVS e CloudKit (DAT-05, PLT-07) | L | F5.07 | save na nuvem com resolução de conflito |
| F11.04 | Keychain e CryptoKit (DAT-06) | S–M | F5.07 | save criptografado |

## 4. Trilha do editor (paralela)

O editor mínimo (Fase 3E) acontece logo após o Gate 3. A partir daí, **toda feature** das ondas inclui, na definição de pronto: campos no inspetor (gerados do registro), gizmo (se houver), suporte a live edit (comando aplicável ao `World` em execução) e `export-schema` atualizado. As ferramentas específicas são etapas do editor (Fase 6 do `PLANO.md`), não das ondas:

| Ferramenta | Catálogo | Depende de |
|---|---|---|
| Editor de mapa de tiles | TIL-19, EDT-16 | F5.08, F5.10 |
| Editor de TileSet | EDT-39 | F5.08 |
| Editor de animação | ANI-13, EDT-14 | F2.06 |
| Editor de `SpriteFrames` | EDT-15 | F2.02 |
| Editor de partículas (prévia) | PTC (editor) | F4.01 |
| Editor de curvas e gradientes | ANI-09 | F2.01 |
| Editores de polígono e colisão | EDT-04 | F1.06 |
| Navegador de assets, mover/renomear | EDT-10 | F5.06 |
| Depurador: árvore/inspetor remoto | EDT-08 | Fase 7 |

## 5. Backlog sem data

`SPR-06` (9-slice), `SPR-08` (Polygon2D), `SPR-11/12/13` (malhas, esqueleto 2D), `SPR-14` (glow), `LIT-06` (SDF 2D) e colisão de partículas por SDF (PTC-07), `PTC-06` (turbulência), `PTC-13` (trails), `PTC-18/19`, `ANI-06` (AnimationTree, ≈ 8,5 mil linhas), `ANI-11`, captura/auto-capture, `Makima` e markers (ANI-16/17/19), `XFM-07` (máscaras de visibilidade), `XFM-14` (RemoteTransform), `CAM-12/13`, `INP-13` (gravar/reproduzir), `INP-19` (MIDI), `DBG-05/09`, `EDT-17/22/23`, `PLT-08/09/12/13`, `AUD-11`, `TIL-16` (oclusão por tile), `TIL-15` (navegação por tile), `I18N-06` quando não houver QA, cenas herdadas aninhadas além do que a 1.5 cobrir.

## 6. Resumo

| Onda | Tema | Features | Semanas (otimista–pessimista) |
|---|---|---|---|
| 1 | Colisão e movimento | 18 | 26–43 |
| 2 | Game feel, animação e câmera | 15 | 13–27 |
| 3 | Física dinâmica | 11 | 12–20 |
| 4 | Efeitos visuais | 19 | 16–29 |
| 5 | Mundo e conteúdo | 19 | 18–36 |
| 6 | Áudio completo | 12 | 12–21 |
| 7 | Input, plataforma e UI | 12 | 11–21 |
| 8 | Navegação | 7 | 13–21 |
| 9 | Texto e localização | 11 | 12–20 |
| 10 | Utilidades | 5 | 3–5 |
| 11 | Serviços Apple | 4 | 6–10 |
| **Total** | | **133** | **142–254** |

Somando o MVP (≈ 65–125 semanas, `PLANO.md`) e o editor completo, hot reload e distribuição (≈ 27–47): **≈ 234–426 semanas, ou 4,5 a 8 anos** de trabalho focado de uma pessoa, sem descontar ganho de produtividade com IA. É o custo honesto de "paridade de comportamento com o Godot 2D". Formas de reduzir, em ordem de impacto: (1) tratar o Gate 4 como decisão real; (2) adiar as Ondas 6–11 até haver usuários; (3) usar o recorte v1 do mixer de animação; (4) manter no backlog AnimationTree, Skeleton2D, luz com sombras, RichText e navegação com bake; (5) aceitar paridade "de resultado" (não de código) onde o custo for alto.

## 7. Como seguir uma feature

1. Escolher a próxima da lista (nunca pular a ordem sem registrar a razão).
2. Ler a classe no `doc/classes` **e o código** do Godot; escrever `Docs/features/<id>.md`.
3. Escrever os testes do comportamento (primeiro os casos de borda; usar o oráculo quando houver).
4. Implementar componente + sistema; registrar no registro de componentes.
5. Integrar renderer/editor/live edit (conforme o caso).
6. Benchmark, exemplo, DocC.
7. Marcar `feito` aqui e no catálogo; atualizar o registro de decisões.
