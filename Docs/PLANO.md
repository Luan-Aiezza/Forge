# Forge — Plano de implementação

Framework de jogos 2D em Swift sobre Metal, com formato de cena aberto, importador/exportador `.sks` e editor visual. Nome provisório.

**Objetivo estratégico:** atrair desenvolvedores de jogos para o ecossistema Apple, concorrendo com o Godot em Swift-nativo, SwiftPM e integração com a plataforma (Metal, GameController, visionOS, SwiftUI).

> **Revisão de 2026-10-05.** Este plano foi revisado contra o código do Godot 4.8-dev (`/Users/luan/Documents/GitHub/godot`). As mudanças, as evidências e as 15 decisões antecipadas estão em [`REVISAO_GODOT.md`](REVISAO_GODOT.md); os relatórios completos, em [`revisao-godot/`](revisao-godot/).

## Decisões de base

- Núcleo em Swift sobre Metal; o Metal fica atrás de uma API amigável, com acesso a `MTLDevice`/shaders para usuários avançados.
- **Escopo:** o básico de um jogo 2D (movimentação, câmera, sprites, tilemap, input, áudio, cenas, animação, física), com **paridade de comportamento com o Godot 2D** onde o desenvolvedor espera. Fora do escopo: 3D, rede, exportação para consoles.
- **O Godot é a fonte da verdade.** Antes de especificar ou implementar qualquer feature, conferir a classe em `doc/classes/*.xml` **e** o código (`scene/`, `servers/`, `modules/`), e registrar o caminho na spec `Docs/features/<id>.md`.
- **Só ECS na API pública (por ora).** Sem camada de "nós". Hierarquia pai/filho é o componente `Parent` + `ChildOrder`. Reavaliar depois do Gate 4.
- **UI: SwiftUI por cima do jogo para interfaces ricas; subconjunto próprio de `Control`** (botão, barra, contêineres, painel) desenhado pelo renderer, para HUD simples e protótipos.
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
│  ├─ ForgeTesting/   imagens de referência, render offscreen, benchmarks (não é produto)
│  ├─ forge-bench/    executável de benchmarks com linha de base
│  └─ SKSProbe/ MetalSpike/ ECSSpike/ ForgeRenderSpike/ SpriteSpike/   spikes da Fase 0 (descartáveis)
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

- [x] 0B.1 SwiftLint limpo; TSAN passa; builds iOS e visionOS ok (revalidados em 2026-11-29; o `ForgeView` tinha quebrado o visionOS por usar `UIScreen`, corrigido).
- [ ] 0B.2 **Repositório:** ~~primeiro commit~~ (feito em 2026-10-16, local, sem remoto), nome definitivo (checar conflito de nome e domínio), licença, `CONTRIBUTING.md`, política de branches; CI rodando no GitHub.
- [x] 0B.3a **Convenções (`Docs/CONVENCOES.md`)** — escritas em 2026-10-16, status *Proposta* (aguardam aprovação no Gate 0): eixo Y para baixo e unidade em **pixels** (paridade com o Godot), ângulos em radianos, **espaço de cor e formato de pixel do alvo** (sRGB vs linear, alpha premultiplicado), tipos de matemática, nomes, erros tipados, `os.Logger`, semver.
- [x] 0B.3b **ADRs das 15 decisões de formato e API** — escritas em 2026-10-16 em `Docs/adr/` (0001–0015), status *Proposta*; seis dependem de spikes antes de virar *Aceita* (ver `adr/README.md`): (lista completa em `REVISAO_GODOT.md` §1): referência de asset `{uid, path}`; UID e inteiros grandes como string; envelope único cena/recurso; sub-recursos embutidos; ID de entidade separado do nome e identidade de filho de prefab; ordem de irmãos; `EntityRef`; modelo de overrides/herança; regras de serialização (omitir defaults, folha inline, número exato, ordem de declaração); requisitos do registro; esquema de componentes do usuário para o editor; modelo de edição por comandos; contrato do quadro. Saída: `Docs/adr/NNNN-*.md`, uma por decisão.
- [x] 0B.4 **Endurecimento do ECS e contrato do quadro** — concluído em 2026-10-16 (`Docs/ECS.md`, "O quadro do Forge"):
  - teste contra modelo de referência (40 sementes × 1.500 operações) e de hierarquia (30 × 600); mutantes injetados são detectados;
  - snapshot lido em outras threads enquanto a simulação escreve, limpo no Thread Sanitizer;
  - limite explícito de entidades (`precondition` em `Int32.max`);
  - `FixedStepClock` (port de `MainTimerSync`), `Simulation` (fases, estágios, pausa, flush, destruição adiada), `Schedule` com prioridade e `ProcessMode`;
  - `Parent`/`ChildOrder`, lista de processamento em pré-ordem com cache sujo, `destroy` recursivo, `enterTree` (enter pré-ordem, ready pós-ordem uma vez) e trava de mutação da hierarquia;
  - `Simulation.step(frames:)` determinístico, sem tempo real.
  - Pendente de decisão no spike S2: o `DeltaSmoother` do Godot (não portado).
- [x] 0B.5 **Infraestrutura de teste de render** — concluída em 2026-10-16 (`Docs/TESTES_DE_RENDER.md`):
  - `ForgeTesting`: `RGBAImage` (PNG de ida e volta), `ImageComparison` (métricas no estilo de `Image::compute_image_metrics` do Godot), `GoldenStore` (nunca cria referência sozinho; `FORGE_UPDATE_GOLDEN=1` para atualizar; grava `*.actual.png` e `*.diff.png` em falha), `OffscreenContext` (alvo `bgra8Unorm`, leitura de volta, tempo de GPU), `QuadRenderer` com a mistura do Godot e `QuadReference`, um **oráculo em CPU** independente da GPU;
  - harness de benchmark: `Benchmark`, linha de base **por máquina** em `Benchmarks/baseline.json`, veredito de regressão, e o executável `forge-bench` (`--record`, `--check`, `--warn-only`);
  - testes de render se ignoram sem GPU Metal; defeitos injetados na infraestrutura (Y sem inverter, blend errado, cor errada) são detectados;
  - **Não verificado:** se os runners de CI do GitHub têm Metal (o repositório ainda não tem remoto); o job de benchmark é informativo.
