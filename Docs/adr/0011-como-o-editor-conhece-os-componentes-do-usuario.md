# ADR 0011 — Como o editor conhece os componentes do usuário

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.10, E.4
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O editor é um app separado; os tipos `Component` do jogo só existem no código compilado do jogo. Sem um canal, o inspetor não vê os componentes do usuário. **Nenhum documento cobria isso.**

## Decisão

- O jogo exporta seu registro com **`forge export-schema`** para `.forge/schema.json` (nomes, versões, campos, tipos, defaults, dicas, `usage`). Um passo de build (plugin SwiftPM) mantém o arquivo atualizado.
- O editor lê o schema do projeto aberto e **recarrega ao mudar**.
- Para o live edit, o binário do jogo aceita **`--schema-host`**: responde ao editor, por socket, o registro em tempo real.
- Componentes presentes na cena e ausentes do schema aparecem **somente leitura**, com o JSON cru preservado.

## Alternativas consideradas

- **Carregar `.dylib` ou framework do jogo no editor:** frágil com a ABI do Swift 6.
- **Editor sem componentes do usuário:** inviabiliza o produto.

## Consequências

`export-schema` passa a ser pré-requisito do editor (não uma "ferramenta" da etapa 1.10 final). O schema é um contrato versionado.

## Evidência no Godot

No Godot o editor e o jogo são o mesmo binário e compartilham o `ClassDB`; não há equivalente. É uma decisão específica do Forge.

## Como validar

Gate 3E: um componente definido só no app do jogo aparece no inspetor.
