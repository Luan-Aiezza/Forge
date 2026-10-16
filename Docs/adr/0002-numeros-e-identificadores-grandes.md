# ADR 0002 — Números e identificadores grandes

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.2
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

JSON não distingue inteiro de ponto flutuante e a maioria dos leitores (JavaScript, `jq`, Python com `float`) converte tudo para `double`, perdendo inteiros acima de 2⁵³. UIDs e IDs de 63 bits seriam corrompidos.

## Decisão

- **UIDs, IDs numéricos e qualquer inteiro que possa passar de 2⁵³ são gravados como string.**
- Números comuns seguem a ADR 0009 (menor representação exata).
- `NaN`, `+Inf` e `-Inf` **não são permitidos** em arquivos; o escritor falha e o leitor rejeita com erro de caminho.
- Inteiros pequenos (contagens, índices) continuam números JSON.

## Alternativas consideradas

- **Números para tudo:** corrompe IDs grandes.
- **JSON5 ou extensões:** quebra ferramentas padrão e o JSON Schema.

## Consequências

Compatível com qualquer ferramenta JSON. Custa um parse explícito dos identificadores.

## Evidência no Godot

O leitor de JSON do Godot lê todo número como `double` (`core/io/json.cpp:393`); `stringify` ordena chaves por padrão (`json.cpp:590`). O `.tscn` evita o problema por ter sintaxe própria (`VariantParser`), que o Forge não terá.

## Como validar

Teste de ida e volta com inteiros > 2⁵³ e rejeição de `NaN`/`Inf` (spike S4).
