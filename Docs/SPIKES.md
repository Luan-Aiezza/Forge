# Spikes da Fase 0

## Metal: sprites com instancing (`MetalSpike`)

1 draw call, quads coloridos com blending alpha, 1920×1080 offscreen, 300 quadros (10 de aquecimento descartados),
posições atualizadas na CPU e copiadas para um buffer compartilhado a cada quadro. Apple M4, build release.

| Sprites | GPU média | GPU p99 | Quadro total médio (CPU+GPU) | p99 |
|---|---|---|---|---|
| 10 000 | 0,35 ms | 0,57 ms | 0,87 ms | 5,0 ms |
| 100 000 | 1,91 ms | 2,85 ms | 2,44 ms | 4,5 ms |

**Conclusão:** 10 mil sprites usam ~2% do orçamento de 16,6 ms (60 fps) e ~4% de 8,3 ms (120 fps). A meta da Fase 3 é folgada.
Instancing com buffer simples basta; não é preciso otimização antecipada (indirect command buffers, GPU-driven etc.).
O p99 de ~5 ms do quadro total é ruído de agendamento ao esperar o `waitUntilCompleted`; no jogo real o loop usa triple buffering.

Limites do spike: sem textura (cor sólida), sem ordenação por z, sem atlas, só Apple M4. Repetir em hardware mais fraco (iPhone, Intel/M1) antes de prometer números.

Reproduzir: `swift build -c release && .build/release/MetalSpike 10000 300`

## ECS (`ECSSpike`)

100 000 entidades com `Position + Velocity + Tag`, 200 quadros, Apple M4, build release.

| Operação | Tempo |
|---|---|
| `update(Position, Velocity)` (100k entidades) | 0,22 ms (~2 ns/entidade) |
| `forEach(Position)` leitura | 0,17 ms |
| Snapshot (`let s = world`) + 1ª escrita (COW de 1 storage) | 0,08 ms |
| `spawn` com 3 componentes | ~550 ns/entidade |
| `destroy` (3 storages) | ~625 ns/entidade |
| `get` pontual | ~42 ns |

**Lição de desempenho:** a 1ª versão do `update` levava 6,8 ms (68 ns/entidade) porque `&storage.dense[i]` numa propriedade de classe
paga checagem de exclusividade e de unicidade do array a cada elemento. Pegar `withUnsafeMutableBufferPointer` uma vez por consulta
reduziu para 0,22 ms (31×). Manter esse padrão em qualquer loop quente novo.

Custos que ficam: criar/destruir entidades é ~0,5 µs (cada componente é um append em 3 arrays), o que serve para spawn por quadro de
centenas de entidades, não de milhões. Se partículas virarem ECS, usar um pool próprio e não `spawn`/`destroy`.

Reproduzir: `swift build -c release && .build/release/ECSSpike 100000 200`

## `.sks`: ver `SKS_MAPPING.md`


## S1 — Sprites com textura, atlas, ordenação e instância de 128 bytes (2026-10-20)

Código descartável em `Sources/ForgeRenderSpike` (renderer, ordenação, atlas de teste, referência em CPU), medições em `Sources/SpriteSpike`, testes em `Tests/ForgeRenderSpikeTests` (29, com GPU contra o oráculo em CPU). Apple M4, release, 1920×1080, sprites de 16×16 com alpha 0,8, em posições aleatórias (≈ 12× de sobreposição média com 100 mil).

**Referência do Godot** (`renderer_canvas_render_rd.h:359`, `shaders/canvas.glsl:194`): instância de 128 bytes com `static_assert`; o vertex shader monta o quad a partir de `dst_rect`/`src_rect`; pixel snap com `floor(v + 0,5)` e `uv += 1e-5`; borda de alfa por `Image::fix_alpha_edges` (raio 4, limiar 20).

### Resultados

| Pergunta | Medida | Conclusão |
|---|---|---|
| A instância de 128 bytes custa mais? | 100k, fragment sólido: **1,71 ms** (o `MetalSpike` de 32 bytes: 1,9 ms). Instância compacta de 48 bytes com textura: 4,17 ms, **igual** à de 128 bytes (4,17) | **Não custa.** O tamanho da instância e a matriz 2×3 são irrelevantes; manter o layout do Godot (já tem os campos de 9-slice, luz e uniformes por instância) |
| Quanto custa a textura? | 10k: 0,47 ms (sólido 0,28). 100k: 4,15 ms (sólido 1,71): a **amostragem de textura** explica toda a diferença para o `MetalSpike` (2,2× em 100k, 1,3× em 10k) | Aceitável: 10k sprites usam 6% de um quadro de 120 fps |
| Filtro e mistura | linear +3%; premultiplicado, rotação: sem diferença | irrelevantes para o custo |
| Topologia do quad | indexado (4 vértices, `0,1,2, 0,2,3`) × 6 vértices: 4,15 × 4,22 ms | igual; **indexado**, como o Godot |
| Ordenação `(camada, z, ordem)` | counting sort × comparação: 1 camada **7× (10k), 13× (100k), 22× (1M)**; 4 camadas 4×, 5,5×, 7×. Custa 0,38 ms (100k, 1 camada) e 0,79 ms (4 camadas) | Counting sort. Com a tabela de postos de camada (a 1ª versão usava dicionário por item e só ganhava 2×) |
| Batching por corridas | 1 textura: 1 draw. **4 texturas intercaladas por z: 7.502 draws, 1,05 → 2,92 ms (10k) e 24,8 ms (100k)** | **Atlas é obrigatório para desempenho.** Reordenar por textura (proibido) só economizaria ≈ 0,45 ms em 10k |
| Tabela de texturas (índice por instância, 1 draw) | 10k: GPU **2,7 ms** (a por estado: 1,1); 100k: 10,3 ms no total (por estado: 24,8) | Índice de textura divergente por fragmento custa na GPU. Só compensa no caso extremo; **fora do caminho padrão** |
| Custo de CPU por quadro | preencher 100k instâncias + encode ≈ 1,4 ms; batching 0,14 ms; ordenar 0,4 ms | ≈ 2 ms para 100k sprites; triple buffering e buffer persistente ficam para a 3.5 |

### Decisões de formato validadas

