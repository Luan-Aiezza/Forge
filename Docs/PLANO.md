# Forge — Plano de implementação

Framework de jogos 2D em Swift sobre Metal, com formato de cena aberto, importador/exportador `.sks` e editor visual. Nome provisório.

**Objetivo estratégico:** atrair desenvolvedores de jogos para o ecossistema Apple, concorrendo com o Godot em Swift-nativo, SwiftPM e integração com a plataforma (Metal, GameController, visionOS, SwiftUI).

> **Revisão de 2026-10-05.** Este plano foi revisado contra o código do Godot 4.8-dev (`/Users/luan/Documents/GitHub/godot`). As mudanças, as evidências e as 15 decisões antecipadas estão em [`REVISAO_GODOT.md`](REVISAO_GODOT.md); os relatórios completos, em [`revisao-godot/`](revisao-godot/).

## Decisões de base

- Núcleo em Swift sobre Metal; o Metal fica atrás de uma API amigável, com acesso a `MTLDevice`/shaders para usuários avançados.
- **Escopo:** o básico de um jogo 2D (movimentação, câmera, sprites, tilemap, input, áudio, cenas, animação, física), com **paridade de comportamento com o Godot 2D** onde o desenvolvedor espera. Fora do escopo: 3D, rede, exportação para consoles.
- **O Godot é a fonte da verdade.** Antes de especificar ou implementar qualquer feature, conferir a classe em `doc/classes/*.xml` **e** o código (`scene/`, `servers/`, `modules/`), e registrar o caminho na spec `Docs/features/<id>.md`.
- **Só ECS na API pública (por ora).** Sem camada de "nós". Hierarquia pai/filho é o componente `Parent` + `ChildOrder`. Reavaliar depois do Gate 4.
- **UI com SwiftUI por cima do jogo.** Sem sistema `Control` próprio.
- **Física própria**, portando o comportamento do GodotPhysics2D, atrás de uma fronteira `PhysicsBackend`. O Godot não usa Box2D; a paridade só é verificável contra o código dele.
- Começar pelo 2D. ECS próprio (`Docs/ECS.md`), Swift 6 estrito.
- Formato de cena em texto (JSON) com bom diff no git; **o documento do editor é o `SceneFile`**, editado por **comandos inversíveis**; o `World` é projeção.
- Editor como app macOS em SwiftUI, separado do Xcode. Sem IDE própria. Código continua no Xcode.
- SpriteKit e ARKit apenas como interoperabilidade.

## Estrutura do pacote

```
Forge/
├─ Package.swift
├─ Sources/
│  ├─ ForgeCore/      ECS (World, Component, Commands, System), ForgeMath, tempo, eventos (sem Metal)
│  ├─ ForgeScene/     SceneFile, registro de componentes, validação, migração, comandos de edição
│  ├─ ForgePhysics/   (futuro) mundo de física, SAT, constraints, CharacterBody (sem Metal)
│  ├─ ForgeSKS/       import/export .sks
│  ├─ ForgeRender/    Metal: DrawCommand, batch, câmera, tilemap, partículas
│  ├─ ForgeInput/     eventos, ações, GameController
│  ├─ ForgeAudio/     AVAudioEngine
│  ├─ Forge/          fachada: `import Forge` reexporta tudo
│  ├─ forge-cli/      converter, validar, formatar, exportar schema, empacotar
│  └─ SKSProbe/ MetalSpike/ ECSSpike/   spikes da Fase 0 (descartáveis)
├─ Tests/  Fixtures/  Docs/  Examples/  Editor/
```

Regra de dependência: `ForgeCore`, `ForgeScene` e `ForgePhysics` **não importam Metal**, para serem testáveis em CI sem GPU.

## Como ler as fases

Cada fase é dividida em **etapas** (de 1 a 5 dias, salvo onde marcado L/XL), numeradas `fase.etapa`. Cada etapa tem uma **saída verificável**, e uma fase só termina quando passa no **gate**. Tamanhos: S ≤ 3 dias · M ≤ 1 semana · L 2–3 semanas · XL > 3 semanas. As estimativas foram refeitas na revisão de 2026-10-05 com base no tamanho do código do Godot; valem para trabalho focado de uma pessoa.

### Definição de pronto (vale para toda etapa)