- [~] 0B.6 **Spikes de risco** (S1–S6 ✅/🟡, S7–S9 feitos em 2026-11-28) (resultado em `SPIKES.md`):
  - **S1** ✅ (2026-10-20, `SPIKES.md`): instância de 128 bytes sem custo extra; quad indexado; counting sort 7–22× mais rápido que comparação; atlas obrigatório (4 texturas intercaladas = 7.502 draws e 2,8× mais lento); alfa reto + `fixAlphaBorder` confirmado (R mínimo 191 → 255); gutter de 1 pixel por padrão. ADRs 0013 e 0014 validadas.
  - **S2** ✅ funcionando segundo o Luan (2026-10-22; sem números do teste interativo) — medidas do spike em `SPIKES.md`: loop na main perde ≈ 33 % dos quadros com a main travada 40 ms/100 ms, thread dedicada com `CADisplayLink` perde 0; `CVDisplayLink` sem vantagem (decisão: thread dedicada + `CADisplayLink`, ADR 0015). **Aberto, exige o Luan:** resize ao vivo sem flicker/esticamento (`presentsWithTransaction`), ProMotion e latência de entrada; roteiro interativo em `SPIKES.md`. Fecha de vez quando o teste interativo for feito.
  - **S3** ✅ (2026-10-22, `SPIKES.md`): rasterizar **no tamanho final** (oversampling como no Godot) em vez de reamostrar bitmap (erro 13–30/255 acima de 1,25×); páginas `r8Unorm` + swizzle `(1,1,1,r)` com o mesmo shader de sprite (verificado no GPU), RGBA só para emoji; 4 variantes subpixel até 16 px; CJK 3.000 glifos = 4 MB em 4 páginas de 1024²; composição por atlas converge ao Core Text (erro → 0); golden images de texto com **fonte empacotada**. **Não medido:** variação entre versões do macOS (hashes registrados).
  - **S4** ✅ (2026-10-22, `SPIKES.md`): menor representação exata validada contra oráculo (300 mil números), `Float` lido do texto, inteiro > 2⁵³ rejeitado, ida e volta byte a byte; **a regra "inline se couber em 80 caracteres" é instável** (reflui até 5 linhas) → ADR 0009 emendada para dicas do registro + escalares ≤ 4 elementos; ADR 0002 emendada.
  - **S5** 🟡 (2026-10-22, `SPIKES.md`) **parcial**: tecla física = uso HID (tabela kVK validada contra o layout US), contrato de carimbos do Godot validado com a `Simulation` real (ADR 0015 emendada: 2 pontos de flush; `Simulation` precisa de gancho antes do `update` e `physicsFrames` no contexto), `keyUp` com Command reproduzido e corrigido (monitor local ou subclasse), foco SwiftUI × jogo, GameController por elemento em fila própria, zona morta 0,2. **Aberto, exige hardware/pessoa:** controle físico e hot-plug, IME e teclas mortas reais, perda de foco entre apps, toque e `GCEventViewController` no iOS/tvOS/visionOS (UIX-04), latência de entrada; roteiro `InputSpike --interactive`.
  - **S6** 🟡 (2026-10-22, `SPIKES.md`) **parcial**: port em `Float` do `CharacterBody2D.move_and_slide`, `test_body_motion`, SAT de 5 formas e solver de corpos rígidos (≈ 2,4 mil linhas Swift ↔ 6,3 mil C++); SAT validado contra oráculo independente (sem defeitos), cenários analíticos de rampa/plataforma/unilateral/snap, pilhas de 3–8 caixas estáveis, momento conservado. **Aberto:** paridade numérica com o Godot (sem binário/scons: oráculo pronto em `Docs/oracle/`, `godot_oracle.gd` não testado), ordem de candidatos/pares da BVH, **BVH obrigatória** (1,6 ms por `move_and_slide` com 5 mil corpos).
  - **S7** 🟡 (2026-11-28, `SPIKES.md`, parcial: `bind` negado no sandbox) transporte do live edit: socket local (mensagem de operação) × salvar+recarregar, medindo arraste de um sprite.
  - **S8** ✅ (2026-11-28, `SPIKES.md`) registro de componentes: macro `@Component` com acessores por campo, `FieldPath`, defaults, subcampos; e `forge export-schema` para o editor conhecer componentes do usuário.
  - **S9** 🟡 (2026-11-28, `SPIKES.md`, parcial: só offline) decisão: mixer próprio; áudio: `AVAudioPlayerNode` por voz × `AVAudioSourceNode` com mixer próprio (Swift 6, thread de tempo real).
- [ ] 0B.7 **Linha de base de hardware:** `MetalSpike` e `ECSSpike` em pelo menos um iPhone/iPad ou Mac mais fraco que o M4.
- [ ] 0B.8 **Oráculo do Godot:** compilar o Godot (headless) e montar um harness que gere valores de referência (física, terrenos, animação, ordem de desenho) para testes de paridade. Decidir se vale o custo. *Física:* harness pronto em `Docs/oracle/` (17 cenários, `godot_oracle.gd` não testado, `PhysicsSpike compare`); falta um binário do Godot (não há `scons` offline neste ambiente).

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

