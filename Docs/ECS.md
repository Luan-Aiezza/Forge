# ECS do Forge — decisão e uso

**Decisão:** ECS próprio, enxuto, em `ForgeCore` (sem Metal): entidade = handle (índice + geração), um **conjunto esparso** por tipo de componente (array denso + array de donos + array esparso), `World` como `struct` com copy-on-write.

## Por que assim

| Critério | Escolha | Alternativa descartada |
|---|---|---|
| Serialização da cena | componentes são `struct`s independentes, 1 storage por tipo → mapeia 1:1 para `components: {…}` do `.forge.json` | Archetypes: a identidade do componente muda de tabela ao adicionar/remover, complicando o editor (que adiciona/remove componentes o tempo todo) |
| Render em outra thread | `World` é valor: `let snapshot = world` é O(1) e imutável; o COW só copia o storage que a simulação escrever | Mundo como `class` + locks |
| Swift 6 | `Component: Sendable`; `World` é `@unchecked Sendable` justificado pelo isKnownUniquelyReferenced antes de toda escrita | Actor para o mundo (serializa tudo, ruim para loops quentes) |
| Desempenho | ~2 ns/entidade em `update` (ver `SPIKES.md`) | Biblioteca externa (dependência, e não controlamos a semântica de snapshot) |
| Tamanho | ~300 linhas | — |

Trade-off aceito: consultas com 2+ componentes iteram o menor conjunto e fazem lookup no outro (O(1) por entidade). Um archetype seria mais rápido
em consultas largas e mais lento em mudanças estruturais. Se um jogo real mostrar o contrário, isso é trocável atrás da API de `World`.

## API

```swift
struct Position: Component { var x, y: Float }
struct Velocity: Component { var dx, dy: Float }

var world = World()
let e = world.spawn(Position(x: 0, y: 0), Velocity(dx: 1, dy: 0))   // pacote de componentes
world.insert(Health(hp: 3), to: e)
world[e, Position.self]            // Position?  (atribuir nil remove)
world.remove(Velocity.self, from: e)
world.destroy(e)                   // handles antigos viram inválidos (geração)

world.update(Position.self, Velocity.self) { entity, p, v in p.x += v.dx * dt }   // inout
world.forEach(Position.self) { entity, p in … }                                   // leitura

let snapshot = world               // O(1); passar ao render
```

**Mudanças estruturais durante iteração** (criar/destruir/adicionar/remover dentro de `update`/`forEach`) violam a exclusividade de acesso. Use `Commands`:

```swift
var cmds = Commands()
world.forEach(Health.self) { e, h in if h.hp <= 0 { cmds.destroy(e) } }
cmds.apply(to: &world)
```

**Sistemas:** `protocol System { mutating func update(_ world: inout World, _ context: inout SystemContext) }`. O `SystemContext` traz `dt` (já multiplicado por `timeScale`), `unscaledDt`, a fase, o estágio, `isPaused`, o número do quadro e o `commands` do estágio. Um `Schedule` ordena os sistemas por **(prioridade, ordem de inserção)**; cada sistema declara o estágio (`main` ou `late`) e o `ProcessMode` (`pausable`, `always`, `whenPaused`). Funções livres sobre `World` continuam valendo para quem não precisa de sistemas.

## Regras para não perder desempenho

- Componentes são `struct`s pequenas, sem classes nem existenciais dentro.
- Loops quentes novos pegam o buffer uma vez (`withUnsafe[Mutable]BufferPointer`); ver a lição em `SPIKES.md`.
- `spawn`/`destroy` custam ~0,5 µs: não usar para partículas em massa.

## O quadro do Forge

Contrato do ADR 0015, implementado em `Simulation`, `FixedStepClock`, `Schedule`, `Commands` e `Hierarchy.swift`. Derivado de `Main::iteration` e `SceneTree` do Godot 4.8-dev (commit `c016f22009`).

### Relógio de passo fixo

`FixedStepClock` converte o tempo real de cada quadro em **N passos fixos** (60 Hz por padrão). É um port de `MainTimerSync::advance_core` e `advance_checked` (`main/main_timer_sync.cpp`): um histórico dos últimos 12 quadros mantém o número de passos por quadro **constante** quando o tempo oscila (uma tela de 144 Hz com física a 60 Hz dá 0 ou 1 passo, nunca alterna 1, 2, 1, 2). Parâmetros e padrões iguais aos do Godot:

| Parâmetro | Padrão | Efeito |
|---|---|---|
| `physicsTicksPerSecond` | 60 | duração do passo fixo |
| `maxPhysicsStepsPerFrame` | 8 | acima disso o excedente é **descartado** |
| `jitterFix` | 0,5 | fração de um passo que o relógio pode ultrapassar antes de mudar o número de passos |
| `fixedFramesPerSecond` | `nil` | modo determinístico (`--fixed-fps`): ignora o tempo real e nunca descarta |

- **Descarte:** `process_step -= (passos - máximo) · passo` e `passos = máximo`. O tempo é perdido de propósito; não há espiral de recuperação (`main.cpp:4982`). O `update` recebe o passo **reduzido** (`processStep`); o render recebe o **cheio** (`rawProcessStep`).
- **`timeScale`** multiplica o `dt` entregue aos sistemas e **não** muda a taxa de passos fixos.
- **Não portado:** o `DeltaSmoother` do Godot, que estima a taxa de atualização da tela a partir de intervalos de relógio. No Apple o `CADisplayLink` já entrega timestamps do vsync; se será preciso, o spike S2 decide.
- Entradas inválidas são saneadas: `NaN`, infinito e negativos viram 0; atrasos acima de 1 hora são limitados a 1 hora.