1. Testes automatizados passam (Swift Testing), incluindo casos de erro e de borda.
2. `swiftlint lint --strict` sem avisos; build em Swift 6 estrito sem warnings.
3. `swift test --sanitize=thread` passa (obrigatório com estado compartilhado).
4. Compila para macOS, iOS e visionOS (e tvOS onde houver SDK).
5. API pública documentada (DocC); decisões não óbvias no "Registro de decisões".
6. Nenhuma regressão nos benchmarks de `Docs/SPIKES.md` (ou o motivo registrado).
7. Docs afetadas atualizadas.
8. **Spec `Docs/features/<id>.md` escrita, conferida contra o Godot (doc + código), com as diferenças deliberadas registradas.**

## Fase 0 — Fundações e spikes

### 0A — Esqueleto e primeiros spikes ✅ concluída

- [x] 0A.1 Pacote SwiftPM (Swift 6 estrito, 4 plataformas declaradas).
- [x] 0A.2 Spike do `.sks` (`SKSProbe`, 9 arquivos reais) + `Docs/SKS_MAPPING.md`.
- [x] 0A.3 Spike do Metal (`MetalSpike`): 10 mil sprites em 0,35 ms de GPU (M4).
- [x] 0A.4 ECS próprio (`Docs/ECS.md`): 18 testes, benchmark, snapshot COW.
- [x] 0A.5 Documentação inicial e CI escrito.
- [x] 0A.6 Catálogo de paridade (`GODOT_PARITY.md`), roadmap pós-MVP e **revisão contra o código do Godot** (`REVISAO_GODOT.md`).

### 0B — Endurecimento e decisões antes da Fase 1 (≈ 10–23 semanas)

Já verificado localmente: SwiftLint sem avisos, testes com Thread Sanitizer, build de iOS e visionOS. **Não verificado:** tvOS (SDK não instalado); o CI nunca rodou no GitHub (repositório sem commits).

- [x] 0B.1 SwiftLint limpo; TSAN passa; builds iOS e visionOS ok.
- [ ] 0B.2 **Repositório:** ~~primeiro commit~~ (feito em 2026-10-16, local, sem remoto), nome definitivo (checar conflito de nome e domínio), licença, `CONTRIBUTING.md`, política de branches; CI rodando no GitHub.
- [x] 0B.3a **Convenções (`Docs/CONVENCOES.md`)** — escritas em 2026-10-16, status *Proposta* (aguardam aprovação no Gate 0): eixo Y para baixo e unidade em **pixels** (paridade com o Godot), ângulos em radianos, **espaço de cor e formato de pixel do alvo** (sRGB vs linear, alpha premultiplicado), tipos de matemática, nomes, erros tipados, `os.Logger`, semver.
- [x] 0B.3b **ADRs das 15 decisões de formato e API** — escritas em 2026-10-16 em `Docs/adr/` (0001–0015), status *Proposta*; seis dependem de spikes antes de virar *Aceita* (ver `adr/README.md`): (lista completa em `REVISAO_GODOT.md` §1): referência de asset `{uid, path}`; UID e inteiros grandes como string; envelope único cena/recurso; sub-recursos embutidos; ID de entidade separado do nome e identidade de filho de prefab; ordem de irmãos; `EntityRef`; modelo de overrides/herança; regras de serialização (omitir defaults, folha inline, número exato, ordem de declaração); requisitos do registro; esquema de componentes do usuário para o editor; modelo de edição por comandos; contrato do quadro. Saída: `Docs/adr/NNNN-*.md`, uma por decisão.
- [ ] 0B.4 **Endurecimento do ECS e contrato do quadro:**
  - teste contra modelo de referência com operações aleatórias (semente fixa); teste de concorrência (snapshot lido em outra thread, com TSAN);
  - limites explícitos (`precondition` em 2³¹ entidades);
  - **"o quadro do Forge"** em `ECS.md`: ordem de fases, pontos de flush de `Commands`, passo fixo com descarte acima do máximo, pausa (inclui desligar a física), ordem `enter`/`ready`, mutação de hierarquia proibida durante a propagação, **relógio injetável** e `World.step(frames:)` determinístico;
  - protótipo da **lista de processamento ordenada por árvore** (`ChildOrder`), com cache sujo.