- [x] 1.0 `Docs/FORMATO.md` consolidando as ADRs (envelope, UID, IDs, ordem, defaults, números, sub-recursos). — ✅ 2026-11-28: `Docs/FORMATO.md`.
- [x] 1.1 **`SceneFile` como documento de edição** (valor com API de mutação, índice por ID, `revision`) e modelos `Codable`. — ✅ `SceneFile` (índice por ID, `revision`, inserir/remover/mover/renomear mantendo pré-ordem contígua), leitor com erros por caminho/linha/coluna.
- [x] 1.2 **Escritor determinístico (M):** ordem de declaração, omissão de defaults, folha inline, número exato (`Float`), sem `-0`/NaN/Inf, UIDs como string, quebra de linha estável. Teste: ler → gravar → ler dá bytes idênticos; mudança de 1 campo toca 1 linha. — ✅ escritor canônico (padrões omitidos, ordem do registro, folhas inline); ida e volta byte a byte e 1 campo = 1 linha testados.
- [~] 1.3 **Registro de componentes (L):** macro `@Component` que gera nome, campos, tipo, **valor padrão, dicas, `usage`, subcampos, `EntityRef`, marca animável/interpolável/ângulo, gancho `didMutate`, versão e aliases**, `get/set` dinâmico por `FieldPath`; extensível pelo usuário. Desconhecidos **preservados sem perda**. — ✅ macro `@Component`/`@Prop` (S8), `get/set` por `FieldPath`, `didMutate`, aliases, versão; desconhecidos preservados. **Falta:** `usage`/`resourceRef`/`rect`, arrays e dicionários como campo, acesso in-place.
- [x] 1.3b **Referência de asset e `AssetResolver`** (sem Metal): `{uid, path}`, raiz do projeto, resolução, modo estrito × tolerante. — ✅ `AssetRef` (`{uid, path}`, validação) e `AssetResolver` (UID → caminho, estrito × tolerante, `MissingAsset`).
- [~] 1.4 **Validador:** vários erros por arquivo, cada um com caminho **por ID estável** (`player/sprite/texture`), severidade e mensagem; testes de snapshot. — ✅ `SceneValidator` (vários erros, caminhos por ID, severidades). **Falta:** testes de snapshot em arquivo.
- [~] 1.5 **Prefabs (L):** modelo único "base + delta" que cobre **overrides, herança de cena e instanciar em runtime**: setar campo, adicionar/remover componente, adicionar/remover entidade (remoção **explícita**), reordenar, tags; ciclo, profundidade, prefab ausente; `MissingEntity`/`MissingPrefab`/`MissingAsset` que preservam os dados; identidade `(instância, id local)`. — ✅ `PrefabResolver`: raiz da instância, `instância/local`, 8 operações (+`unset`), herança `base`, ciclo/profundidade/ausente com preservação, `makeOverrides` (delta ao salvar) com fuzz. **Falta:** `{instance, entity}` em `EntityRef` no `World`; instanciar em runtime pelo `World` (hoje só achata a cena).
- [x] 1.6 **Hierarquia e ordem:** `parent` + **ordem de irmãos** (ida e volta preserva), `EntityRef` (resolução em 2ª passada), validação (ausente, ciclo), ordem topológica. — ✅ `parent` + ordem de irmãos preservada, `EntityRef` em 2ª passada (`MissingRef`), ciclo/pai ausente validados.
- [~] 1.7 **Migrações:** `v(n) → v(n+1)` com teste real; versão futura gera erro claro; versão por componente. — ✅ `SceneMigrations` (`v(n) → v(n+1)`), versão futura com erro claro. **Falta:** versão por componente.
- [~] 1.8 **`SceneFile` → `World` incremental** (aplicar comando/diff) e `World` → snapshot de jogo (sem autoria, com as perdas documentadas e testadas). Mapa ID ⇄ `Entity`. — ✅ `SceneInstantiator` (cena → `World`, mapa ID ⇄ `Entity`, 2ª passada) e `SceneSnapshot` (World → cena de jogo, ponto fixo). **Falta:** aplicação **incremental** de comando ao `World` (hoje re-instancia).
- [x] 1.9 **Robustez:** limites (tamanho, profundidade, nº de entidades), JSON malformado, fuzzing do parser; nenhuma entrada derruba o processo. — ✅ limites (`SceneLimits`), JSON malformado, fuzz de 3 000 arquivos mutados + bytes aleatórios sem crash.
- [~] 1.10 **Ferramentas:** JSON Schema e **`forge export-schema`** a partir do registro (pré-requisito do editor), `forge validate` (`--format json`), `forge fmt`. — 🟡 `forge export-schema`, `forge validate` (`--format json`), `forge fmt`. **Falta:** JSON Schema formal (draft 2020-12) e carregar o schema do usuário no CLI.
- [x] 1.11 **Comandos de edição e diff (M–L):** `EditCommand` inversível e serializável, `EditTarget` (aplicável ao `SceneFile` e ao `World`), agrupamento de arraste, `diff(a, b) -> [EditCommand]`, tombstone para desfazer `destroy` sem perder IDs. Base do undo, do live edit e do recarregar após mudança externa. — ✅ `EditCommand` (13 operações) inversível e serializável, `batch` atômico, `restore` (tombstone), `EditHistory` com fusão de arraste, `diff(a, b)` verificado por fuzz (150 sementes); renomear reescreve `EntityRef`.
- [~] 1.12 **Schemas de dados dos componentes do MVP** (Transform, Sprite, Text, Camera, Tilemap/TileSet, AudioSource, Collider básico), para que o importador (Fase 2) e o renderer (Fase 3) compartilhem o mesmo contrato. Reserva de um bloco `"editor"` para metadados do editor. — 🟡 `Transform`, `Sprite`, `Text`, `Camera`, `AudioSource`, `Collider`. **Falta:** `Tilemap`/`TileSet` e o bloco `"editor"` reservado no schema.

**Gate 1 (2026-11-28):** ida e volta idêntica ✅, fuzzing sem crash ✅, ciclo/alvo ausente/versão futura com erro claro ✅, renomear nó-base preserva overrides ✅, ordem de irmãos ✅, `export-schema` reproduz o registro ✅ (`Gate1Tests`). Critérios originais: ida e volta idêntica byte a byte; fuzzing sem crashes; prefab com ciclo, alvo de override ausente e versão futura com erro claro; renomear o nó-base de um prefab não perde os overrides; ordem de irmãos preservada; `export-schema` reproduz o registro.

## Fase 2 — Conversor `.sks` ⇄ Forge (≈ 7–17 semanas)

