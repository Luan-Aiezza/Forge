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
- **O leitor rejeita literal inteiro acima de ±2⁵³** com erro de caminho ("grave identificadores grandes como string"); literais com `.` ou expoente são `double` e não sofrem a regra (S4, 2026-10-22). O leitor guarda o texto do número e o interpreta como `Int64`, `Double` ou `Float` conforme o campo.

## Alternativas consideradas

- **Números para tudo:** corrompe IDs grandes.
- **JSON5 ou extensões:** quebra ferramentas padrão e o JSON Schema.

## Consequências

Compatível com qualquer ferramenta JSON. Custa um parse explícito dos identificadores.

## Evidência no Godot

O leitor de JSON do Godot lê todo número como `double` (`core/io/json.cpp:393`); `stringify` ordena chaves por padrão (`json.cpp:590`). O `.tscn` evita o problema por ter sintaxe própria (`VariantParser`), que o Forge não terá.

## Como validar

Spike S4 (concluído): `9007199254740992` é aceito e `9007199254740993` rejeitado; string de 63 bits faz ida e volta; `NaN`, `Infinity`, `1e999` são rejeitados.
