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

**Sistemas:** `protocol System { mutating func update(_ world: inout World, dt: Double) }` e `Schedule` (ordem de inserção). Sistemas são opcionais; funções livres sobre `World` funcionam igual.

## Regras para não perder desempenho

- Componentes são `struct`s pequenas, sem classes nem existenciais dentro.
- Loops quentes novos pegam o buffer uma vez (`withUnsafe[Mutable]BufferPointer`); ver a lição em `SPIKES.md`.
- `spawn`/`destroy` custam ~0,5 µs: não usar para partículas em massa.

## Limites conhecidos (a resolver quando houver necessidade)

- `update`/`forEach` só até 2 componentes. Variações com 3+ entram com parameter packs quando algum sistema pedir.
- Sem hierarquia pai/filho (entra na Fase 3 como componente `Parent` + sistema de transformação). Não haverá API de "nós" (`Node2D`/`addChild`) por ora: a API pública é só ECS (decisão registrada em `PLANO.md`).
- `Entity` não é o ID estável da cena: `ForgeScene` (Fase 1) mantém `ID textual ⇄ Entity`.
- Destruir uma entidade percorre todos os storages (O(tipos de componente)).
