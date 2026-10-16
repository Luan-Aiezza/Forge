# ADR 0003 — Envelope único para cena, recurso e projeto

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.0, 1.1, 1.12
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O catálogo propunha `.forge.json` para cenas e `.forge.res.json` para recursos (SpriteFrames, TileSet, curvas). Dois schemas duplicam loader, cache, UID e verificação de dependências.

## Decisão

Todo arquivo do Forge tem **o mesmo envelope**, com o cabeçalho nas primeiras chaves (para o editor identificar o tipo sem ler o arquivo todo):

```json
{
  "kind": "scene",
  "version": 1,
  "uid": "uid://q8d2m5v1ra",
  "name": "Level1",
  "dependencies": [ { "uid": "uid://k3m9x2q7w4", "path": "art/hero.png" } ],
  "resources": { },
  "entities": [ ]
}
```

- `kind`: `scene` | `resource` | `project`. **Prefab é uma cena.**
- Extensão única `.forge.json`. Cena e recurso diferem só no corpo (`entities` × `data`).
- `dependencies` fica no topo: permite listar dependências lendo só o cabeçalho e disparar cargas em paralelo.
- `version` é a versão do envelope; cada componente tem a sua (ADR 0010).

## Alternativas consideradas

- **Dois schemas e extensões:** mais simples de filtrar por extensão, mas duplica toda a infraestrutura.

## Consequências

Um loader, um cache, um mecanismo de UID, um verificador de dependências. O editor filtra por `kind` lendo o cabeçalho.

## Evidência no Godot

`.tscn` e `.tres` são o mesmo formato com cabeçalhos diferentes (`[gd_scene]` × `[gd_resource]`); `PackedScene` é um `Resource` (`resource_format_text.cpp:1912-1920`). Os `ext_resource` ficam no topo, o que permite `get_dependencies` só com o cabeçalho e cargas em paralelo (`:505-520`, `:1003`).

## Como validar

Prefab carregado como cena; `forge validate` lista dependências sem parsear o corpo.