- **ADR 0013 (alfa reto + `fixAlphaBorder` por padrão): confirmada.** Disco vermelho sobre transparente com RGB preto, ampliado 3,7× com filtro linear sobre branco: **R mínimo 191** sem correção (a conta analítica `255·(0,25 + 0,5)` dá 191), **255** com `fix_alpha_border` e **255** com alfa pré-multiplicado. As duas correções são equivalentes em qualidade; a pré-multiplicada fica opcional.
- **Vazamento entre tiles do atlas:** tile vermelho ao lado de um azul, ampliado 3× com filtro linear: **85/255 de azul** (33%, como a conta prevê) na borda **sem** gutter; **0** com 1 pixel de gutter replicado. Atlas e tilemaps precisam de gutter por padrão (equivale ao `use_texture_padding` do `TileSetAtlasSource`, TIL-22).
- **ADR 0014 (Y para baixo, rotação de +X para +Y): confirmada** por testes de orientação, de rotação e de câmera.
- **Espelhamento:** tamanho negativo em `srcRect` espelha a **geometria**; a origem do `srcRect` continua sendo o canto esquerdo da região (como no Godot).
- **Pixel snap** (`floor(v + 0,5)`, `uv += 1e-5`): posições fracionárias com snap produzem a mesma imagem que a posição inteira correspondente.

### Defeito encontrado pelos testes

A ordem de cantos do Godot `(0,0) (0,1) (1,1) (1,0)` é o **perímetro** do quad: usada como `triangle strip` deixa um corte em V (o Godot a usa com índices `0,1,2, 0,2,3`). Foi pega pelo teste de GPU contra a referência em CPU, antes de qualquer medida. Há agora um teste de cobertura total do retângulo.

### O que muda no plano (etapa 3.5)

- Instância de **128 bytes com o layout do Godot**; quad **indexado**; um draw por corrida, com **deslocamento do buffer por batch** (não `baseInstance`).
- **Counting sort** por `(camada, z, ordem)`, com tabela de postos de camada; **nunca** ordenar por textura.
- **Atlas obrigatório** no desempenho (importador e `forge atlas`, etapa 3.4c) e **gutter de 1 pixel por padrão** em atlas e tilemaps.
- `fixAlphaBorder` ligado por padrão na importação; `premultiplyAlpha` opcional.
- Tabela de texturas fica como otimização opcional futura.

### Limites desta medição

- Só M4 (a linha de base de hardware mais fraco é a etapa 0B.7). Cena aleatória, sem culling nem câmera real, sem mipmaps, alvo de 8 bits.
- O tempo de GPU é o do command buffer sem leitura de volta; o de CPU inclui `commit` e espera.
- O renderer do spike é descartável: a 3.5 reescreve com `DrawCommand` e `Material`; o que permanece é este conjunto de testes e as decisões acima.

Reproduzir: `swift run -c release SpriteSpike`.

## S2 — Loop de exibição: `CAMetalLayer`, display link, resize e latência (2026-10-22) — parcial

Código descartável: `ForgeDisplaySpike` (métricas, `FrameRenderer`, `MetalHostView` AppKit e UIKit) e o executável `DisplaySpike`; as métricas têm 8 testes. A view segue o `GodotContentView` (backing layer = `CAMetalLayer`, `layerContentsRedrawPolicy = duringViewResize`, `layerContentsPlacement = topLeft`) e é hospedada por `NSHostingView` + `NSViewRepresentable`. Cinco configurações: `mainLazy` (display link na main, `drawableSize` ajustado só ao desenhar), `mainEager` (ajustado em `setFrameSize`), `mainTransaction` (+ desenho síncrono com `presentsWithTransaction` no resize), `threadEager` (display link em thread dedicada) e `threadHybrid` (thread, mas durante o resize a main desenha com transação).

### Resultados firmes (M4, tela Retina de 60 Hz, 3–4 s por medida)

| Pergunta | Resultado |
|---|---|
| Ritmo do display link (`NSView.displayLink`) | intervalo 16,67 ms, desvio ≈ 0, **0 vsyncs perdidos** em todas as configurações com a main livre |
| Atraso vsync → callback | main ≈ 0,6 ms; thread dedicada ≈ 0,05 ms (p99 ≤ 0,15 ms) |
| `CVDisplayLink` (thread própria) | 16,667 ms, desvio de chegada 0,42 ms, p99 17,7 ms, 0 perdidos: **sem vantagem** sobre `CADisplayLink`, cujo callback chega com 0,05–0,1 ms de atraso na thread dedicada; além disso `CVDisplayLink` está obsoleto no macOS 15 |
| Main travada 40 ms a cada 100 ms (alerta, layout pesado de SwiftUI) | **main: 80 vsyncs perdidos em 4 s (≈ 33 % dos quadros, intervalo máx. 42–53 ms); thread dedicada: 0 perdidos** |
| Custo de CPU do quadro | codificação ≈ 0,1 ms, espera por `nextDrawable` ≈ 0 ms com 3 drawables (até 1,5–2,5 ms com 2 e com a thread competindo) |
| `maximumDrawableCount` 2 × 3 | sem diferença consistente na latência em repouso; 3 evita espera em picos |

Latência callback → `presentedTime`: **2 a 3 vsyncs (32,8 ms ou 49,4 ms)** em janela, e muda de uma execução para outra com o mesmo código (depende do estado do compositor). Não é uma propriedade do desenho do loop; não dá para atribuí-la a uma configuração.

### O que **não** pôde ser decidido aqui

1. **Resize ao vivo sem flicker/esticamento.** No resize roteirizado (`setContentSize` a 60 Hz), `MTLDrawable.presentedTime` quase nunca é preenchido (≤ 2 de 240 quadros), **inclusive no caminho com transação**, então latência de resize e quadros esticados ficam sem medida confiável; a coluna "esticados" é 0 por construção (o tamanho esperado vem do mesmo estado que ajusta o drawable). Tentar capturar a janela exigiria ScreenCaptureKit e permissão de gravação de tela, não pedida sem aviso. Também há o limite de que o arraste real entra em modo de runloop de *tracking* e o roteirizado não.
2. **Custo do caminho com transação.** `mainTransaction` desenha de forma síncrona (`waitUntilScheduled`) a cada `setFrameSize`: o SwiftUI chama `setFrameSize` **≈ 4,4× por quadro** durante o resize, o que gerou 700–1.000 desenhos extras em 4 s e quadros perdidos (14–100). Coalescer num único desenho por `layout()` reduziu para ≈ 350 extras e ≈ 1,8 chamadas por quadro, sem perdas no cenário sem carga. A versão final deve coalescer.
3. **ProMotion** (`preferredFrameRateRange`, `CADisableMinimumFrameDurationOnPhone`) e **iOS**: sem dispositivo; o caminho UIKit só compila (verificado com o SDK `iphoneos`; no SDK de simulador `addPresentedHandler` não existe).
4. **Latência de entrada real** (toque → pixel) e **aparência visual** do flicker: exigem uma pessoa olhando.

### Decisões

