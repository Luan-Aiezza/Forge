# ADR 0009 — Regras de serialização

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 1.2, 1.10
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

O objetivo é que mudar um campo toque uma linha no git e que ler→gravar→ler seja idêntico byte a byte. "Precisão fixa" (do plano original) perde dados e gera lixo.

## Decisão

- **Omitir valores padrão.** Campo igual ao default do registro não é gravado (diff mínimo; campo novo com default não reescreve cenas antigas).
- **Ordem das chaves** = ordem de declaração no registro (`name` e `type` antes do resto), não alfabética.
- **Folha inline:** vetores, cores, `AssetRef`, `EntityRef` e objetos pequenos (≤ 80 caracteres) ficam numa linha. O resto: um campo por linha, indentação de 2 espaços.
- **Números:** a menor representação decimal que faz ida e volta exata; campos `Float` são gravados como `Float` (sem lixo de `Double`); `-0` vira `0`; sem `NaN`/`Inf` (ADR 0002).
- Cores em `[r, g, b, a]` de 0 a 1, sRGB, não pré-multiplicadas (ADR 0013); ângulos em radianos (ADR 0014).
- LF, sem espaços no fim, uma quebra de linha final, UTF-8 NFC.
- **Mudar o default de um campo é mudança incompatível:** exige subir a versão do componente e uma migração (ADR 0010).

## Alternativas consideradas

- **Gravar tudo sempre:** simples, mas cada campo novo reescreve todas as cenas.
- **Ordem alfabética:** determinística, mas separa campos relacionados.

## Consequências

Diffs mínimos e compatibilidade para frente. Custa disciplina com defaults.

## Evidência no Godot

O `.tscn` grava uma propriedade por linha, na ordem de declaração da classe, **omite o que é igual ao default** e o objeto nulo (`resource_format_text.cpp:2060-2122`). Números: `-0` vira `0`, `float` de 32 bits é impresso como `float`, notação que faz ida e volta exata (`core/variant/variant_parser.cpp:1853-1872`).

## Como validar

Spike S4 e testes de ida e volta byte a byte; mudar 1 campo = 1 linha no diff.