- [~] 2.0 **Fixtures redistribuíveis** geradas por código com SpriteKit (tilemap, câmera, áudio, luz, joints, constraints, todas as ações). — 🟡 2026-11-28: `sks-fixture-gen` (SpriteKit real) gera `Fixtures/sks/own/basic.sks` e `kitchen_sink.sks` (redistribuíveis). **Falta:** tilemap com células, joints, constraints, todas as ações, câmera com constraints.
- [x] 2.1 **Leitor próprio do `NSKeyedArchiver`** (sem SpriteKit/AppKit), com UID, detecção de ciclo e tolerância a arquivos corrompidos. — ✅ `BinaryPlist` (bplist00 com limites, UID próprio, ciclo detectado) e `KeyedArchive` (grafo com compartilhamento e ciclos, classes da Foundation viram tipos nativos, profundidade limitada, thread de pilha grande). Lê os 9 `.sks` da Apple e os próprios; fuzz sem crash.
- [~] 2.2 **Parsers de valores:** `"{x, y}"`, retângulos, cores, normalização para `Float`, `CGPath`. — ✅ `SKSValue` (`"{x, y}"`, retângulo, cor em 4 floats, `Float` exato). **Falta:** `CGPath` serializado (`SKShapeNode`).
- [x] 2.3 **Modelo do relatório de conversão** (convertido/aviso/ignorado/cobertura; texto e JSON). — ✅ `ConversionReport` (convertido/aviso/ignorado, cobertura de nós, texto e JSON).
- [x] 2.4 **Importador P0:** cena, hierarquia (com ordem), sprite, textura/atlas, label (emite o schema `Text` da 1.12). — ✅ `SKSImporter` P0: cena (tamanho, âncora, fundo, escala), hierarquia com ordem, `SKNode`, `SKSpriteNode` (textura, tamanho, âncora→offset, tint, alfa, blend, z), `SKLabelNode` (texto, fonte preservada, cor, alinhamento), `SKCameraNode`, classe personalizada; Y e rotação invertidos; classes não suportadas preservadas como nó vazio + `extra.sks.class`.
- [ ] 2.5 **Importador P1a:** câmera, shape (`CGPath`), corpos de física.
- [~] 2.6 **Importador P1b:** `SKTileMapNode` + `SKTileSet` sobre o schema `Tilemap/TileSet` da 1.12. `SKTileGroup` (adjacência) só converte células já resolvidas enquanto não houver terrenos. — 🟡 2026-11-28 `SKTileMapNode` → `tilemap` (CSV com bandeiras; `_rawTiles` = grupo+definição 16 bits, linha 0 embaixo) e volta (`SKSExporter`, carregado pelo SpriteKit real). **Falta:** montar o atlas das imagens (hoje `extra.sks.tiles` + aviso), adjacência/terrenos, `TileSet` com colisão/animação.
- [~] 2.7 **Importador P1c:** emissores e ações. Ações viram **dados descritivos** preservados. — 🟡 2026-11-29 emissores → `particleEmitter` (volta ao `SKEmitterNode` testada) e **ações → dados descritivos** em `extra.sks.actions` (move, rotate, scale, fade, wait, remove, hide/unhide, sequence, group, repeat; Y e rotação invertidos; demais viram `unknown` com aviso). **Falta:** ações de textura/cor/velocidade/som/bloco, curvas de valor ao longo da vida do emissor, exportar ações.
- [~] 2.8 **Exportador** Forge → `.sks` (subconjunto documentado), com teste que **carrega o resultado com SpriteKit real**. — ✅ `ForgeSKSExport` (`SKSExporter`): cena, hierarquia, transform, sprite, text, camera → `SKScene` real arquivado; teste **carrega o resultado com o SpriteKit real** e a ida e volta importar→exportar→importar é estável. **Falta:** tilemap, física, emissores, ações.
- [x] 2.9 **CLI** `forge convert` nos dois sentidos, com `--report` e ida e volta. — ✅ `forge convert` nos dois sentidos com `--report` (texto ou JSON).

**Gate 2 (2026-11-28, parcial):** nos arquivos da Apple, `MyScene.sks` converte 11 de 13 nós (85 %; só emissor e forma ficam de fora), `basic.sks` 100 %, `kitchen_sink.sks` 1 de 30 (classes ainda sem importador, todas **reportadas**, nenhuma derruba) → o critério de ≥ 90 % **só vale depois de 2.5–2.7**; o SpriteKit abre o `.sks` exportado ✅. Critérios originais: ≥ 90% dos nós das fixtures convertidos; o que não converte aparece no relatório; o Xcode abre o `.sks` exportado.

## Fase 3 — Renderer 2D e jogo mínimo (≈ 23–38 semanas)

As etapas 3.0 a 3.6 não dependem do conversor e podem correr em paralelo à Fase 2. A ordem abaixo segue as dependências reais encontradas no Godot.

- [x] 3.0 **`ForgeMath`:** `Vector2`, `Rect`, `Transform2D` (3×2), `Color` (RGB/HSV/hex, sRGB⇄linear), funções (`lerp`, `remap`, `smoothstep`, `wrap`, `angle_difference`…), **triangulação de polígonos (ear clipping)**. Valores de referência. — ✅ 2026-11-28 `ForgeMath` (porta do `core/math` do Godot 4.8-dev): `FMath` (escalares, `angle_difference`, `wrap`, `smoothstep`, tolerâncias relativas), `Vector2` (SIMD), `Rect2`, `Transform2D` 3×2 (`affine_inverse`, decomposição, `interpolate_with`), `Color` (HSV, hex, sRGB⇄linear), `Triangulate` (ear clipping fiel, modo relaxado). 11 testes, fuzz de inversas e de áreas triangulares.
- [~] 3.1 **Transform, hierarquia e ordem (L):** `Transform`, `Parent`, `ChildOrder`, `GlobalTransform` com cache sujo (passada por profundidade); **lista de processamento ordenada por árvore**; hooks de ciclo de vida **`enter` (pai primeiro) e `ready` (filhos primeiro, uma vez)**; mutação proibida durante a propagação; prioridade de processamento por entidade; entidade sem `Transform` entre duas com `Transform` é transparente; recursos de mundo. — 🟡 `GlobalTransform` + `TransformSystem.propagate` (pré-ordem, entidade sem `Transform` é transparente, solta entra no fim; só regrava o que mudou). `Parent`/`ChildOrder`/`enterTree`/`ready` já vinham da 0B.4. **Falta:** cache sujo por mudança (o `World` não rastreia alterações), prioridade de processamento por entidade, recursos de mundo.
- [~] 3.2 **Núcleo do renderer:** device, fila, recursos por quadro (triple buffering), alvo de render (view ou textura offscreen), **formato de pixel/espaço de cor conforme a ADR**. — 🟡 `ForgeRender` de produção promovido do S1 (sem depender de `ForgeTesting`): `SpriteRenderer` (4 modos de mistura: mix, premultiplied, add, multiply), instância de 128 B, quad indexado. **Falta:** triple buffering, alvo de render configurável, perda de device.
- [~] 3.3 **Loop, `ForgeView` e ciclo de vida (L):** — 🟡 `GameRuntime` (Simulation + SceneManager + SceneRenderer + fila de eventos entre threads + entrada com carimbos ADR 0015) e `ForgeView` (SwiftUI sobre `CAMetalLayer`, thread dedicada com display link; compila macOS/iOS). **Pendente com o Luan:** verificação interativa (resize ao vivo, ProMotion, latência, foco). **Falta:** `ForgeApp`, ciclo de vida (background/foco), `forge.project.json`. — 🟡 + `forge.project.json` (`ProjectSettings`: cena principal, ticks, passos máximos, `timeScale`, stretch, camadas, fundo; erros com caminho), `GameRuntime.loadProject/apply`, **stretch aplicado no render** (letterbox e escala testados), `ForgeGame(scene:)` (hello sprite em 4 linhas) e `ClosureSystem`. **Pendente com o Luan:** verificação interativa. **Falta:** `ForgeApp` completo, ciclo de vida (background/foco/memória), soltar teclas presas ao perder foco da app.
  - passo fixo com descarte acima do máximo, jitter fix, relógio injetável; **`Simulation.step(frames:)` determinístico** (base de todos os testes; já implementado em 0B.4);
  - `ForgeView` (SwiftUI) sobre `CAMetalLayer`: **`Simulation` + render numa thread dedicada** com `CADisplayLink` (`NSView.displayLink` no macOS 14; S2), nunca na main; **resize ao vivo** com `presentsWithTransaction` opcional e desenho coalescido em `layout()` (decisão final após o teste interativo do S2), **escala Retina por janela**, `drawableSize`, safe area, orientação; entrada da main (SwiftUI, teclado, toque) só por fila, sem tocar o `World`;
  - ciclo de vida (foco, background, memória): parar/retomar display link e áudio, **soltar teclas presas**;
  - `InputSink` (first responder, toque, teclado) e **contrato de tempo do input** (`justPressed` em `update` × `fixedUpdate`): eventos de qualquer thread numa fila, descarregada antes do `update` (e opcionalmente antes de cada passo fixo), carimbos de quadro como no Godot; tecla física por uso HID; `ForgeView` reassume o primeiro respondente quando um campo do SwiftUI o devolve; `keyUp` com Command por monitor local; controle por handlers de elemento em fila própria (S5);
  - semântica de **pausa** (inclui a física) e `Time`/`timeScale`;
  - **canal de eventos tipado** e **`forge.project.json`** (ticks, camadas, stretch, cena principal).