- **O loop não pode depender da main thread**: com a main ocupada o jogo perde um terço dos quadros, e a thread dedicada não perde nenhum. `ForgeView` roda `Simulation` + render numa thread com `CADisplayLink` (macOS 14: `NSView.displayLink(target:selector:)`; iOS: `CADisplayLink`). `CVDisplayLink` descartado.
- O resize **mantém aberta** a opção `presentsWithTransaction` por resize (híbrido), com desenho coalescido em `layout()`, **até o teste interativo** abaixo; o desenho do `ForgeView` precisa permitir as duas escolhas sem mudar a API pública.
- Consequência para a API: como o mundo passa a viver na thread de render, tudo que vem da main (SwiftUI, teclado, toque) entra por uma fila (`InputSink`/`Commands` externos), nunca tocando o `World` diretamente.

### Pendente (peço ao Luan; ~10 min)

`swift run -c release DisplaySpike --interactive --configs mainEager,threadEager,threadHybrid,mainTransaction --seconds 20` abre a janela e, para cada configuração, espera que se arraste a borda por 20 s (o resumo sai no fim). Olhar: flicker, faixa vermelha na borda direita (esticada ou cortada = textura com tamanho errado), e a barra amarela (ritmo). Repetir num iPhone/iPad com ProMotion quando houver um dispositivo.

Reproduzir: `swift run -c release DisplaySpike [--seconds N] [--scenarios idle,load12,stall40,resize] [--configs ...] [--drawables 2,3] [--coalesce] [--cv]`.

## S3 — Texto: atlas de glifos com Core Text (2026-10-22)

Referência no Godot: `modules/text_server_adv` — atlas por (fonte, tamanho, oversampling) com **empacotador de prateleiras** (`ShelfPackTexture::pack_rect`, `text_server_adv.h:160-221`), páginas de 256–1024 px (2048 em MSDF), páginas LA8/RGBA8 separadas, página inicializada em branco com alfa 0, **oversampling** por viewport (o glifo é rasterizado de novo no tamanho final), subpixel em ¼ de pixel até 16 px e ½ até 20 px (`text_server.h:172`), MSDF opcional.

Código descartável: `ForgeTextSpike` (`ShelfPacker` — port do Godot —, `GlyphRaster`, `GlyphAtlas`, `TextShaper`, `ScaledGlyph` com SDF por EDT) e o executável `TextSpike` (experimentos A–E); 21 testes (packer sem sobreposição em 40 sementes, determinismo em 8 threads, gutter vazio, páginas por formato, kerning/bidi/fallback, SDF contra a geometria, swizzle no GPU).

### Resultados (M4, macOS 26.5.2)

| Pergunta | Resultado |
|---|---|
| Custo do atlas, ASCII (95 glifos) | 0,25 MB por tamanho em página de 512², 11–18 µs/glifo para rasterizar; uso da página de 3 % (12 px) a 50 % (64 px) |
| Zoom: um conjunto por escala | 6 escalas de 16 px (0,5×–4×) = 570 glifos, 0,5 MB. **O custo de rasterizar de novo por nível de zoom é desprezível para latim** |
| CJK, 3.000 ideogramas em 32 px | 3,75–4,0 MB, **72–77 % de uso**, ~9 µs/glifo; páginas de 256² custam 8× mais (72 µs/glifo, 61 páginas); 1024² (4 páginas) já é suficiente |
| Emoji (717 glifos, RGBA pré-multiplicado) | 32 px = 4 MB (1 página 1024²); 64 px = 16 MB; 66–117 µs/glifo |
| Consulta com acerto no cache | 41 ns/glifo com chave `String` (a versão final usa ID inteiro da fonte) |
| Variantes subpixel (composição via atlas × `CTLineDraw`) | erro médio no quadro (0–255) a 16 px: **1 variante 5,2; 2 → 1,3; 4 → 0,71; 8 → 0,34; 16 → 0,18; 64 → 0,04**. Converge a ~0, o que valida a composição por atlas contra o Core Text. Memória sobe linearmente (4 variantes = 4×) |
| Zoom: bitmap reamostrado × SDF × rasterização direta | MAE por pixel (0–255), base 32 px: reamostrar o bitmap vai de 0 (1×) a 13 (1,25×), 21 (2×), 30 (6×); SDF de 96 px: 4–6 em 1,25×–6× mas **~60–90 nas bordas a 3× ou mais** (cantos arredondados) e 5 já em 1×. Reamostrar o bitmap só serve até ~1,1×. |
| Determinismo | Repetível e igual em 8 threads para 5 fontes (hash FNV-1a registrado em `TextSpike d`) |
| Modelagem (`CTLine`) | kerning (AVAVAV 128,1 → 116,3), ligaduras (13 → 8–10 glifos), árabe/hebraico/bidi com `stringIndex` por cluster, hindi (13 → 11), tailandês, **ZWJ de família e bandeira = 1 glifo**, acento combinante, **fallback automático** (CJK → Hiragino, emoji → Apple Color Emoji) |
| Página `r8Unorm` com swizzle `(1,1,1,r)` | Verificado no GPU: amostra como branco com alfa = cobertura, com o **mesmo shader de sprite** (sem variante de máscara). Atlas de texto ocupa 1/4 da memória do RGBA |

### Decisões

- **Mesmo desenho do Godot:** rasterizar no **tamanho final em pixels** (tamanho lógico × zoom da câmera × escala da janela), com o tamanho quantizado na chave do cache (`tamanho × 64`), em vez de reamostrar um bitmap. É nítido, barato (latim) e igual ao oversampling do Godot. Níveis de zoom contínuos precisam quantizar e invalidar o atlas antigo.
- **SDF só opcional** (F9.03, MSDF): reduz o erro de ampliação, mas suaviza cantos e perde fidelidade em tamanhos pequenos; fica para a onda 9.
- **Páginas:** 512² para latim, **1024² para CJK/emoji**; `r8Unorm` + swizzle para texto comum, `rgba8Unorm` pré-multiplicado para emoji (nunca misturar numa página), **gutter de 1 px** (ADR 0013/S1).
- **Subpixel:** 4 variantes até 16 px, 2 até 20 px, 1 acima — os mesmos limiares do Godot, e os números acima os sustentam (acima de 20 px o erro de 1 variante a 24 px, 7,6, é visível; considerar 2 variantes até 24 px).
- **`TextShaper` por `CTLine`** devolve glifo, posição, fonte do trecho (fallback) e `stringIndex` por cluster: base de cursor, seleção e quebra. O ID da fonte entra na chave do glifo (a fonte de fallback é outra).
- **Golden images de texto** usam **fonte empacotada** com o teste. `.SFNS-Regular` por nome não é a fonte do sistema (cai em Times) e a do sistema muda entre versões; usar `CTFontCreateUIFontForLanguage` só em testes que não comparam pixels.
- Para a etapa 3.9: acrescentar ao plano o **descarte de páginas** (LRU/limite de memória) e a invalidação por mudança de zoom/escala — o spike nunca descarta.