- [ ] 0B.5 **Infraestrutura de teste de render:** renderização offscreen com comparação por imagem de referência (tolerância), em CI; harness de benchmark com linha de base e aviso de regressão.
- [ ] 0B.6 **Spikes de risco** (resultado em `SPIKES.md`):
  - **S1** sprites com textura, atlas, ordenação por `(camada, z, ordem)` por counting sort, alpha premultiplicado, filtro `nearest`, instância de 128 bytes sem vertex buffer; medir contra o `MetalSpike`.
  - **S2** loop de exibição: `CAMetalLayer` + `CADisplayLink` (iOS) e `NSView.displayLink`/`CVDisplayLink` (macOS); ProMotion (`preferredFrameRateRange` × `preferredFramesPerSecond`); **resize ao vivo sem flicker sob SwiftUI**; latência toque→pixel; triple buffering.
  - **S3** texto: atlas de glifos com Core Text (memória, qualidade, emoji, zoom de câmera, variação entre versões do macOS para golden images).
  - **S4** JSON determinístico: `Float` com menor representação exata, `-0`, inteiros grandes como string, folha inline, ida e volta byte a byte.
  - **S5 (≈ 1 semana)** input: `GameController` (hot-plug, callbacks fora da main), teclado/mouse/toque, **IME**, Cmd+keyUp, foco do SwiftUI × gamepad (**UIX-04**), nas 3 plataformas.
  - **S6** física: comparar o `move_and_slide` próprio (rampas, plataformas móveis, one-way) com o Godot; pilha de caixas. Não basta "compila".
  - **S7** transporte do live edit: socket local (mensagem de operação) × salvar+recarregar, medindo arraste de um sprite.
  - **S8** registro de componentes: macro `@Component` com acessores por campo, `FieldPath`, defaults, subcampos; e `forge export-schema` para o editor conhecer componentes do usuário.
  - **S9** áudio: `AVAudioPlayerNode` por voz × `AVAudioSourceNode` com mixer próprio (Swift 6, thread de tempo real).
- [ ] 0B.7 **Linha de base de hardware:** `MetalSpike` e `ECSSpike` em pelo menos um iPhone/iPad ou Mac mais fraco que o M4.
- [ ] 0B.8 **Oráculo do Godot:** compilar o Godot (headless) e montar um harness que gere valores de referência (física, terrenos, animação, ordem de desenho) para testes de paridade. Decidir se vale o custo.

**Gate 0:** CI verde no GitHub; convenções e as 15 ADRs aprovadas; spikes S1–S9 com decisão registrada. Se S1/S2 mostrarem problema de desempenho ou arquitetura, replanejar a Fase 3.

## Fase 1 — Formato de cena aberto (≈ 12–23 semanas)

Envelope e schema conforme as ADRs. Exemplo ilustrativo (a forma final sai da ADR):

```json
{ "kind": "scene", "version": 1, "name": "Level1",
  "entities": [
    { "id": "player", "components": {
        "transform": { "position": [0, 0] },
        "sprite": { "texture": { "uid": "uid://…", "path": "hero.png" }, "size": [32, 32] } } } ] }
```