- [x] 3.4a **`AssetStore`:** carga, cache **fraco**, liberação, `Bundle`/`Application Support` (= `res://`/`user://`), carga em thread. — ✅ `AssetPaths` (`res://` e `user://`, recusa escape), `AssetStore` (cache **fraco**, dedupe de cargas simultâneas, `loadAsync`), `FileTextureLoader`.
- [~] 3.4b **Pipeline de importação:** arquivo lateral por asset (`.forgeimport`: UID, parâmetros, versão do importador), cache derivado fora do git, invalidação por hash, protocolo de importadores (base do `forge atlas`, Aseprite e Tiled). — 🟡 `ImportDatabase` + `forge import`: `.forgeimport` com UID/parâmetros/versão do importador, UID duplicado por cópia resolvido, invalidação por hash (fonte+parâmetros+versão), cache derivado em `.forge/cache` com limpeza de órfãos, índice UID→caminho que alimenta o `AssetResolver`. + importadores **Tiled** (`.tmj`: camadas de tiles por tileset, bandeiras, objetos com colisor, propriedades, base64/zlib; ortogonal completo, iso/hex com aviso) e **Aseprite** (JSON array/hash → `spriteFrames` com tags e durações), ambos via `forge convert`; animação de sprites (`animatedSprite`, `Sprite.region`, `AnimationSystem`). **Falta:** reimportação observando o disco, zstd/gzip do Tiled, tilesets de coleção de imagens, `forge atlas` como importador do `.forgeimport`.
- [~] 3.4c **Atlas:** empacotamento (`forge atlas`), padding de textura, opções de amostragem. — 🟡 `AtlasPacker` (MaxRects BSSF, determinístico, padding, potência de 2 ou livre) + `forge atlas` (PNG/JPEG → PNG + `.atlas.json`, alfa reto, extrusão no gutter). **Falta:** opções de amostragem, integração com `.forgeimport` (3.4b).
- [~] 3.5 **Fila de desenho e sprite em batch (L):** — ✅ (núcleo) `SceneRenderer`: `Sprite` + `GlobalTransform` → ordem (camada, z, árvore) por counting sort → batches (nunca reordena por textura) → Metal; câmera `current`, descarte por retângulo, corte de alfa, textura ausente em magenta, contadores. **Falta:** `DrawCommand` para primitivas/malha, `Material`/ubershader, y-sort.
  - `DrawCommand` (Quad, NineSlice, Primitive, Mesh, Transform, ClipIgnore) e `Item`; decisão desenho retido × imediato (base de `DebugDraw`);
  - **chave de ordem `(camada, z, ordem)` por counting sort, sem ordenar por textura**; y-sort por subárvore;
  - batch = corrida de itens consecutivos com o mesmo estado; instância fixa de 128 bytes, quad **indexado**, deslocamento de buffer por batch (S1);
  - **`Material` base, blend mode e chave de pipeline** (parte mínima da antiga 3.10), ubershader/compilação assíncrona;
  - `Visibility`, `Tint` (corte de alfa < 0,007), culling por retângulo, contadores de draw calls/batches; golden images de ordem.