### Limites desta medição

- **A variação entre versões do macOS não pôde ser medida** (só 26.5.2 aqui). Os hashes ficam registrados para comparar em outras versões (`swift run -c release TextSpike d`). Também não foi testado o carregamento de fonte empacotada (`CTFontManagerCreateFontDescriptorsFromURL`) nem a licença de uma fonte redistribuível para os testes.
- Só latim, CJK e emoji em tamanhos de 12 a 96 px; sem hinting, sem LCD (desligados de propósito), sem variação de peso (fontes variáveis), sem contorno/sombra.
- O desenho no GPU foi validado só na etapa de amostragem (swizzle); a integração com o `SpriteRenderer` (instâncias de glifo, ordem por camada/z) fica para a 3.9. Uso de memória medido com os bitmaps, sem o `MTLTexture`.
- A comparação de zoom usa um SDF próprio simples (EDT, rampa linear de 1 px); um gerador MSDF real (como o do Godot) deve dar resultados melhores nos cantos.
- O iOS só compila (SDK `iphoneos`); as fontes e o fallback diferem no iOS.

Reproduzir: `swift run -c release TextSpike [a b c d e]`.

## S4 — JSON determinístico (2026-10-22)

Referência no Godot: `variant_parser.cpp:1853-1872` (`rtos_fix`: `-0` → `0`, `double` igual ao `float` impresso como `float`), `grisu2` (`thirdparty/grisu2/grisu2.h`: não garante o mínimo de dígitos; fixa para 10⁻⁴ ≤ |v| < 10¹⁵) e `JSON::stringify` (`json.cpp:57-190`: 14 casas, `sort_keys` por padrão — perde precisão e ordem; o Forge não pode usá-lo como modelo).

Código descartável: `ForgeJSONSpike` (`JSONValue` com objeto ordenado e número como texto, `NumberFormat`, `JSONParser` estrito, `JSONWriter` canônico com 5 políticas de folha inline) e o executável `JSONSpike`; 34 testes. **Mutantes:** 6 defeitos injetados (sem NFC, `-0` mantido, limiar de notação, limite de 2⁵³, chave repetida aceita, `\u` em maiúsculas) foram todos detectados; os testes também pegaram um defeito real que introduzi no caminho rápido de números (sinal duplicado).

### Resultados (M4)

| Pergunta | Resultado |
|---|---|
| Menor representação exata | `description` do Swift = oráculo de força bruta (`%.{p}e` mais curto que faz ida e volta) em **150 mil `Float` e 150 mil `Double` aleatórios**, dígitos e expoente idênticos; todos fazem ida e volta bit a bit |
| `Float` sem lixo | `Float(0.1)` → `0.1` (como `Double`: `0.10000000149011612`); leitura direto do texto |
| `Float(texto)` × `Float(Double(texto))` | diferem em **40 %** (1.206.263 de 3 milhões) dos textos de 17 dígitos no ponto médio de dois floats (pior caso artificial); em textos canônicos de `Float` (≤ 9 dígitos) nunca. Por isso o leitor guarda o texto |
| Texto de `Float` passando por parser de `Double` (componentes desconhecidos) | idêntico em 50 mil amostras: preservar componente desconhecido como `double` é seguro |
| Ponto fixo de `canonical` | `canonical(canonical(x)) == canonical(x)` em 20 mil `Double` aleatórios |
| Inteiros grandes | `2⁵³` aceito, `2⁵³ + 1` e `Int64.max` literais rejeitados com caminho; como string, fazem ida e volta |
| Strings | todos os 1.112.064 escalares Unicode (menos substitutos) fazem ida e volta módulo NFC; fuzz com NFD, controle, aspas, U+2028 |
| NFC × NFD | `{"é", "é"}` com as duas formas é **chave repetida** (o `String` do Swift as iguala) |
| Ida e volta byte a byte | escrever→ler→escrever idêntico para 400 documentos aleatórios × 5 políticas; documento de 10,7 MiB também |
| Desempenho | leitura estrita **66 MiB/s** (162 ms para 10,7 MiB; `JSONSerialization` 216 MiB/s sem checar ordem/duplicatas); escrita canônica **16 MiB/s** (655 ms) — antes de otimizar a escrita eram 5 MiB/s (a regra de largura recompunha o documento a cada nível) |

### Estabilidade do diff (cena de 300 entidades, 200 edições de cada tipo)

Linhas alteradas por edição (removida + inserida; **2 = uma linha trocada**):

| Edição | nunca | largura 80 | dicas | dicas + escalares ≤ 80 | dicas + escalares ≤ 4 elementos |
|---|---|---|---|---|---|
| mover, mudar z, renomear, alfa | 2 | 2 | 2 | 2 | 2 |
| **caminho da textura +25 caracteres** | 2 | **4,5 (máx. 5)** | 2 | 2 | 2 |
| adicionar / remover componente | 4 | 3,6 (máx. 5) | 4 | 3 | 3 |
| **média** | 2,47 | **2,68 (pior 5)** | 2,47 | 2,22 | **2,22 (pior 3)** |
| tamanho (KiB) | 240 | 166 | 191 | 183 | 183 |

A regra "inline se couber em 80 caracteres" (a da ADR 0009 original) é a **única instável**: alongar um valor faz o objeto pai mudar de formato. A regra por **contagem de elementos** com dicas do registro tem o mesmo tamanho de diff e não depende de comprimento.

### Decisões

- **ADR 0009 emendada:** folha inline = campo marcado no registro (vetor, cor, referências) **ou** só escalares com ≤ 4 elementos; **nunca por largura**; notação de número, leitor estrito, escapes e NFC especificados (ver a ADR).
- **ADR 0002 emendada:** o leitor rejeita literal inteiro acima de 2⁵³; guarda o texto do número.
- O leitor guarda o **texto** do número (`JSONNumber`) e o interpreta por campo (`Int64`/`Double`/`Float`), em vez de decidir o tipo na leitura.
- **Pilha:** o leitor recursivo (limite de 256 níveis) analisa 255 arrays aninhados numa thread de 512 KiB em debug e em release sem estourar (`JSONSpike --depth N`).
- Gravação é função pura do valor: o mesmo `JSONValue` sempre gera os mesmos bytes; `Package.swift` do projeto final deve incluir `.gitattributes` com `eol=lf` para `*.forge.json`.

### Limites desta medição

