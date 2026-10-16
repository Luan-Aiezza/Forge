# ADR 0008 — Overrides de prefab e herança de cena

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.5 (absorve F5.14)
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

Instanciar um prefab com modificações e herdar uma cena de outra são o mesmo problema. Projetar só o primeiro obriga a refazer o modelo para o segundo.

## Decisão

Uma instância é uma entidade com `prefab` e uma lista ordenada de **operações** aplicadas sobre a cena-base:

```json
{ "id": "enemy1", "prefab": { "uid": "uid://…", "path": "enemies/slime.forge.json" },
  "overrides": [
    { "op": "set", "target": { "entity": "body" }, "path": "sprite.tint", "value": [1, 0.4, 0.4, 1] },
    { "op": "addComponent", "target": { "entity": "body" }, "component": "health", "value": { "max": 5 } },
    { "op": "removeComponent", "target": { "entity": "weapon" }, "component": "damage" },
    { "op": "addEntity", "parent": { "entity": "body" }, "entity": { } },
    { "op": "removeEntity", "target": { "entity": "shield" } },
    { "op": "reorder", "target": { "entity": "weapon" }, "index": 0 }
  ] }
```

- Operações: `set`, `addComponent`, `removeComponent`, `addEntity`, `removeEntity` (**remoção explícita**), `reorder`, `setTags`.
- **Herança:** uma cena pode declarar `"base": AssetRef`; é a mesma máquina (a base é a primeira camada da pilha).
- O estado final é o **delta contra a pilha de estados** (instância sobre prefab sobre base). Ao salvar, o editor grava só o que difere da pilha.
- Ciclo de prefabs, profundidade máxima e alvo de override ausente são **erros com caminho**; `MissingEntity` e `MissingPrefab` preservam os dados no modo tolerante.
- Instanciar em runtime (`Prefab.instantiate`) e `clone` usam a mesma implementação.

## Alternativas consideradas

- **Copiar o JSON do prefab para a instância:** perde o vínculo com mudanças da base.
- **Só `set`:** não cobre o que o editor faz.

## Consequências

Um modelo cobre overrides, herança, runtime e clone. A remoção explícita é melhor que a do Godot (que só registra por ausência).

## Evidência no Godot

Herança e instanciar são o mesmo mecanismo no `SceneState`: o nó `TYPE_INSTANTIATED` reutiliza o nó existente e aplica só as propriedades listadas (`packed_scene.cpp:296-382`); ao salvar calcula o delta contra a pilha (`states_stack`, `:908`, `:1049-1065`); grupos e índice de irmão também são delta (`:890-900`, `:1079-1100`). Nós removidos de uma instância não são registrados e o Godot avisa `has vanished` (`:378-381`).

## Como validar

Gate 1: ciclo, alvo ausente e nó-base renomeado tratados; herança de dois níveis passa nos mesmos testes.