- [~] 3.6 **Câmera, viewport e camadas:** posição, zoom, rotação; políticas de stretch (`disabled/canvas_items/viewport`, aspecto, escala inteira); conversão tela ⇄ mundo; `RenderLayer` (Z não cruza camadas; desempate determinístico); **picking** (`entities(at:)`) e **linhas de depuração** em espaço de mundo e de tela. — 🟡 `StretchPolicy` (porta de `Window::_update_viewport_size`: disabled/canvas_items/viewport, aspectos, escala inteira, matriz janela→jogo) e `Camera2DView` (mundo⇄tela, zoom, rotação, retângulo visível), conferidos com valores calculados à mão. **Falta:** `RenderLayer`, picking (`entities(at:)`), linhas de depuração (dependem do renderer 3.2/3.5). — 🟡 + `ScenePicker.entities(at:)` (ordem de desenho, sprite/texto/tilemap, alfa<0,007 não clica) e `DebugDraw` (linha, retângulo, círculo, cruz; mundo ou tela). **Falta:** `RenderLayer` como objeto, stretch aplicado no `ForgeView`.
- [x] 3.7 **Cena de ponta a ponta:** `.forge.json` → `World` → tela, com **`SceneManager` mínimo** (trocar, recarregar) e entidades persistentes. — ✅ cena `.forge.json` → `World` → pixels (teste ponta a ponta) + `SceneManager` (trocar, recarregar, `Persistent`).
- [~] 3.8 **Tilemap, fatia mínima (L):** atlas em grade com padding, forma quadrada (conversão parametrizada p/ iso/hex), API de células com bits de flip, dados customizados (`get_cell_tile_data`), **chunks densos** com sujo-por-chunk e culling, formato JSON. Sem colisão, animação, alternativos, terrenos. — 🟡 `Tilemap` (CSV, bandeiras h/v/t, atlas em grade com spacing/margin), render só das células visíveis em um draw por estado. **Falta:** formas iso/hex, colisão, animação, alternativos, terrenos. — 🟡 + formas **isométrica** e **hexagonal** (pontiaguda/plana) com `TilemapGeometry` (centro, origem, célula sob um ponto, faixa visível; ida e volta de todas as células testada) usada no render e no picking. **Falta:** colisão, animação, alternativos, terrenos; mapear `SKTileSet` isométrico/hexagonal (a grade do SpriteKit é escalonada, sem fixture para validar).
- [~] 3.9 **Texto (L, cortável do MVP):** atlas de glifos (Core Text; páginas `r8Unorm` + swizzle e RGBA para emoji, prateleiras do Godot, gutter 1 px), **oversampling** por zoom × escala da janela com tamanho quantizado na chave, subpixel 4/2/1 variantes, **descarte de páginas (LRU/limite de memória)**, `CTLine` com fallback, alinhamento, quebra, contorno/sombra, cache de layout, medição; golden images só com fonte empacotada. — 🟡 `TextLayout` (quebra, alinhamento), atlas de glifos `r8`+swizzle, render no `SceneRenderer`. **Falta:** oversampling por zoom/escala, subpixel, descarte LRU de páginas, contorno/sombra, medição pública, golden com fonte empacotada.
- [~] 3.10 **Shaders do usuário (L):** prelúdio MSL com built-ins e **ganchos** `vertex/fragment/light`, reflexão de uniformes por anotações, **fallback para o shader padrão em caso de erro**, exemplo de efeito e acesso a `MTLDevice`/encoder. — 🟡 2026-11-29 `Sprite.shader` (MSL do usuário com gancho `forge_fragment(color, uv, pixel, time)`), `SpriteRenderer.makeMaterial` compila em runtime; **erro de compilação, arquivo ausente ou fonte grande demais caem no shader padrão** e ficam em `shaderErrors`; `time` do jogo chega ao shader; materiais quebram batch. + gancho `forge_vertex(position, uv, time)` (espaço local do item); ganchos opcionais detectados pelo snippet. **Falta:** gancho `light` (não há sistema de luz), uniformes por anotação, exemplo de efeito, acesso a `MTLDevice`/encoder.
- [x] 3.11a **Input: eventos, ações e teclado/mouse/toque:** `InputEvent`, mapa de ações com deadzone, `getVector`, estado por dispositivo, política de polling × UI, `release_pressed_events`, caminho de coordenadas via 3.6. — ✅ `ForgeInput` promovido do S5 (ações com zona morta, carimbos de quadro, foco) e ligado ao `GameRuntime` pelo gancho `Simulation.onFramePoint` (emenda da ADR 0015).
- [ ] 3.11b **Input: GameController:** hot-plug, deadzones, gatilhos, callbacks fora da main.
- [ ] 3.11c **Input: reconfiguração e persistência de bindings.**
- [~] 3.12 **Áudio básico (M):** `AudioSource` com **`bus`** (padrão "Master"), Master + buses nomeados (volume, mute, send), `max_polyphony` com política "mata a mais antiga", `playOneShot(bus:)`, loop com pontos, música em stream, pausa junto do jogo, sessão de áudio (interrupção, mudança de rota). — 🟡 `ForgeMixer` de produção: buses (Master + nomeados, volume, mute, send, sem ciclos), `maxPolyphony` com corte da mais antiga, pausa de vozes pausáveis, atraso exato no quadro; `AudioSystem` liga `AudioSource` (autoplay, bus sob demanda, cache); `SoundLoader` (mono, reamostra). **Falta:** música em stream, loop com pontos, sessão de áudio (interrupção/rota), teste com dispositivo real.
- [~] 3.13 **SwiftUI sobreposto (L):** HUD/menu com `@Observable` (`@MainActor`), hit-testing do overlay (equivalente ao `mouse_filter`), suspender o polling do teclado com `TextField` em foco, ponte gamepad → foco (conforme spike S5). — 🟡 `ForgeStage` (SwiftUI por cima do jogo; hit-test é do SwiftUI) e `InputHostView` embutido no `ForgeView` (teclado/ponteiro/texto → `runtime.inputBuffer`). **Falta:** suspender o teclado com `TextField` em foco, ponte gamepad → foco; verificação interativa.
- [ ] 3.14 **Desempenho e depuração:** Instruments, benchmarks por cena, perda de device/background, `os.Logger`, overlay de FPS/estatísticas.

API alvo ("hello sprite" em < 15 linhas):

```swift
@main struct MyGame: ForgeApp {
    var scene: some Scene { Scene(file: "Level1") }
    func update(_ world: inout World, dt: Double) { ... }
}
```

**Gate 3:** cena convertida de um `.sks` real roda a 60 fps (120 em ProMotion) com 10 mil sprites; golden images estáveis (inclusive de ordem de desenho); TSAN limpo; "hello sprite" em < 15 linhas; redimensionar a janela e perder foco não quebram o jogo; `Simulation.step` reproduz a mesma sequência em qualquer plataforma.

### Verificação de execução (2026-11-29)

`ForgeDemo` e `ForgeEditor cena.forge.json` **iniciam e continuam rodando** (6 s, sem travar nem sair) neste ambiente. Não foi possível capturar a janela (`screencapture`: sem acesso à tela), então **aparência, resposta ao mouse/teclado, resize e latência continuam sem verificação visual** — roteiro: abrir o demo, andar com as setas, pular, pegar as 3 moedas; no editor, clicar num sprite, arrastar (snap), editar no inspetor, desfazer.

