# ADR 0006 — Ordem de irmãos

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.1, 1.6, 3.1
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

A ordem entre irmãos define a ordem de desenho (desempate de Z), de processamento e dos resultados de consulta por grupo. O ECS não tem ordem.

## Decisão

- `entities` é uma **lista plana em pré-ordem**: o pai vem antes dos filhos e os **irmãos aparecem na ordem em que valem**. Reordenar é mover uma linha.
- A hierarquia é expressa pelo campo `parent` (id), não por aninhamento: cada entidade ocupa um bloco contíguo e o diff de reparentar toca poucas linhas.
- Em execução, o componente `ChildOrder` guarda a posição entre irmãos; mover filho é uma operação de comando (ADR 0012).
- Teste obrigatório: **ida e volta preserva a ordem**.

## Alternativas consideradas

- **Aninhar `children` no JSON:** a ordem fica óbvia, mas reparentar vira um diff grande.
- **Índice `order` por entidade:** rearranjar reescreve várias linhas.

## Consequências

Ordem determinística em desenho, processamento e diff. A leitura precisa validar que o pai vem antes dos filhos.

## Evidência no Godot

A ordem da árvore é o contrato de tudo: `Node::is_greater_than`, `move_child` e o desempate de processamento (`scene/main/node.h:190-196`) e de desenho (DFS em `servers/rendering/renderer_canvas_cull.cpp`). O `.tscn` lista os nós em pré-ordem e só grava o índice quando necessário (`packed_scene.cpp:890-900`).

## Como validar

Gate 1: ordem de irmãos preservada em ida e volta.
