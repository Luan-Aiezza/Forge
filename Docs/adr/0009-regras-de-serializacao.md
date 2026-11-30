# ADR 0009 — Regras de serialização

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.2, 1.10
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O objetivo é que mudar um campo toque uma linha no git e que ler→gravar→ler seja idêntico byte a byte. "Precisão fixa" (do plano original) perde dados e gera lixo.

## Decisão

- **Omitir valores padrão.** Campo igual ao default do registro não é gravado (diff mínimo; campo novo com default não reescreve cenas antigas).
- **Ordem das chaves** = ordem de declaração no registro (`name` e `type` antes do resto), não alfabética.
- **Folha inline (decidido no S4, 2026-10-22):** vetores, cores, `AssetRef`, `EntityRef` e qualquer campo marcado como folha **no registro de componentes** ficam sempre numa linha; objetos/arrays desconhecidos ficam numa linha **se contiverem só escalares e no máximo 4 elementos**. **A regra não depende do comprimento do texto** (a regra "≤ 80 caracteres" foi descartada: alongar um caminho em 25 caracteres reflui 4,5 linhas em média, contra 2). `[]` e `{}` vazios são sempre inline. O resto: um campo por linha, indentação de 2 espaços.
- **Números:** a menor representação decimal que faz ida e volta exata (a de `description` do Swift, confirmada contra um oráculo de força bruta em 150 mil `Float` e 150 mil `Double` aleatórios); campos `Float` são gravados como `Float` (`0.1`, não `0.10000000149011612`) e **lidos direto do texto** (`Float("0.1")`, nunca `Float(Double(...))`: os dois diferem em ~40 % dos textos de 17 dígitos no ponto médio de dois floats); `-0` vira `0`; sem `NaN`/`Inf` (ADR 0002). **Notação:** fixa para 10⁻⁴ ≤ |v| < 10¹⁵ (`123.456`, `0.0001`, `100000000000000`) e científica fora disso, sem `+` e sem zeros no expoente (`1e-5`, `1.5e16`); inteiros do tipo inteiro são sempre gravados por extenso. O leitor guarda o **texto** do número; a escrita reformata (`1.0` → `1`, `1E+2` → `100`).
- **Leitor estrito:** sem comentário, vírgula final, zero à esquerda, BOM, chave repetida (nem NFC × NFD: o `String` do Swift as trata como iguais), substituto UTF-16 solto, caractere de controle sem escape, UTF-8 inválido; aninhamento máximo de 256; erros com **caminho, linha e coluna** (`$.entities[0].pos[2]`).
- **Escapes mínimos e fixos:** `\" \\ \b \f \n \r \t`; o resto de U+0000–U+001F como `\u00xx` em minúsculas; `/`, DEL e U+2028/2029 saem como estão.
- Cores em `[r, g, b, a]` de 0 a 1, sRGB, não pré-multiplicadas (ADR 0013); ângulos em radianos (ADR 0014).
- LF, sem espaços no fim, uma quebra de linha final, UTF-8 NFC.
- **Mudar o default de um campo é mudança incompatível:** exige subir a versão do componente e uma migração (ADR 0010).

## Alternativas consideradas

- **Gravar tudo sempre:** simples, mas cada campo novo reescreve todas as cenas.
- **Ordem alfabética:** determinística, mas separa campos relacionados.

## Consequências

Diffs mínimos e compatibilidade para frente. Custa disciplina com defaults.

## Evidência no Godot

O `.tscn` grava uma propriedade por linha, na ordem de declaração da classe, **omite o que é igual ao default** e o objeto nulo (`resource_format_text.cpp:2060-2122`). Números: `-0` vira `0`, `float` de 32 bits é impresso como `float`, notação que faz ida e volta exata (`core/variant/variant_parser.cpp:1853-1872`), com `grisu2` (que **não** garante o menor número de dígitos) e uma heurística por valor (um `double` igual ao seu `float` é impresso como `float`); notação fixa para 10⁻⁴ ≤ |v| < 10¹⁵ (`thirdparty/grisu2/grisu2.h:926-927`). O `JSON.stringify` do Godot, ao contrário, usa 14 casas e perde precisão salvo `full_precision`. O Forge usa campos tipados em vez da heurística.

## Como validar

Spike S4 (`SPIKES.md`): 34 testes, ida e volta byte a byte de documentos aleatórios em 5 políticas, 6 mutantes detectados; mudar 1 campo numérico, inteiro ou string = 1 linha trocada no diff.
