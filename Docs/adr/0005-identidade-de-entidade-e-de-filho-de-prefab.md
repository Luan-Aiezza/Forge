# ADR 0005 — Identidade de entidade e de filho de prefab

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.1, 1.5, 1.6
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O plano prefixava o ID de filho de prefab com o caminho da instância. Reparentar ou renomear a instância mudaria todos os IDs dos filhos e quebraria overrides e referências.

## Decisão

- Cada entidade tem **`id`** (string opaca, única no arquivo, estável, **separada do nome**) e **`name`** (texto de exibição; único entre irmãos, com renomeação automática em colisão).
- IDs gerados automaticamente têm o formato `e_` + 8 caracteres `[a-z0-9]`; IDs escritos à mão (`player`) são válidos.
- **A identidade de filho de prefab é o par `(id da instância, id local da entidade no prefab)`.** Nunca concatenação de caminho. Nos arquivos aparece como `{ "instance": "enemy1", "entity": "weapon" }`.
- Mudar o nome de uma entidade-base **não** muda o `id`, então overrides sobrevivem.

## Alternativas consideradas

- **ID igual ao nome ou ao caminho:** simples, mas frágil.
- **Índice:** quebra ao reordenar.

## Consequências

Overrides e referências sobrevivem a renomear e reparentar. Exige gerar e preservar IDs.

## Evidência no Godot

O Godot dependia de caminho de nó e precisou adicionar `unique_scene_id` para recuperar overrides quando o nome do nó-base muda (`scene/resources/packed_scene.cpp:349-375`, `:427-429`), com o aviso "re-save this scene". Nome duplicado entre irmãos é renomeado automaticamente (`scene/main/node.cpp:1539-1570`).

## Como validar

Renomear o nó-base de um prefab e reparentar uma instância não perdem overrides (Gate 1).