- [ ] 1.0 `Docs/FORMATO.md` consolidando as ADRs (envelope, UID, IDs, ordem, defaults, números, sub-recursos).
- [ ] 1.1 **`SceneFile` como documento de edição** (valor com API de mutação, índice por ID, `revision`) e modelos `Codable`.
- [ ] 1.2 **Escritor determinístico (M):** ordem de declaração, omissão de defaults, folha inline, número exato (`Float`), sem `-0`/NaN/Inf, UIDs como string, quebra de linha estável. Teste: ler → gravar → ler dá bytes idênticos; mudança de 1 campo toca 1 linha.
- [ ] 1.3 **Registro de componentes (L):** macro `@Component` que gera nome, campos, tipo, **valor padrão, dicas, `usage`, subcampos, `EntityRef`, marca animável/interpolável/ângulo, gancho `didMutate`, versão e aliases**, `get/set` dinâmico por `FieldPath`; extensível pelo usuário. Desconhecidos **preservados sem perda**.
- [ ] 1.3b **Referência de asset e `AssetResolver`** (sem Metal): `{uid, path}`, raiz do projeto, resolução, modo estrito × tolerante.
- [ ] 1.4 **Validador:** vários erros por arquivo, cada um com caminho **por ID estável** (`player/sprite/texture`), severidade e mensagem; testes de snapshot.
- [ ] 1.5 **Prefabs (L):** modelo único "base + delta" que cobre **overrides, herança de cena e instanciar em runtime**: setar campo, adicionar/remover componente, adicionar/remover entidade (remoção **explícita**), reordenar, tags; ciclo, profundidade, prefab ausente; `MissingEntity`/`MissingPrefab`/`MissingAsset` que preservam os dados; identidade `(instância, id local)`.
- [ ] 1.6 **Hierarquia e ordem:** `parent` + **ordem de irmãos** (ida e volta preserva), `EntityRef` (resolução em 2ª passada), validação (ausente, ciclo), ordem topológica.
- [ ] 1.7 **Migrações:** `v(n) → v(n+1)` com teste real; versão futura gera erro claro; versão por componente.
- [ ] 1.8 **`SceneFile` → `World` incremental** (aplicar comando/diff) e `World` → snapshot de jogo (sem autoria, com as perdas documentadas e testadas). Mapa ID ⇄ `Entity`.
- [ ] 1.9 **Robustez:** limites (tamanho, profundidade, nº de entidades), JSON malformado, fuzzing do parser; nenhuma entrada derruba o processo.
- [ ] 1.10 **Ferramentas:** JSON Schema e **`forge export-schema`** a partir do registro (pré-requisito do editor), `forge validate` (`--format json`), `forge fmt`.
- [ ] 1.11 **Comandos de edição e diff (M–L):** `EditCommand` inversível e serializável, `EditTarget` (aplicável ao `SceneFile` e ao `World`), agrupamento de arraste, `diff(a, b) -> [EditCommand]`, tombstone para desfazer `destroy` sem perder IDs. Base do undo, do live edit e do recarregar após mudança externa.
- [ ] 1.12 **Schemas de dados dos componentes do MVP** (Transform, Sprite, Text, Camera, Tilemap/TileSet, AudioSource, Collider básico), para que o importador (Fase 2) e o renderer (Fase 3) compartilhem o mesmo contrato. Reserva de um bloco `"editor"` para metadados do editor.

**Gate 1:** ida e volta idêntica byte a byte; fuzzing sem crashes; prefab com ciclo, alvo de override ausente e versão futura com erro claro; renomear o nó-base de um prefab não perde os overrides; ordem de irmãos preservada; `export-schema` reproduz o registro.

## Fase 2 — Conversor `.sks` ⇄ Forge (≈ 7–17 semanas)

- [ ] 2.0 **Fixtures redistribuíveis** geradas por código com SpriteKit (tilemap, câmera, áudio, luz, joints, constraints, todas as ações).
- [ ] 2.1 **Leitor próprio do `NSKeyedArchiver`** (sem SpriteKit/AppKit), com UID, detecção de ciclo e tolerância a arquivos corrompidos.
- [ ] 2.2 **Parsers de valores:** `"{x, y}"`, retângulos, cores, normalização para `Float`, `CGPath`.
- [ ] 2.3 **Modelo do relatório de conversão** (convertido/aviso/ignorado/cobertura; texto e JSON).
- [ ] 2.4 **Importador P0:** cena, hierarquia (com ordem), sprite, textura/atlas, label (emite o schema `Text` da 1.12).
- [ ] 2.5 **Importador P1a:** câmera, shape (`CGPath`), corpos de física.
- [ ] 2.6 **Importador P1b:** `SKTileMapNode` + `SKTileSet` sobre o schema `Tilemap/TileSet` da 1.12. `SKTileGroup` (adjacência) só converte células já resolvidas enquanto não houver terrenos.
- [ ] 2.7 **Importador P1c:** emissores e ações. Ações viram **dados descritivos** preservados.
- [ ] 2.8 **Exportador** Forge → `.sks` (subconjunto documentado), com teste que **carrega o resultado com SpriteKit real**.
- [ ] 2.9 **CLI** `forge convert` nos dois sentidos, com `--report` e ida e volta.

**Gate 2:** ≥ 90% dos nós das fixtures convertidos; o que não converte aparece no relatório; o Xcode abre o `.sks` exportado.

## Fase 3 — Renderer 2D e jogo mínimo (≈ 23–38 semanas)