### Física 2D no runtime (promoção do S6, 2026-11-29)

`ForgePhysics` (port do GodotPhysics2D, antes `ForgePhysicsSpike`) + `PhysicsWorld`: `Collider` (+ `RigidBody`) viram corpos do `Space`; estático/cinemático seguem o `Transform`, dinâmicos escrevem posição e rotação de volta (no espaço do pai), teleporte zera a velocidade, editar o componente recria o corpo, camadas/máscaras, `lockRotation`, gravidade do `forge.project.json`, pausa congela. `GameRuntime.physics` roda a cada passo fixo. Massa = `densidade × área / 10 000`. **Atualização (mesma data):** gatilhos com eventos de entrada/saída (`PhysicsWorld.events`, `overlaps(of:)`; camadas e destruição do gatilho), `raycast` (círculo, caixa, cápsula; normal, ponto, distância; máscara, exclusões), `overlapPoint/Circle/Box`, e `CharacterController` (`characterBody`, porta do `CharacterBody2D`: `move_and_slide`, chão/parede/teto, teleporte, recriação; caixas repousam sobre o personagem). + eventos de contato entre corpos (`contactEvents`: começou/terminou, com o impulso da batida; sem pisca-pisca em repouso; um contato some sem aviso se a entidade for destruída). **Atualização final:** raycast agora cobre segmento e polígono convexo, `platformOnLeave` é campo do `characterBody` e o broadphase é uma **árvore de AABBs** (equivalente à força bruta em teste com 400 corpos em movimento; `move_and_slide` com 4 900 corpos = 0,44 ms em debug). (Antes: busca linear: 1,6 ms com 5 mil corpos), paridade numérica com o Godot (oráculo bloqueado).

## Fase 3E — Editor mínimo (≈ 8–15 semanas)

Logo depois do Gate 3 (e em paralelo à Fase 4). Valida o formato e o registro com uso real **antes** de haver dezenas de componentes.

- [~] E.1 Casca: app baseado em documentos sobre o `SceneFile`; abrir/salvar com diff mínimo. — 🟡 `EditorDocument` (abrir/salvar canônico atômico, sujo/limpo, histórico) + app `ForgeEditor` (SwiftUI, macOS). **Falta:** verificação visual, múltiplos documentos, abrir pelo menu.
- [~] E.2 Viewport Metal (reusa o renderer) com pan/zoom, **picking** e overlay. — 🟡 viewport = `ForgeView` + picking por clique e arraste com snap. **Falta:** pan/zoom do editor, overlay de seleção/gizmos.
- [x] E.3 Painel de hierarquia (árvore, reparentar, renomear, ordem). — ✅ núcleo: criar (nome único entre irmãos), apagar subárvore, duplicar com remapeio de referências internas, reparentar, subir/descer, renomear; UI de árvore em `HierarchyView`. + arrastar e soltar (`canDrop`/`drop`: dentro, antes, depois; sem ciclos; grupo mantém a ordem; um passo de desfazer), ligado na `HierarchyView`.
- [~] E.4 **Inspetor gerado** a partir do esquema do registro (incluindo componentes do usuário via `export-schema`/schema host). — ✅ inspetor gerado do registro (`InspectorSection`/`InspectorField`: padrão, sobrescrito, enum, faixa, ângulo, subcampos, somente leitura, desconhecido cru), edição validada por tipo, restaurar padrão, adicionar/remover componente. **Falta:** seletor de asset/entidade, schema do usuário (`export-schema` lido pelo editor).
- [x] E.5 Seleção e transformação (mover/girar/escalar, snap, múltipla seleção) e **desfazer/refazer por `EditCommand`** (histórico por documento, agrupamento de arraste). — ✅ mover/girar/escalar com snap e espaço do pai, seleção só de raízes, arraste = um passo de desfazer (inclusive multisseleção); `EditHistory` não funde "restaurar padrão".
- [~] E.6 Play (lançar o jogo em processo separado) e console de log. — 🟡 Play alterna o mundo do viewport (mesmo processo). **Falta:** lançar o jogo em processo separado e console de log.
- [~] E.7 **Protocolo de live edit versionado**: mensagens de operação geradas pelos comandos, aplicadas ao `World` do jogo em execução, com política de estado ("pausar e editar" × "ao vivo"); árvore remota só leitura. — 🟡 `EditorDocument.onCommand` entrega todo comando (inclusive desfazer/refazer) e reproduz o documento em quem escuta (testado); protocolo de fio em `ForgeLiveEditSpike` (S7). **Falta:** servidor no jogo com `World` incremental, política "ao vivo", árvore remota.

