# ADR 0012 — Modelo de edição: SceneFile e comandos

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.1, 1.8, 1.11, E.5, E.7
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O Godot edita a árvore de nós viva. O `World` do Forge perde, ao salvar, prefabs, overrides, ordem de irmãos, componentes desconhecidos e metadados de editor; "salvar World como cena" não é ida e volta.

## Decisão

- **O documento do editor é o `SceneFile`** (valor com API de mutação e índice por ID). O `World` é uma **projeção** mantida por aplicação incremental dos mesmos comandos.
- **`EditCommand`** é um enum `Codable`, `Sendable`, **inversível e serializável**: `setField`, `addComponent`, `removeComponent`, `spawn`, `destroy` (com a subárvore salva), `reparent`, `reorder`, `batch`. Aplicável ao `SceneFile` e ao `World` por um protocolo `EditTarget`.
- **Desfazer e refazer** = pilha de comandos por documento; arrastes agrupam por (alvo, campo) numa janela de 800 ms.
- **Live edit** = o mesmo comando serializado e enviado ao jogo (protocolo com `protocolVersion`).
- **`diff(a, b) -> [EditCommand]`** serve para recarregar após mudança externa e como fallback.
- `World` → `SceneFile` existe só como *snapshot de jogo* (sem autoria), com as perdas documentadas.
- O schema reserva um bloco `"editor"` (guias, trava, agrupamento) preservado pelo jogo.

## Alternativas consideradas

- **Editar o World:** um modelo só, mas perde informação de autoria.
- **Diff de cena inteira no live edit:** caro e perde a granularidade de arraste.

## Consequências

Preserva tudo que o arquivo tem e dá undo, live edit e recarga com o mesmo vocabulário. Dois modelos para manter.

## Evidência no Godot

O live edit do Godot é um fluxo de mensagens por operação (`live_node_prop`, `live_create_node`, `live_reparent_node`…) endereçadas por caminho, **geradas pelo desfazer e refazer** (`UndoRedo::set_property_notify_callback`, `editor/debugger/editor_debugger_node.cpp:257`; `scene/debugger/scene_debugger.cpp`), sem versão de protocolo. O `UndoRedo` agrupa com `MERGE_ENDS` e janela de 800 ms (`core/object/undo_redo.cpp:94-130`) e tem só ≈ 1,2 mil linhas.

## Como validar

Spike S7; Gate 3E: editar no editor reflete no jogo em < 200 ms.