As etapas 3.0 a 3.6 não dependem do conversor e podem correr em paralelo à Fase 2. A ordem abaixo segue as dependências reais encontradas no Godot.

- [ ] 3.0 **`ForgeMath`:** `Vector2`, `Rect`, `Transform2D` (3×2), `Color` (RGB/HSV/hex, sRGB⇄linear), funções (`lerp`, `remap`, `smoothstep`, `wrap`, `angle_difference`…), **triangulação de polígonos (ear clipping)**. Valores de referência.
- [ ] 3.1 **Transform, hierarquia e ordem (L):** `Transform`, `Parent`, `ChildOrder`, `GlobalTransform` com cache sujo (passada por profundidade); **lista de processamento ordenada por árvore**; hooks de ciclo de vida **`enter` (pai primeiro) e `ready` (filhos primeiro, uma vez)**; mutação proibida durante a propagação; prioridade de processamento por entidade; entidade sem `Transform` entre duas com `Transform` é transparente; recursos de mundo.
- [ ] 3.2 **Núcleo do renderer:** device, fila, recursos por quadro (triple buffering), alvo de render (view ou textura offscreen), **formato de pixel/espaço de cor conforme a ADR**.
- [ ] 3.3 **Loop, `ForgeView` e ciclo de vida (L):**
  - passo fixo com descarte acima do máximo, jitter fix, relógio injetável; **`World.step(frames:)` determinístico** (base de todos os testes);
  - `ForgeView` (SwiftUI) sobre `CAMetalLayer`: display link por plataforma, **resize ao vivo**, **escala Retina por janela**, `drawableSize`, safe area, orientação;
  - ciclo de vida (foco, background, memória): parar/retomar display link e áudio, **soltar teclas presas**;
  - `InputSink` (first responder, toque, teclado) e **contrato de tempo do input** (`justPressed` em `update` × `fixedUpdate`);
  - semântica de **pausa** (inclui a física) e `Time`/`timeScale`;
  - **canal de eventos tipado** e **`forge.project.json`** (ticks, camadas, stretch, cena principal).
- [ ] 3.4a **`AssetStore`:** carga, cache **fraco**, liberação, `Bundle`/`Application Support` (= `res://`/`user://`), carga em thread.
- [ ] 3.4b **Pipeline de importação:** arquivo lateral por asset (`.forgeimport`: UID, parâmetros, versão do importador), cache derivado fora do git, invalidação por hash, protocolo de importadores (base do `forge atlas`, Aseprite e Tiled).
- [ ] 3.4c **Atlas:** empacotamento (`forge atlas`), padding de textura, opções de amostragem.
- [ ] 3.5 **Fila de desenho e sprite em batch (L):**
  - `DrawCommand` (Quad, NineSlice, Primitive, Mesh, Transform, ClipIgnore) e `Item`; decisão desenho retido × imediato (base de `DebugDraw`);
  - **chave de ordem `(camada, z, ordem)` por counting sort, sem ordenar por textura**; y-sort por subárvore;
  - batch = corrida de itens consecutivos com o mesmo estado; instância fixa de 128 bytes;
  - **`Material` base, blend mode e chave de pipeline** (parte mínima da antiga 3.10), ubershader/compilação assíncrona;
  - `Visibility`, `Tint` (corte de alfa < 0,007), culling por retângulo, contadores de draw calls/batches; golden images de ordem.
