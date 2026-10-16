# ADR 0004 — Sub-recursos embutidos e externos

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.0, 1.3, 2.x, F2.x, F5.x
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

SpriteFrames, AnimationClip, TileSet, Curve, Gradient e formas de colisão compartilhadas são objetos complexos referenciados por várias entidades. Se o schema v1 não previr isso, as Ondas 2, 4 e 5 forçam um schema v2.

## Decisão

Um recurso pode ser **embutido** na cena ou **externo** (outro arquivo), com a mesma sintaxe de referência:

```json
"resources": { "SpriteFrames_a8k2p": { "type": "SpriteFrames", "data": { } } },
"entities": [ { "id": "hero", "components": { "animatedSprite": { "frames": { "local": "SpriteFrames_a8k2p" } } } } ]
```

- Embutido: `{ "local": "<idLocal>" }`. Externo: `AssetRef` (ADR 0001).
- **IDs locais:** `<Tipo>_<5 caracteres>`, únicos no arquivo, **persistidos pelo modelo e nunca recalculados ao salvar** (senão cada salvamento gera diff).
- Operações do editor: "tornar único" (copiar) e "salvar como arquivo" (promover a externo).
- Componentes são valores; só campos declarados como "recurso" no registro (ADR 0010) aceitam referência `local` ou externa.

## Alternativas consideradas

- **Sempre externo:** arquivos demais para dados pequenos.
- **Sempre embutido:** impede compartilhar entre cenas.

## Consequências

Um único mecanismo cobre os dois usos. Custa a regra de ID local persistido.

## Evidência no Godot

O `.tscn` mistura `[sub_resource id="Gradient_x9k2p"]` e `[ext_resource id="1_abc12"]` com a mesma forma de referência (`SubResource("id")` × `ExtResource("id")`). O editor memoriza o ID por caminho (`ResourceCache::resource_path_cache`, `core/io/resource.h:203`) para que salvar de novo não mude os IDs (`resource_format_text.cpp:1925-1960`).

## Como validar

Salvar duas vezes seguidas produz arquivos idênticos; promover recurso embutido a externo preserva as referências.
