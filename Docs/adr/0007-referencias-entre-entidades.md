# ADR 0007 — Referências entre entidades

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.3, 1.6
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

Componentes precisam apontar para outras entidades (alvo da câmera, junta, "seguir"). Em prefabs o alvo pode estar dentro da mesma instância. `NodePath` em propriedades é a maior fonte de bugs de duplicar e reparentar no Godot.

## Decisão

- O registro (ADR 0010) tem o tipo de campo **`EntityRef`**.
- Serialização: o `id` da entidade (`"target": "player"`) ou, dentro de prefab, `{ "instance": "enemy1", "entity": "weapon" }`.
- **Resolução em segunda passada**, depois de criar todas as entidades.
- Duplicar uma subárvore remapeia as referências internas; destruir uma entidade deixa as referências dos outros em estado `MissingRef` com aviso (não crasha).
- O inspetor mostra um seletor de entidade para campos `EntityRef`.

## Alternativas consideradas

- **String livre:** o editor não sabe que é referência e não atualiza ao duplicar ou deletar.

## Consequências

Duplicar, deletar e reparentar mantêm a integridade. O registro precisa do tipo e o validador de uma passada extra.

## Evidência no Godot

Propriedades que referenciam nós são gravadas como `NodePath` e resolvidas depois (`deferred_node_paths`, `packed_scene.cpp:445-465`; `PROPERTY_USAGE_NODE_PATH_FROM_SCENE_ROOT`).

## Como validar

Duplicar uma subárvore com referência interna aponta para a cópia (Gate 1).