- [ ] 3.6 **Câmera, viewport e camadas:** posição, zoom, rotação; políticas de stretch (`disabled/canvas_items/viewport`, aspecto, escala inteira); conversão tela ⇄ mundo; `RenderLayer` (Z não cruza camadas; desempate determinístico); **picking** (`entities(at:)`) e **linhas de depuração** em espaço de mundo e de tela.
- [ ] 3.7 **Cena de ponta a ponta:** `.forge.json` → `World` → tela, com **`SceneManager` mínimo** (trocar, recarregar) e entidades persistentes.
- [ ] 3.8 **Tilemap, fatia mínima (L):** atlas em grade com padding, forma quadrada (conversão parametrizada p/ iso/hex), API de células com bits de flip, dados customizados (`get_cell_tile_data`), **chunks densos** com sujo-por-chunk e culling, formato JSON. Sem colisão, animação, alternativos, terrenos.
- [ ] 3.9 **Texto (L, cortável do MVP):** atlas de glifos (Core Text), oversampling, alinhamento, quebra, contorno/sombra, cache de layout, medição.
- [ ] 3.10 **Shaders do usuário (L):** prelúdio MSL com built-ins e **ganchos** `vertex/fragment/light`, reflexão de uniformes por anotações, **fallback para o shader padrão em caso de erro**, exemplo de efeito e acesso a `MTLDevice`/encoder.
- [ ] 3.11a **Input: eventos, ações e teclado/mouse/toque:** `InputEvent`, mapa de ações com deadzone, `getVector`, estado por dispositivo, política de polling × UI, `release_pressed_events`, caminho de coordenadas via 3.6.
- [ ] 3.11b **Input: GameController:** hot-plug, deadzones, gatilhos, callbacks fora da main.
- [ ] 3.11c **Input: reconfiguração e persistência de bindings.**
- [ ] 3.12 **Áudio básico (M):** `AudioSource` com **`bus`** (padrão "Master"), Master + buses nomeados (volume, mute, send), `max_polyphony` com política "mata a mais antiga", `playOneShot(bus:)`, loop com pontos, música em stream, pausa junto do jogo, sessão de áudio (interrupção, mudança de rota).
- [ ] 3.13 **SwiftUI sobreposto (L):** HUD/menu com `@Observable` (`@MainActor`), hit-testing do overlay (equivalente ao `mouse_filter`), suspender o polling do teclado com `TextField` em foco, ponte gamepad → foco (conforme spike S5).
- [ ] 3.14 **Desempenho e depuração:** Instruments, benchmarks por cena, perda de device/background, `os.Logger`, overlay de FPS/estatísticas.

API alvo ("hello sprite" em < 15 linhas):

```swift
@main struct MyGame: ForgeApp {
    var scene: some Scene { Scene(file: "Level1") }
    func update(_ world: inout World, dt: Double) { ... }
}
```

**Gate 3:** cena convertida de um `.sks` real roda a 60 fps (120 em ProMotion) com 10 mil sprites; golden images estáveis (inclusive de ordem de desenho); TSAN limpo; "hello sprite" em < 15 linhas; redimensionar a janela e perder foco não quebram o jogo; `World.step` reproduz a mesma sequência em qualquer plataforma.

## Fase 3E — Editor mínimo (≈ 8–15 semanas)

Logo depois do Gate 3 (e em paralelo à Fase 4). Valida o formato e o registro com uso real **antes** de haver dezenas de componentes.

- [ ] E.1 Casca: app baseado em documentos sobre o `SceneFile`; abrir/salvar com diff mínimo.
- [ ] E.2 Viewport Metal (reusa o renderer) com pan/zoom, **picking** e overlay.
- [ ] E.3 Painel de hierarquia (árvore, reparentar, renomear, ordem).
- [ ] E.4 **Inspetor gerado** a partir do esquema do registro (incluindo componentes do usuário via `export-schema`/schema host).
- [ ] E.5 Seleção e transformação (mover/girar/escalar, snap, múltipla seleção) e **desfazer/refazer por `EditCommand`** (histórico por documento, agrupamento de arraste).
- [ ] E.6 Play (lançar o jogo em processo separado) e console de log.
- [ ] E.7 **Protocolo de live edit versionado**: mensagens de operação geradas pelos comandos, aplicadas ao `World` do jogo em execução, com política de estado ("pausar e editar" × "ao vivo"); árvore remota só leitura.

**Gate 3E:** editar posição/sprite no editor reflete no jogo em < 200 ms sem reiniciar; o arquivo salvo mantém o diff mínimo; um componente definido só no app do jogo aparece no inspetor.

## Fase 4 — MVP público e validação (≈ 5–9 semanas)

- [ ] 4.1 **Jogo de demonstração** completo e pequeno usando só o Forge (e o editor mínimo).
- [ ] 4.2 **DocC:** início rápido, referência, guia "SpriteKit → Forge" e guia "Godot → Forge" (inclui as diferenças deliberadas de `REVISAO_GODOT.md` §7).
- [ ] 4.3 **Publicação:** repositório aberto, README com GIFs, CI com selo, política de issues, `CHANGELOG`.
- [ ] 4.4 **Plano de medição definido antes de divulgar.**
- [ ] 4.5 **Divulgação** e coleta de feedback por ~2 semanas.
- [ ] 4.6 **Decisão go/no-go** registrada (continuar, reduzir escopo ou parar), incluindo se a camada de nós volta.