**Nós ao estilo do Godot (2026-11-29):** `NodeCatalog` com 20 tipos básicos em 4 categorias (Básico: Nó, Nó 2D, Marcador 2D, **Temporizador** (`timer` + `TimerSystem`) · Visual: Sprite 2D, Sprite Animado 2D, Texto, Mapa de Tiles (+ isométrico, hexagonal), Partículas 2D, Câmera 2D, **Retângulo de Cor** (textura embutida `builtin:white`), **Camada de Parallax** (`parallax`) · Física: Corpo Estático/Rígido/de Personagem/Animável 2D, Área 2D, **Raio 2D** (`rayCast`) · Áudio: Player de Áudio e 2D), cada um com nome do Godot, ícone (SF Symbol), resumo e etiquetas; busca sem acento por vários termos; **reconhecimento do tipo** de qualquer entidade pelos componentes (e valores, ex.: `isTrigger`) para ícone e rótulo na árvore; `addNode` (subárvore em um passo de desfazer) e `applyTemplate` ("mudar tipo": só acrescenta); **modelos por projeto** em `.forge/nodes/*.node.json` (com filhos, assinatura própria, sobrescrevem os do código; erro em um arquivo não derruba os outros) e diálogo "Adicionar nó" + menu "Mudar tipo" no `ForgeEditor`. **Depois (mesmo dia): 27 tipos em 6 categorias** — nova categoria **Desenho** (Linha 2D `line`, Polígono 2D `polygon` triangulado com *ear clipping*, Caminho 2D `path`, Seguidor de Caminho 2D `pathFollow`, Camada de Tela `canvasLayer`, Notificador de Visibilidade 2D `visibilityNotifier`) e **Animação** (Player de Animação `animationPlayer` + recurso `animationLibrary`: trilhas por campo, interpolação linear/degrau). **Luz e navegação (nova categoria, 31 tipos):** Luz 2D e Modulação de Tela (aproximação aditiva/multiplicativa, sem sombras), Região e Agente de Navegação 2D (`NavigationSystem` sobre `AStarGrid`). **Navegação:** `AStarGrid` (porta do `AStarGrid2D`: sólidos, pesos, modos de diagonal, heurísticas, caminho parcial) em `ForgeMath` e `TilemapGrid.navigation(...)`; não há nó, é biblioteca. **Interface e formas (mesmo dia, 41 tipos em 8 categorias):** `CollisionShape2D` vira o componente `collisionShape` num filho do corpo/área (formas compostas; `collider.shape = none` no pai) e a nova categoria **Interface** tem Controle, Botão (`hover`/`down`/`pressed`/`toggle`, ponteiro do `GameRuntime` em pixels do canvas sob `canvasLayer`, em mundo fora), Barra de Progresso, contêineres Vertical/Horizontal/Grade/Margem (`UISystem.layout`), Painel e Retângulo de Textura. Depois: Caixa de Seleção, Botão de Textura, Botão de Opções (estilos do `button`), Campo de Texto (`lineEdit`), Luz Direcional 2D (`light.kind = directional`) e navegação também em mapas isométricos e hexagonais (`AStarGrid.topology`) — 47 tipos em 8 categorias. Por fim: **sombras 2D** (`light.shadows` + `lightOccluder`: polígono de visibilidade desenhado em triângulos texturizados pela posição no mundo, `FLAG_WORLDUV`), `ScrollContainer` (recorte por `scissor` via `SpriteState.clip`, roda do mouse) e `TextEdit` (`lineEdit.multiline`) — 51 tipos; verificados em GPU nos testes. Depois: `ItemList` e `Tree` (`itemList`, recuo = hierarquia, dobrar/desdobrar, rolagem), `Theme` (`uiTheme` sobrescreve os descendentes), foco do teclado entre botões (Tab/Shift+Tab, Enter/Espaço) e cursor móvel, seleção (Shift+setas, Cmd/Ctrl+A), Delete/Home/End nos campos de texto — 54 tipos. **Normal maps (feitos):** `sprite.normalMap` + `Light2D` (até 8 luzes de ponto, difusa por pixel no próprio shader; a `canvasModulate` virou a luz ambiente multiplicada no shader em vez de um quadro cheio, e as luzes/depuração ignoram o ambiente; verificado em GPU). Depois: `slider` (HSlider/VSlider), `spinBox`, `ninePatch` (NinePatchRect, verificado em GPU) e separador — 58 tipos; setas movem o foco entre botões. Depois: `canvasItem.visible` (esconde a subárvore e desliga o clique), `tabContainer`, `menuButton` (estilo do `button`) e `colorPicker` — 62 tipos. Fechando a lista: **especular** (`light.specular` × `sprite.shininess`, Blinn-Phong), **sombras dos oclusores nos sprites acesos** (até 128 segmentos, teste de interseção no shader), sprites em `canvasLayer` acesos pelas luzes (a posição no mundo vem da matriz), e **colunas** (`itemList.columns`, células separadas por `|`) e **ícones** (`@caminho.png `) na lista/árvore — todos verificados em GPU ou por unidade. **Comparação com a lista de classes do Godot (2026-11-29):** [`COBERTURA_NOS.md`](COBERTURA_NOS.md) compara classe a classe; o último lote trouxe `CollisionPolygon2D` (polígono côncavo), `RemoteTransform2D`, `ShapeCast2D`, as juntas `PinJoint2D`/`DampedSpringJoint2D`/`GrooveJoint2D` (porta de `godot_joints_2d.cpp`), `AudioListener2D` + som posicional, `TextureProgressBar`, `LinkButton`, `RichTextLabel` (BBCode), `Skeleton2D`/`Bone2D`, `CanvasItem.modulate`, suavização e limites da câmera e os contêineres central e de fluxo — 76 modelos; depois, `PanelContainer`, `SplitContainer`, diálogo pronto, `NavigationLink2D`/`NavigationObstacle2D`, curvas suaves em `Line2D`/`Path2D`, negrito/itálico no `RichText`, seleção por mouse e área de transferência nos campos de texto e o `Tween` por código (`GameRuntime.tweens`) — 81 modelos; por fim, `AspectRatioContainer`, `FoldableContainer`, `MenuBar`, `AnimationTree` (máquina de estados), quebra por largura no `RichText` e duplo clique nos campos — 85 modelos. As lacunas restantes estão marcadas ✗/◐ naquela tabela.

**Gate 3E:** editar posição/sprite no editor reflete no jogo em < 200 ms sem reiniciar; o arquivo salvo mantém o diff mínimo; um componente definido só no app do jogo aparece no inspetor.

## Fase 4 — MVP público e validação (≈ 5–9 semanas)

- [~] 4.1 **Jogo de demonstração** completo e pequeno usando só o Forge (e o editor mínimo). — 🟡 2026-11-29 **Coin Dash** (`ForgeDemoGame` + `swift run ForgeDemo`): cena em `.forge.json`, física, entrada por ações, partículas, texto, stretch 320×180; 5 testes headless (anda, pula sem pulo duplo, coleta, placar, render). **Falta:** assets reais, som, jogar no editor, verificação interativa.
- [~] 4.2 **DocC:** início rápido, referência, guia "SpriteKit → Forge" e guia "Godot → Forge" (inclui as diferenças deliberadas de `REVISAO_GODOT.md` §7). — 🟡 catálogo DocC (`Sources/Forge/Forge.docc`: início rápido, "Do SpriteKit", "Do Godot"); `xcodebuild docbuild` passa. **Falta:** documentação de símbolo (`///`) uniforme na API pública e hospedagem.
- [~] 4.3 **Publicação:** repositório aberto, README com GIFs, CI com selo, política de issues, `CHANGELOG`. — 🟡 README, CONTRIBUTING e CHANGELOG escritos. **Falta (decisão sua):** nome definitivo, licença, repositório aberto/remoto, selo de CI, política de issues, GIFs.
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