- **Não há `Codable` aqui:** o spike trabalha com `JSONValue`. A camada de campos tipados (registro de componentes, S8) é quem decide `Float` × `Double` × `Int` por campo; o S4 só prova que o formato suporta isso.
- A cena é sintética (4 tipos de componente, 300 entidades). Prefabs, overrides e herança (ADR 0008) não entram.
- O diff foi medido com `CollectionDifference` (Myers), parecido mas não idêntico ao do git.
- O escritor e o leitor não foram otimizados além do necessário (escrita ainda monta `String`); 16 MiB/s serve para cenas de alguns MB (uma de 1 MB salva em ~60 ms).
- CRLF na entrada é aceito (espaço em branco) e normalizado para LF na escrita; a ADR exige LF.
- O Float com a maior magnitude imprime `3.4028235e38`; o valor `Float.pi` do Swift é o float **abaixo** do mais próximo de π (`3.1415925`), o que não afeta o formato.

Reproduzir: `swift run -c release JSONSpike`.

## S5 — Input: teclado, texto/IME, foco, ponteiro e GameController (2026-10-22) — parcial

Referência no Godot: `platform/macos/godot_content_view.mm` (`keyDown`/`keyUp`/`flagsChanged`, três códigos por tecla — `keycode`, `physical_keycode`, `key_label` —, texto à parte, IME por `NSTextInputClient`, `acceptsFirstMouse` = YES), `godot_application.mm:142-170` (contorno do `keyUp` com Command), `core/input/input.cpp` (`flush_buffered_events`, carimbos de quadro `pressed_physics_frame`/`pressed_process_frame`, `release_pressed_events` ao perder o foco), `core/input/input_map.h:55` (zona morta padrão **0,2**) e `drivers/sdl/joypad_sdl.cpp` (o Godot lê controles pelo SDL, com thread própria e `process_events` a cada quadro).

Código descartável: `ForgeInputSpike` (`PhysicalKey` por uso HID, `MacKeyMap`, `KeyLayout`, `InputEvent`/`InputBuffer`, `InputState` com ações, `ModifierTracker`, `GamepadMonitor`, `InputHostView` AppKit e UIKit) e o executável `InputSpike`; 30 testes automáticos + 16 verificações (PASS) e 9 observações (INFO) com eventos sintéticos no AppKit (`InputSpike --force-activation`). **7 mutantes** (carimbo de física sem +1, eco alterando estado, força sem remapeamento, foco que não solta, `justPressed` exigindo pressionada, tabela kVK trocada, lado do modificador ignorado) foram todos detectados.

### O que foi verificado

| Pergunta | Resultado |
|---|---|
| Identidade da tecla | **Uso HID** como `PhysicalKey` (mesma numeração de `UIKey.keyCode`, `GCKeyCode`, SDL); a tabela `kVK` → HID (do SDL) foi validada contra o **layout US do sistema** nas 47 teclas imprimíveis ANSI. Há 251 layouts instalados e **142 mudam o rótulo de WASD**: ação por posição física, rótulo só para exibir |
| Contrato de carimbos (`justPressed`) | Portado do Godot e validado com a **`Simulation` real**: o evento só pode agir no **próximo passo fixo**; com o flush antes do `update` o `update` do quadro vê e o primeiro passo fixo do quadro seguinte vê (uma vez só, mesmo com 2 passos no quadro e com quadros de 0 passos); um toque (press+release) dentro do mesmo lote **conta** como `justPressed` e `justReleased`; eco não altera estado. Teste de propriedade: 30 simulações × 200 quadros com ritmo aleatório |
| Flush ágil (antes de cada passo fixo) | Vê a pressão no passo fixo imediato. Os dois pontos de flush exigem carimbos diferentes; o código de chamada não deve calculá-los à mão (`FlushPoint`) |
| Zona morta e força | Padrão **0,2**; força = `(|v| − zm) / (1 − zm)` limitada a [0, 1]; só no sentido do eixo; teclas e botões sem zona morta — igual a `InputEventJoypadMotion::action_match` |
| Perda de foco | `focus(false)` solta teclas, botões, eixos, composição e ações, **com carimbo de soltura** (as ações mantidas geram `justReleased`); desconectar um controle solta as ações dele |
| `keyUp` com Command | **Reproduzido** com evento sintético em `NSApp.sendEvent`: o `keyDown` chega à view, o `keyUp` **não**. O contorno do Godot (subclasse de `NSApplication` reenviando a `keyWindow`) funciona, mas deve usar `event.window ?? keyWindow` (`keyWindow` é `nil` com o app inativo). **Alternativa sem subclasse** (o ciclo de vida SwiftUI não troca a classe principal): `NSEvent.addLocalMonitorForEvents(.keyUp)` **enxerga** o evento que a janela não recebe |
| Modificadores | `flagsChanged` não diz se foi pressão ou soltura: deriva-se dos bits de **dispositivo** (esquerda/direita separados). Sem eles (eventos sintéticos) o bit genérico não distingue qual lado foi solto — limite documentado e testado |
| SwiftUI × primeiro respondente | A view mantém o foco do teclado depois de 20 atualizações do SwiftUI. Um `TextField` tomar o foco faz o jogo receber `focus(false)` (solta tudo) e nenhuma tecla chega ao jogo. **Tirar o foco do campo NÃO devolve o foco ao jogo** (o respondente vira a janela): o `ForgeView` precisa reassumir (`makeFirstResponder`) |
| Ponteiro | Posição em pontos, origem no canto superior esquerdo, Y para baixo; `acceptsFirstMouse` = true (como o Godot) |
| Texto | Tecla física e texto são eventos separados (`key` antes de `text`); com a composição ativa a tecla **não** vai ao jogo e o `keyUp` correspondente é descartado (lógica de `ime_suppress_next_keyup` do Godot); `insertText` limpa a composição |
| GameController | `GCController.withExtendedGamepad()` (software) aceita escrita. **O `valueChangedHandler` do perfil inteiro nunca dispara em controles de software** (só nos reais); os handlers **por elemento** disparam nos dois, então o `GamepadMonitor` usa esses. A `handlerQueue` padrão é a **main**; trocá-la por uma fila própria tira os callbacks da main (verificado). Y do analógico invertido para Y para baixo (ADR 0014). Eventos entram numa `InputBuffer` segura entre threads (8 threads × 500 eventos, ordem por thread preservada) |
| **TIS não é seguro para threads** | `TISCreateInputSourceList` **aborta o processo** (SIGABRT em `islGetInputSourceListWithAdditions`/`InitTSMFirstEventTime`) quando duas threads o inicializam juntas: apareceu como falha intermitente da suíte completa (9 de 12 execuções) quando dois testes o chamaram em paralelo. Com um lock em volta das chamadas TIS: 0 falhas em 15 execuções. O produto consulta os layouts **uma vez, na main**, e guarda o resultado |
| Eventos em segundo plano | `GCController.shouldMonitorBackgroundEvents` é **falso** por padrão no macOS 11.3+: o controle **não funciona com o app inativo**; precisa ser decisão explícita |