**Gate 4:** critérios de tração definidos *antes* e avaliados *depois*.

## Depois do MVP

Segue [`ROADMAP_POS_MVP.md`](ROADMAP_POS_MVP.md), derivado do catálogo [`GODOT_PARITY.md`](GODOT_PARITY.md) e corrigido pela revisão: **Ondas 1–11** (colisão e movimento; game feel/animação/câmera; física dinâmica; efeitos; mundo e conteúdo; áudio completo; input/plataforma/UI; navegação; texto e localização; utilidades; serviços Apple), uma feature por vez.

### Fase 6 — Editor completo (≈ 21–32 semanas, em paralelo às ondas)

Continua o editor mínimo. Cada feature nova das ondas entrega seus campos no inspetor, gizmo (se houver) e suporte a live edit na sua definição de pronto.

- [ ] 6.7 **Navegador de assets** (importar, atlas, mover/renomear corrigindo referências via UID) — L.
- [ ] 6.8a **Editor de mapa de tiles** (pincel, retângulo, balde, conta-gotas, seleção, padrões) — XL.
- [ ] 6.8b **Editor de TileSet** (atlas, polígonos por tile, dados customizados, terrenos) — XL.
- [ ] 6.9 **Editor de animação** (linha do tempo, trilhas, Bézier, onion skin) — XL.
- [ ] 6.10 **Prefabs no editor** (criar, instanciar, sobrescrever, "aplicar ao prefab", editar prefab atualiza instâncias) — L.
- [ ] 6.11 **Editor de SpriteFrames** — L.
- [ ] 6.12 **Editores de polígono/colisão** — M–L.
- [ ] 6.13 **Editores de curva e gradiente** — M.
- [ ] 6.14 **Configurações do projeto** (input map, camadas nomeadas, `forge.project.json`) — M.
- [ ] 6.15 **Jogo embutido no editor** com edição no jogo em execução — L (opcional).

### Fase 7 — Hot reload, o que sobra do editor mínimo (≈ 3–7 semanas)

- [ ] 7.1 `reload_cached_files`: recarregar textura/atlas alterados no disco no jogo em execução (recarga no lugar, preservando identidade).
- [ ] 7.2 Inspetor remoto editável com histórico de undo próprio (não suja a cena salva).
- [ ] 7.3 Erros de cena na tela do editor, sem derrubar o jogo; fallback de recarga total por `diff`.
- [ ] 7.4 Rodar em dispositivo (iOS/visionOS): servidor de arquivos.

### Fase 8 — Integração com o Xcode e distribuição (≈ 3–7 semanas)

- [ ] 8.1 Templates de projeto (macOS, iOS, visionOS; tvOS quando houver SDK e decisão — **o Godot não tem tvOS, não é paridade**).
- [ ] 8.2 Plugin SwiftPM: empacota assets e gera atlas (reusa o pipeline 3.4b).
- [ ] 8.3 Matriz de plataformas em CI.
- [ ] 8.4 Exemplos de HUD e menus com SwiftUI.
- [ ] 8.5 Processo de release: semver, changelog, depreciação, guia de migração.

### Fase 9 — Contínuo

ARKit/RealityKit, 2.5D, acessibilidade, inspetor de `World` em execução, melhorias guiadas por perfil.

## Estimativa total (revisada)

Soma do tamanho das etapas (S 0,3–0,6 · M 0,6–1,2 · M–L 1–2,5 · L 2–3 · XL 3,5–5 semanas), faixa otimista–pessimista, **trabalho focado de uma pessoa, sem descontar ganho de produtividade com IA (não medido)**.

| Bloco | Semanas |
|---|---|
| Fase 0B | 10–23 |
| Fase 1 | 12–23 |
| Fase 2 | 7–17 |
| Fase 3 | 23–38 |
| Fase 3E (editor mínimo) | 8–15 |
| Fase 4 | 5–9 |
| **MVP até o Gate 4** | **≈ 65–125 (1,3 a 2,4 anos)** |
| Ondas 1–11 (133 features, `ROADMAP_POS_MVP.md`) | ≈ 142–254 |
| Editor completo + hot reload + distribuição | ≈ 27–47 |
| **Total** | **≈ 234–426 (4,5 a 8 anos)** |

