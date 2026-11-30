# ADR 0013 — Espaço de cor e formato de pixel

- **Status:** Proposta (2026-10-16). Aguarda aprovação do mantenedor no Gate 0.
- **Etapas afetadas:** 3.2, 3.5
- **Referência de comportamento:** Godot 4.8-dev, commit `c016f22009`

## Contexto

Difícil de reverter depois que existem shaders, texturas e golden images.

## Decisão

- **Padrão (paridade com o Godot 2D):** alvo `bgra8Unorm`; cores em valores **sRGB**; mistura (blend) **no espaço sRGB** (não linear); texturas carregadas como `rgba8Unorm` (sem conversão de gama na amostragem); alpha **reto** (não pré-multiplicado) com `SourceAlpha`/`OneMinusSourceAlpha`.
- **Importação:** `fixAlphaBorder` **ligado por padrão** (dilata a cor sob pixels transparentes para evitar halos na filtragem); `premultiplyAlpha` opcional por asset.
- **Modo HDR (futuro, opt-in):** alvo `rgba16Float`, cálculo em espaço linear e conversão na apresentação (equivalente a `use_hdr_2d`). A API de cor tem conversões explícitas `srgb` e `linear`.
- Em arquivos, cores são `[r, g, b, a]` de 0 a 1 em sRGB, não pré-multiplicadas.

## Alternativas consideradas

- **Linear desde o início:** correto fisicamente, mas diverge do que um jogo 2D do Godot mostra (fades e transparências ficam diferentes).

## Consequências

Aparência idêntica à do Godot por padrão. O caminho linear e HDR fica aberto sem refazer a API.

## Evidência no Godot

`use_hdr_2d` é `false` por padrão: o 2D usa framebuffer de 8 bits e mistura sem linearizar; só com HDR liga `use_linear_colors` (`doc/classes/Viewport.xml:470`; `servers/rendering/renderer_rd/renderer_canvas_render_rd.cpp:672,2357`). Texturas 2D usam `R8G8B8A8_UNORM` (`servers/rendering/renderer_rd/storage_rd/texture_storage.cpp:89`). `process/fix_alpha_border` é `true` no preset 2D (`editor/import/resource_importer_texture.cpp:288`).

## Como validar

S1 e as golden images comparam um fade conhecido com a saída do Godot.


## Validação (spike S1, 2026-10-20)

Confirmada por medição (`Docs/SPIKES.md`, S1). Disco vermelho sobre transparente com RGB preto, ampliado 3,7× com filtro linear sobre branco: R mínimo **191** sem correção (a conta analítica dá 191), **255** com `fixAlphaBorder` e **255** com alfa pré-multiplicado. Entre tiles de um atlas, sem gutter o filtro linear vaza 33% do tile vizinho (85/255) e com 1 pixel de gutter replicado não vaza (0): atlas e tilemaps passam a ter **gutter de 1 pixel por padrão**.
