# ADR 0001 — Referência de asset: UID e caminho juntos

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.0, 1.3b, 3.4
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

A cena precisa apontar para texturas, áudios, prefabs e outras cenas. Se apontar só por caminho, renomear ou mover um arquivo quebra todas as cenas que o usam. O plano original fixava `"texture":"hero.png"` e deixava o UID (RES-04) para a Onda 5, o que obrigaria a migrar todas as cenas depois.

## Decisão

Toda referência a asset é um valor `AssetRef` com **UID e caminho**:

```json
"texture": { "uid": "uid://k3m9x2q7w4", "path": "art/hero.png" }
```

- `path`: relativo à **raiz do projeto** (a pasta com `forge.project.json`), separador `/`, sem `..`, sem barra inicial, normalizado em NFC.
- `uid`: texto opaco `uid://` + 10 caracteres `[a-z0-9]` (≈ 51 bits aleatórios), **sempre string** (ADR 0002).
- **Resolução:** tenta o UID; se falhar, usa o caminho e emite aviso; se ambos falharem, `MissingAsset` (modo tolerante) ou erro (modo estrito).
- **Onde o UID mora:** assets importados (imagens, áudio) no arquivo lateral de importação (`hero.png.forgeimport`, etapa 3.4b); cenas e recursos no próprio envelope (ADR 0003). Copiar um arquivo com UID gera aviso de UID duplicado e sorteia um novo.
- Escrita à mão: `uid` é opcional; `forge fmt` o preenche.
- O mapa UID→caminho é um **cache derivado**, reconstruível por varredura (fora do git).

## Alternativas consideradas

- **Só caminho:** simples e legível, mas quebra ao mover ou renomear.
- **Só UID:** estável, mas ilegível e com diff ruim.

## Consequências

Renomear ou mover assets não quebra cenas. Custa um arquivo lateral por asset e uma varredura para o cache. O `forge validate` precisa de um `AssetResolver` (etapa 1.3b).

## Evidência no Godot

O Godot guarda `uid` **e** `path` em toda referência externa; se o UID não resolve, cai no caminho com aviso (`scene/resources/resource_format_text.cpp:478-505`). O UID é um inteiro de 63 bits em base 34 (`core/io/resource_uid.cpp:38-80`) e mora no cabeçalho da cena, no `.import` e num arquivo `.uid` lateral (`core/io/resource_loader.cpp:123`). O mapa UID→caminho é cache reconstruível (`.godot/uid_cache.bin`).

## Como validar

Renomear o nó-base de um prefab e mover uma textura não perdem referências (Gate 1).