### O que **não** pôde ser verificado aqui

- **Controle físico, hot-plug, vibração e `GCKeyboard`**: nenhum controle conectado (`GCController.controllers()` = 0). Os caminhos reais só foram exercitados por controles de software.
- **IME de verdade e teclas mortas**: com eventos sintéticos o `interpretKeyEvents` apenas insere o `characters` do evento (não passa pelo método de entrada do sistema); o único layout habilitado é o ABNT2 (com teclas mortas), sem IME de CJK. A lógica de composição foi testada chamando os métodos de `NSTextInputClient` direto, como o IME faria. O modo `--interactive` imprime tudo para o Luan testar.
- **Perda de foco entre apps**: o app fica inativo neste ambiente (`NSApp.isActive` falso mesmo forçando a ativação), então `didResignKey` por outra janela não foi observável; só a perda no nível do respondente (campo de texto) foi.
- **O monitor local de eventos com teclado real** (a alternativa ao contorno do Command): só com evento sintético.
- **Toque, `GCEventViewController` e foco do SwiftUI × controle (UIX-04) no iOS/tvOS/visionOS**: sem dispositivo; o caminho UIKit só compila (SDK `iphoneos`). No tvOS/iOS o sistema usa B/Menu para navegar; o `GameEventViewController` com `controllerUserInteractionEnabled = false` devolve os botões ao jogo.
- **Latência de entrada** (toque/tecla → pixel) e **gestos** (pinça, rotação), caneta, trackpad com rolagem inercial, `CGAssociateMouseAndMouseCursorPosition` (mouse capturado), cursor.

### Decisões

- **`PhysicalKey` = uso HID**; `MacKeyMap` para o NSEvent; `GCKeyCode`/`UIKey` direto. Ações se ligam a teclas físicas; o rótulo (`key_label`) é só para exibir e vem do layout (`KeyLayout`).
- **Os eventos nascem em qualquer thread e viram `InputEvent` (valor `Sendable`) numa `InputBuffer`; o jogo os descarrega em pontos fixos** (ver ADR 0015). Nunca se toca o `World` de fora da thread do jogo.
- **ADR 0015 emendada:** dois pontos de flush (antes do `update`, padrão; antes de cada passo fixo, opcional/ágil), `FlushPoint` calcula os carimbos, `justPressed` com o carimbo do Godot (próximo passo fixo; quadro do flush no `update`), toque dentro do lote conta. **A `Simulation` precisa expor um ponto de flush antes do `update` e `physicsFrames` no `SystemContext` das fases de `update`** (o teste teve de rastrear isso por um sistema de passo fixo).
- **macOS:** `acceptsFirstMouse` = true; `performKeyEquivalent` devolve `false` (o menu do app vê Cmd+Q/H antes); o `keyUp` com Command é recuperado por monitor local (ou subclasse com `event.window ?? keyWindow`); ao tomar foco o campo de texto do SwiftUI, o jogo solta tudo; ao devolver, o `ForgeView` reassume o primeiro respondente.
- **GameController:** handlers por elemento, `handlerQueue` própria, Y invertido, conexão/desconexão como eventos; `shouldMonitorBackgroundEvents` é uma opção do projeto (padrão: parar com o app inativo, e **soltar tudo** ao perder o foco como o Godot).
- Zona morta padrão **0,2** (Godot), não 0,5; força remapeada.

Reproduzir: `swift test --filter ForgeInputSpikeTests`; `swift run InputSpike --force-activation`; manual: `swift run InputSpike --force-activation --interactive --seconds 60`.

## S6 — Física: port do `move_and_slide`, do SAT e do solver de corpos rígidos (2026-10-22) — parcial

Referência no Godot (4.8-dev, lidas linha a linha antes de portar): `scene/2d/physics/character_body_2d.cpp` (`move_and_slide`, `_move_and_slide_grounded`/`floating`, snap, plataforma), `physics_body_2d.cpp:74-126` (`move_and_collide` com cancelamento de deslize), `modules/godot_physics_2d/godot_space_2d.cpp:527-1000` (`test_body_motion`: recuperação em até 4 tentativas, lançamento por bissecção de 8 passos, informação de repouso, colisão unilateral), `godot_collision_solver_2d_sat.cpp` (15 pares de formas × cast × margem), `godot_shape_2d.{h,cpp}`, `godot_body_pair_2d.cpp`, `godot_body_2d.cpp`, `godot_step_2d.cpp` e os Project Settings de `physics_server_2d.cpp:354-368`.

Código descartável: `ForgePhysicsSpike` (2,4 mil linhas de Swift para ≈ 6,3 mil de C++ nos arquivos portados: `Math2D`, `Shapes` (segmento, círculo, retângulo, cápsula, polígono convexo), `SAT`, `Space.testBodyMotion`, `CharacterBody`, `Rigid` (par de corpos, passo, ilhas, sono) e `Scenarios`), o executável `PhysicsSpike` e ≈ 40 casos de teste em 6 suítes. Tudo em `Float`: o Godot compila com `real_t = float` e os limiares (`CMP_EPSILON`, margem 0,08) foram ajustados para 32 bits.

### O que foi verificado

