# ADR 0015 — Contrato do quadro

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 0B.4, 3.1, 3.3, F1.x
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

A ordem das fases, os pontos em que `Commands` são aplicados, a semântica de pausa e a ordem de notificações definem o comportamento de todo o jogo e de todos os testes.

## Decisão

**Por quadro de render:**

1. O relógio (injetável) entrega o delta; o acumulador gera **N passos fixos** (padrão 60 Hz). Acima de **`maxPhysicsStepsPerFrame` = 8** o excedente é **descartado**; `jitterFix` 0,5; o delta entregue a `update` é suavizado.
2. **Para cada passo fixo:** descarregar input → `prev := curr` dos transforms movidos → entregar os **contatos do passo anterior** → sistemas `fixedUpdate` (ordem: prioridade, depois ordem da árvore) → flush de `Commands` → timers e tweens do modo físico → destruições adiadas → **passo do servidor de física** (simula *depois* do código do jogo).
3. **`update`** dos sistemas → flush → troca de cena pendente → timers e tweens do modo ocioso → destruições adiadas → snapshot do `World` → render.

**Regras:**
- **Pontos de flush de `Commands`:** o fim de cada fase listada acima; nunca no meio de uma consulta.
- **Pausa** desliga também a física para todos, inclusive entidades `always` (que continuam recebendo `fixedUpdate`, mas não são simuladas).
- **Ordem de ciclo de vida:** `enter` do pai para os filhos; `ready` dos filhos para o pai, **uma só vez**; `exit` em ordem reversa.
- **Mutar a hierarquia durante a propagação é erro** (pré-condição, não falha silenciosa).
- `destroy` é adiado e recursivo, e a entidade continua processando até o ponto de flush.
- **Sistemas sensíveis a ordem** (seguir alvo, propagar transform, desenhar) iteram uma **lista pré-ordenada pela árvore** mantida como cache com flag de sujeira; os demais usam `forEach`.
- Interpolação: `prev`/`curr` do transform **local**, interpolados no snapshot e depois compostos com a hierarquia.
- **Testes** usam `World.step(frames:)` com relógio injetado; nunca dependem de display link.

## Alternativas consideradas

- **Ordem de `forEach` do ECS:** simples, mas gera atraso de 1 quadro (câmera atrás do jogador).

## Consequências

Comportamento reprodutível e testável em qualquer plataforma. Exige a lista ordenada e disciplina nos pontos de flush.

## Evidência no Godot

`Main::iteration` (`main/main.cpp:4948-5200`): `max_physics_steps_per_frame = 8` com descarte do excedente (`:2235`, `:4982-4986`), `physics_jitter_fix` (`:2236`), `delta_smoothing` (`:2249`), `MainTimerSync` (`main/main_timer_sync.cpp:349-460`). O servidor de física simula depois de `physics_process` e entrega contatos no início do tick seguinte; `queue_free` roda no fim de cada tick físico e de cada `process` (`scene/main/scene_tree.cpp:640-790`). Pausar a árvore desliga o `PhysicsServer` (`scene_tree.cpp:1150-1157`). `enter_tree` pai→filho, `ready` filho→pai uma vez, `exit` reverso (`scene/main/node.cpp:323-457`); `add_child` bloqueado durante a propagação (`:1721`). Prioridade por instância com desempate pela árvore (`scene/main/node.h:190-196`).

## Como validar

Testes do 0B.4: tabela do quadro em `ECS.md` e testes de ordem com relógio injetado.