> A primeira versão deste plano dizia "≈ 3 a 4 anos" e MVP em "≈ 36–50 semanas". Essas somas vinham de estimativas agregadas por fase que **não batiam com o tamanho das próprias etapas**. A soma acima é a consistente. O número é o custo honesto de "paridade de comportamento com o Godot 2D"; `REVISAO_GODOT.md` §6 lista como reduzi-lo. O **Gate 4 é o ponto real de decisão**.

## Riscos e mitigação

- **Decisões de formato tardias:** tomar as 15 ADRs antes da Fase 1 (0B.3b); editor mínimo logo após o Gate 3 para expô-las cedo.
- **Escopo total:** 4,5 a 8 anos para uma pessoa pelo tamanho das etapas (MVP sozinho: 1,3 a 2,4 anos). Mitigação: Gate 4 como decisão real; adiar Ondas 6–11; recortes v1 (mixer de animação, tilemap, áudio) descritos na revisão; medir o ganho real com IA nas primeiras etapas e recalibrar.
- **Paridade de física:** o `move_and_slide` depende de ≈ 10–13 mil linhas de comportamento. Mitigação: port fiel do GodotPhysics2D, `PhysicsBackend`, oráculo do Godot (0B.8).
- **Cobertura do `.sks`:** relatório explícito + fixtures geradas por código.
- **Concorrência Swift 6 × loop de render:** render em actor/thread dedicada, snapshots imutáveis; `@Observable` com `@MainActor`.
- **Desempenho do ECS:** structs, arrays contíguos, `withUnsafe…BufferPointer` nos loops quentes; lista ordenada por árvore só para sistemas que dependem de ordem.
- **Curva para quem vem do Godot:** sem árvore de nós; guia "Godot → Forge" na Fase 4; medir no Gate 4.
- **Escopo da Fase 3:** maior fase. Golden images e benchmarks desde a 3.5; cortar 3.9 do MVP se atrasar (o 3.12 não se corta: a demo precisa de som e o `bus` precisa nascer no v1).
- **Convenções erradas:** unidade, espaço de cor e coordenadas são caras de mudar; ADR antes de qualquer código de render.
- **tvOS sem SDK no CI e sem referência de paridade:** adiar (Fase 8).
- **Editor e componentes do usuário:** o editor é um app separado; sem `export-schema`/schema host o inspetor não vê os tipos do jogo.
- **Dependência da Apple:** o formato aberto e o editor mantêm valor se a Apple lançar algo parecido.

## Registro de decisões

| Data | Decisão |
|---|---|
| 0A | ECS próprio com conjunto esparso (`Docs/ECS.md`) |
| 0A | Escopo: básico do Godot em 2D; Metal acessível para casos avançados |
| 0A | API pública só com ECS; sem camada de nós por enquanto |
| 0A | UI via SwiftUI sobreposto ao jogo; sem sistema de UI próprio |
| 0A | Plano em etapas numeradas com gates e definição de pronto |
| 0A | Catálogo de paridade é a fonte do backlog pós-MVP; roadmap em ondas, uma feature por vez |
| 2026-10-05 | **O Godot (código 4.8-dev) é a fonte da verdade** para comportamento; conferir doc + código antes de cada feature |
| 2026-10-05 | **Física própria** portando o GodotPhysics2D, atrás de `PhysicsBackend` (o Godot não usa Box2D) |
| 2026-10-05 | **Editor mínimo logo após o Gate 3**, com live edit por comandos versionados; o `SceneFile` é o documento, o `World` é projeção |
| 2026-10-05 | 15 ADRs de formato/API antes da Fase 1 (`REVISAO_GODOT.md` §1) |
| 2026-10-05 | Ordem de desenho `(camada, z, ordem)` por counting sort; **nunca ordenar por textura** |
| 2026-10-05 | Partículas na CPU primeiro, buffer de instâncias como `MTLBuffer`; luz 2D sem SubViewport |
| 2026-10-05 | `AudioSource.bus` desde o v1; canal de eventos, `forge.project.json`, pipeline de importação e núcleo de janela/ciclo de vida movidos para a Fase 3 |
| 2026-10-05 | Diferenças deliberadas em relação ao Godot registradas em `REVISAO_GODOT.md` §7 |