| Pergunta | Resultado |
|---|---|
| SAT contra um oráculo **independente** (polígonos em `Double`, SAT simples) | Em milhares de pares aleatórios das 5 formas, rotacionadas: (1) colide ⇔ oráculo; (2) o contato mais profundo é a translação mínima: `|b − a|` = profundidade do oráculo (1 % ou 0,05 px) e mover A por `(b − a)` separa, enquanto 90 % ainda penetra; (3) com margem, colide exatamente quando a distância é menor que a margem; (4) trocar A e B inverte o contato e mantém a profundidade; (5) o lançamento de `test_body_motion` **envolve** a fração real do primeiro contato (bissecção de 8 passos = resolução de 1/128). **Nenhum defeito encontrado no port do SAT** |
| `move_and_slide` em cenários analíticos | Cai e repousa em 60 − [0; 0,02] sem tremor (< 0,001 px em 120 quadros); anda exatamente 200 px/s; para na parede (`on_wall`, x ≤ 80); bate no teto e a subida para; em rampa de 30° com `floor_stop_on_slope` não escorrega (0,01 px em 5 s) e sem ele escorrega; subindo a rampa **sem** velocidade constante o avanço horizontal é `(200·cos30° − g·dt·sin30°)·cos30° = 142,9` px/s (medido 143,0: o movimento desliza na rampa e a gravidade de 1 quadro entra na conta); com `floor_constant_speed` o deslocamento ao longo da rampa é 200; rampa de 60° nunca vira chão; degrau de 0,9 px para baixo mantém o chão **só com o snap** (com `floor_snap_length = 0` perde o chão); sair da borda faz cair |
| Plataformas | Plataforma horizontal leva o personagem (carregou 248,3 de 250 px); vertical subindo e descendo mantém os pés a < 0,5 px; ao pular da plataforma soma a velocidade dela (`platform_on_leave` padrão) |
| Colisão unilateral | Pousa por cima, atravessa por baixo (sem `on_ceiling`) e depois pousa em cima, não bloqueia o movimento lateral |
| Corpos rígidos (solver de impulsos sequenciais do Godot) | Uma caixa cai, repousa com a penetração máxima de 0,3 px e **dorme** em < 5 s; pilhas de 3, 5 e 8 caixas ficam em pé por 15 s (deriva < 2 px, inclinação < 0,02 rad) e dormem; pilha solta de 8 px não explode; caixa em rampa de 20° fica com atrito 1 e desliza sem atrito; colisão frontal elástica de massas iguais troca as velocidades; inelástica divide (100/100); **quantidade de movimento conservada** com massas diferentes (bounce 0 e 0,5); bola elástica reflete a 300 px/s num corpo estático; o repouso a 60 Hz e a 120 Hz difere < 0,35 px; plataforma cinemática leva a caixa por atrito. **A restituição é a SOMA das duas (limitada a 1)**: 0,5 + 0,5 = quicar sem perda |
| Mutantes | 9 defeitos injetados: 7 detectados (sinal do eixo do SAT, `capsule_dir`, limiar de suportes, plataforma, bissecção, recuperação, snap). **Sobreviveram:** (a) o cancelamento de deslize ao chamar `move_and_slide` (só o teste direto de `move_and_collide` o cobre) e (b) a checagem `motionNormal·direction < 0` da colisão unilateral no início já sobreposto (código que na prática é coberto antes pela lista de pares excluídos): os cenários não os exercitam |
| Desempenho (M4, release) | `move_and_slide`: 20 µs com 11 corpos, 43 µs com 101, **333 µs com 1.001, 1,6 ms com 5.001** — busca linear; um mapa de tiles precisa de **BVH/grade**. Passo de física: pirâmide de 171 caixas = 0,58 ms |

### O que **não** pôde ser verificado

- **Paridade numérica com o Godot.** Não há binário do Godot nem `scons` (a instalação por `pip` falhou sem rede), e as ≈ 10 mil linhas de `core/` não se compilam isoladas. Todo o port foi feito lendo o código e validado por **propriedades analíticas e um oráculo independente**, não por valores do Godot. **Deixei pronto o oráculo:** `Docs/oracle/` tem 17 cenários compartilhados (`scenarios.json`), o `godot_oracle.gd` (escrito sem o Godot: **não testado**) e `PhysicsSpike compare`; com `FORGE_GODOT_ORACLE=godot_results.json` o teste `forgeMatchesTheRecordedGodotRun` falha se a posição diferir 0,05 px ou se mudar `on_floor`/`on_wall`/`on_ceiling`.
- **A ordem dos candidatos de colisão.** O Godot a obtém da BVH (e a embaralha ao filtrar); o Forge usa a ordem de criação. Empates de profundidade podem escolher contatos diferentes.
- **A ordem de resolução do solver**, que depende da ordem dos pares na BVH: pilhas altas podem divergir em dígitos pequenos (a pilha de 8 deriva até 1,2 px e inclina 0,012 rad; **não sei se o Godot é melhor ou pior**).
- **Fora do port:** CCD (raio e forma), áreas, juntas, `SeparationRay`, `WorldBoundary`, polígono côncavo, modo `floating` com paredes (portado, sem cenários), rolagem de corpos rígidos, `CharacterBody` empurrando corpos rígidos, e o sono dos cinemáticos.
- **Capsule × formas**: passam no oráculo diferencial e há 1 cenário (`capsule_walks_up_30deg_slope`), mas sem cenários próprios de borda de cápsula.

### Decisões

- **`PhysicsBackend` próprio, port fiel em `Float`**, como já decidido; o S6 confirma a viabilidade: o núcleo cinemático + SAT de 5 formas + solver cabe em ~2,4 mil linhas de Swift e as propriedades de paridade analíticas passam.
- **BVH (ou grade) é obrigatória antes do tilemap** (3.x): a busca linear custa 1,6 ms por `move_and_slide` com 5 mil corpos.
- Constantes do servidor viram `SpaceSettings` com os padrões do Godot (gravidade 980, amortecimento 0,1/1,0, 16 iterações, reciclagem 1,0, separação máxima 1,5, penetração permitida 0,3, viés 0,8, sono 2 px/s, 8°/s, 0,5 s).
- **O oráculo do Godot continua sendo a única prova de paridade**: manter 0B.8 aberta e rodar `Docs/oracle` quando houver um binário do Godot (`brew install godot`, ou compilar com `scons`).
- Antes de ampliar o port, os testes de propriedade e o oráculo diferencial do SAT ficam como rede de segurança (sobrevivem a refatorações como trocar a busca linear pela BVH).

Reproduzir: `swift test --filter ForgePhysicsSpikeTests`; `swift run -c release PhysicsSpike bench`; `swift run -c release PhysicsSpike scenarios Docs/oracle/scenarios.json forge_results.json`.

## S8 — Registro de componentes com macro `@Component` (2026-11-28)

Código em `ForgeRegistrySpike` + `ForgeRegistrySpikeMacros` (swift-syntax 604.0.0, só no macro), 8 testes.

### Resultados
- `@Component("sprite", version: 2, aliases: ["image"])` em um `struct` gera `RegisteredComponent`: um `Field` por `var` armazenada, **na ordem de declaração**; computadas e `static` são ignoradas.
- Acessores por `WritableKeyPath & Sendable`: **sem `as!`, sem `Mirror`**. O valor padrão vem de `C()` (todo campo precisa de padrão).
- Dicas por `@Prop(min:max:step:multiline:assetKind:usage:animatable:angle:)`, lidas **sintaticamente** pelo macro e repassadas a `FieldOptions`.
- `FieldPath` `componente.campo[.sub]` com subcampos `x/y` e `r/g/b/a`; alias resolve; inteiro vale como `Float`; erros tipados (`RegistryError`) e o `World` fica intacto na falha.
- `didMutate(field:)` roda uma vez por `set`.
- `exportSchema()` (base do `forge export-schema`, ADR 0011): determinístico (ordenado por nome), independente da ordem de registro, e faz ida e volta pelo parser do S4.
- Desempenho: **10 mil `set` por `FieldPath` = 13 ms** (M4) — adequado para animação (≈ 1,3 µs cada, copia o componente inteiro).