### Ordem do quadro

```
advance(realDelta):
  FixedStepClock → N passos fixos + 1 update
  para cada passo fixo:
    onFixedPrepare            input · prev := curr dos transforms · contatos do passo anterior
    fixedUpdate / main        sistemas, ordenados por (prioridade, inserção)
      └ flush: operações de Commands (spawn, insert, remove)
    fixedUpdate / late        timers e tweens
      └ flush: operações · depois DESTRUIÇÕES adiadas
    physicsStep               o servidor de física simula DEPOIS do código do jogo (não roda pausado)
  update / main
    └ flush: operações
  onSceneChange               troca de cena pendente
  update / late               timers e tweens
    └ flush: operações · depois DESTRUIÇÕES adiadas
  snapshot do World → render (interpolationFraction, renderStep)
```

- **Pontos de flush:** o fim de cada estágio, nunca no meio de uma consulta. As **destruições** têm fila própria e só rodam no fim do estágio `late`: a entidade continua ativa (e visível aos timers e tweens) até lá, como `queue_free` (`scene_tree.cpp:668,736`).
- **Pausa** (`isPaused`): sistemas `pausable` não rodam; `always` rodam; `whenPaused` só rodam pausados; **o `physicsStep` não roda para ninguém** (o Godot desativa o `PhysicsServer`, `scene_tree.cpp:1150`). Os passos fixos continuam a acontecer.
- **Contatos** chegam no início do passo seguinte (`onFixedPrepare`), porque a física simula depois do código do jogo.
- **Testes** usam `Simulation.step(frames:)`: cada quadro é exatamente 1 passo fixo + 1 `update`, sem tempo real nem display link.

### Hierarquia e ordem de processamento

`Parent` e `ChildOrder` colocam a entidade na árvore; `ChildOrder` é a posição entre os irmãos (raízes também têm). Entidades sem `ChildOrder` ficam **fora** da árvore.

- `setParent(_:to:at:)` custa O(irmãos); `children(of:)` devolve os filhos na ordem; `treeOrder()` devolve a **pré-ordem** (pai antes dos filhos, irmãos na ordem), mantida em cache e refeita só quando a hierarquia muda por fora de `setParent`.
- Por que existe: no Godot a ordem de processamento é por instância (prioridade, depois ordem da árvore). Um `forEach` sobre o armazenamento esparso **não** respeita isso e gera atraso de 1 quadro (câmera atrás do jogador). Sistemas que dependem de ordem (seguir alvo, propagar transform, desenhar) iteram `treeOrder()`.
- `destroy` é **recursivo**: destrói a subárvore, filhos antes do pai (como `queue_free`).
- `enterTree(_:enter:ready:)`: `enter` em **pré-ordem**, `ready` em **pós-ordem** e **uma única vez** por entidade (marcador `Ready`). A hierarquia fica **travada** durante os callbacks: `setParent` e `destroy` de entidade da árvore viram erro de programação (`precondition`), como `add_child` com o pai ocupado (`node.cpp:1721`).
- Não há ciclos: `setParent` faz `precondition` contra `newParent` descendente do filho.

### Limites e garantias

- Máximo de entidades: `World.maxEntities` = `Int32.max` (o índice esparso é `Int32`); `spawn` faz `precondition`.
- `World` é um valor; copiar é O(1). Escrever num snapshot ou no original nunca afeta o outro (copy-on-write por tipo de componente). Leituras de snapshots em outras threads passam no Thread Sanitizer.

### Como o ECS é testado

- **Modelo de referência:** 40 sementes × 1.500 operações aleatórias (spawn, destroy, handle morto, insert, remove, `update` em massa, snapshots) comparadas a um dicionário simples; 30 sementes × 600 operações de hierarquia (criar, reparentar, reordenar, destruir em cascata, invalidar o cache) comparadas a uma árvore simples.
- **Mutantes:** defeitos injetados de propósito (geração que não incrementa, índice esparso desatualizado, ordem de irmãos ignorando o índice, raiz que não sai do cache) são todos detectados. Isso mostrou que a primeira versão do teste de hierarquia **não** exercitava a reconstrução do cache; a operação que o invalida foi acrescentada.
- **Contrato:** ordem das fases, pausa, destruição adiada, `timeScale`, prioridade, determinismo, descarte de engasgo.

## Limites conhecidos (a resolver quando houver necessidade)

- `update`/`forEach` só até 2 componentes. Variações com 3+ entram com parameter packs quando algum sistema pedir.
- **Não haverá API de "nós"** (`Node2D`/`addChild`) por ora: a API pública é só ECS (decisão em `PLANO.md`).
- `Entity` não é o ID estável da cena: `ForgeScene` (Fase 1) mantém `ID textual ⇄ Entity` (ADR 0005).
- `ProcessMode` existe por **sistema**; por entidade (herdado pela árvore, com cache) entra na etapa 3.1.
- `physicsStep`, `onFixedPrepare` e `onSceneChange` são ganchos: a física (Onda 1), a interpolação (F1.02) e o `SceneManager` (3.7) os preenchem.
- Timers e tweens ainda não existem; o estágio `late` já reserva o lugar deles.
- `setParent` e `destroy` na árvore atualizam o cache de forma incremental, mas mudar `Parent`/`ChildOrder` por fora da API (`insert`/`remove`) obriga a uma reconstrução O(n) na próxima leitura.
- Destruir uma entidade percorre todos os storages (O(tipos de componente)).