### Limites / o que muda na etapa 1.3
- `init()` implícito do `struct` é `internal`: componente `public` de outro módulo precisa declarar `public init() {}`.
- Não coberto aqui: componentes desconhecidos preservados em JSON cru (Fase 1.1/1.2), `Codable`, arrays/dicionários como campo, `assetRef` e `resourceRef` (só `String`), `FieldType.rect`.
- O `set` copia o componente (leitura + escrita). Se a animação virar gargalo, trocar por acesso in-place no armazenamento.
- Custo: o macro puxa swift-syntax (build limpo ≈ 1 min); fica só no alvo do macro.

**Decisão:** ADR 0010 validada (passa a *Aceita* quando o Luan aprovar no Gate 0).

## S7 — Transporte do live edit: socket × salvar+recarregar (2026-11-28) — parcial

Código em `ForgeLiveEditSpike` (protocolo, servidor no jogo, cliente no editor), 8 testes. Medido em **build de debug**, M4.

### Resultados
- Protocolo: quadro com prefixo de 4 bytes (big endian) + corpo JSON, `v` (versão), `seq`, `op` ∈ {`hello`, `set`, `batch`}; valores no mesmo vocabulário do arquivo de cena (`FieldValue` ⇄ JSON; o tipo vem do registro do S8, o JSON não carrega tipo).
- **Arraste de um sprite (uma operação `set` por passo):** ida e volta com ack **p50 385 µs, p99 580 µs** (pior 3,4 ms); com 64 operações em voo, **215 µs/operação**. Um quadro a 60 Hz tem 16 667 µs: o transporte consome ≈ 2 %.
- **Salvar + recarregar** a cena de 300 entidades a cada passo: **10 a 67 ms por passo** (escrita atômica + parse + reaplicação; varia com a carga). **26 a 170× mais lento** que a operação, e cresce com o tamanho da cena; a operação não.
- `batch` é **tudo ou nada** (valida num `World` copiado em O(1) por COW e restaura se falhar).
- Robustez: versão não suportada → erro e fecha; JSON que não é objeto → erro e fecha; quadro declarando 2 GiB → fecha sem alocar; um cliente ruim não afeta os outros.

### Defeitos encontrados
- **Deadlock sem janela:** enviar N operações sem ler as respostas trava os dois lados quando os buffers do soquete enchem. O cliente do editor **precisa de janela de operações em voo** (usei 64) ou de leitor em thread própria.
- Servidor que encerrava a leitura por erro **sem fechar a conexão** deixava o cliente esperando para sempre (quadro enorme): toda saída da conexão agora fecha o soquete.

### Decisão
- **Operação por soquete local** para o live edit (ADR 0012 validada); **salvar + recarregar** fica só como fallback para mudança externa (`diff`, 1.11).
- Desacoplar o transporte: o servidor aceita um `socketpair` (jogo embutido no editor) ou um soquete Unix nomeado (jogo lançado pelo editor).

### Limites desta medição
- **Soquete nomeado (`bind`) não foi exercitado:** o sandbox do ambiente nega `bind` (Unix e TCP, `EPERM`); o teste se ignora e **precisa ser rodado fora do sandbox**. As medidas usam `socketpair`, o mesmo tipo de fluxo, mas sem o custo do `accept`.
- Debug build; release deve ser mais rápido. Não medido: iOS/visionOS (sem soquete Unix entre editor e dispositivo; precisaria de TCP + Bonjour), carga de várias operações por quadro, política de estado "pausar e editar" × "ao vivo" (E.7).

## S9 — Áudio: `AVAudioPlayerNode` por voz × `AVAudioSourceNode` com mixer próprio (2026-11-28) — parcial

Código em `ForgeAudioSpike` (`ForgeMixer`, `PlayerNodeMixer`), 4 testes, **motor em modo offline** (sem placa de som), blocos de 512 quadros a 48 kHz (orçamento de 10 666 µs por bloco), M4, **build de release** (`swift test -c release -Xswiftc -enable-testing`).

### Resultados
| Vozes (seno em loop, pan variado) | `AVAudioPlayerNode` p50 / p99 | Mixer próprio p50 / p99 |
|---|---|---|
| 8 | 12 / 47 µs | 17 / 35 µs |
| 32 | 45 / 95 µs | 56 / 97 µs |
| 64 | 90 / 103 µs | 108 / 123 µs |

- Custo equivalente: 64 vozes ≈ **1 % do orçamento do bloco** nas duas. (Em debug o mixer próprio custa 20×: **não** usar build de debug para julgar áudio.)
- **Mixer próprio** verificado: início **exato no quadro** pedido (atravessando blocos de 512), pan de igual potência (`cos/sin(π/4)` no centro), fim exato, loop, `stop`, `stopAll`, limite de 128 vozes descartando o excesso sem crash, comandos disparados de outra thread durante a renderização.
- Regras da thread de tempo real cumpridas: sem alocação, sem retain/release (ponteiros para amostras mantidas vivas fora), fila de comandos de capacidade fixa com `os_unfair_lock` e **`try_lock` na thread de áudio** (nunca bloqueia; se a main está escrevendo, os comandos esperam o próximo bloco).
- Fila cheia: 256 comandos; em debug, disparando 2 000 sons em 2 s renderizados offline (mais rápido que o tempo real) **302 foram descartados**; em release, 0. O descarte é contado (`dropped`).

### Decisão
**Mixer próprio com `AVAudioSourceNode`** (ADR a escrever no Gate 0): mesmo custo, mas dá **posicionamento no quadro exato, saída determinística** (testável com golden de áudio no modo offline, como os de render) e o mesmo comportamento nas 4 plataformas; o `AVAudioPlayerNode` esconde o agendamento no sistema. Perde-se de graça: efeitos do `AVAudioUnit` (reverb, EQ) e reamostragem — entram como estágios do próprio mixer ou como nós depois dele.

### Limites desta medição
- **Offline:** não mede latência real de saída, jitter do dispositivo, interrupções (chamada, fone desconectado), `AVAudioSession` no iOS nem a mudança de taxa de amostragem do dispositivo. Exige o Luan com alto-falante/fone (roteiro: tocar 64 vozes e arrastar a janela).
- Só amostras mono de 48 kHz em `Float`; sem reamostragem, sem decodificação (`AVAudioFile`), sem streaming de música, sem controle de passo (`pitch`), sem barramentos/ducking.
- A saída é estéreo; surround/espacial (`AVAudioEnvironmentNode`) não avaliado.
- Os sons são mantidos vivos pelo mixer para sempre (spike): a versão real precisa liberar sem retain/release na thread de áudio (fila de "voz terminou" para a main).
