# Testes de render e benchmarks

Infraestrutura da etapa 0B.5 (`Sources/ForgeTesting`, `Sources/forge-bench`, `Tests/ForgeTestingTests`). Existe **antes** do renderer para que cada feature de render nasça com teste.

## O que o Godot tem (e não tem)

O Godot não tem testes de imagem de referência na sua suíte (`tests/`); só expõe `Image::compute_image_metrics` (`core/io/image.cpp:4896`), que calcula `max`, `mean`, `mean_squared`, `root_mean_squared` e `peak_snr` sobre as diferenças absolutas por canal. `ImageComparison` do Forge calcula as mesmas cinco métricas. O restante (imagens de referência, tolerância por pixel, benchmarks com linha de base) é original do Forge.

## Peças

| Peça | Para quê |
|---|---|
| `RGBAImage` | Imagem RGBA8, alpha reto, origem no canto superior esquerdo e Y para baixo (ADR 0014). PNG de ida e volta sem conversão de cor. |
| `ImageComparison` | Compara duas imagens e devolve métricas, a contagem de pixels que diferem e o primeiro que difere. `visualDiff` marca as diferenças em magenta. |
| `ImageTolerance` | `.exact` (bit a bit) ou `.gpu` (±2 níveis em até 0,1% dos pixels). Um pixel difere se **algum canal** passar do limite. |
| `GoldenStore` | Pasta de imagens de referência. Compara, grava `*.actual.png` e `*.diff.png` em falha, e só cria referências em modo de atualização. |
| `OffscreenContext` | Renderiza para uma textura `bgra8Unorm` (ADR 0013) e lê os pixels de volta; devolve também o tempo de GPU. |
| `QuadRenderer` / `QuadScenes` | Cena mínima: quads de cor sólida com a mesma mistura do Godot (`BLEND_MODE_MIX`, `material_storage.cpp:661`). |
| `QuadReference` | **Oráculo em CPU** independente da GPU para os quads. |
| `Benchmark`, `BenchmarkBaseline` | Medição, estatísticas e linha de base **por máquina**, com veredito de regressão. |
| `forge-bench` | Executável que roda a suíte de benchmarks, grava e confere a linha de base. |

## Escrever um teste de render

```swift
@Suite(.enabled(if: OffscreenContext.isAvailable, "requer uma GPU Metal"))
struct MeuRenderTests {
    @Test func cenaMatchesGolden() throws {
        let context = try #require(OffscreenContext())
        let image = try context.render(width: 128, height: 96) { encoder in /* desenhar */ }.image!
        let outcome = try GoldenStore.besideTestFile().verify(image, named: "minha-cena")
        #expect(outcome.isSuccess, "\(outcome)")
    }
}
```

**Prefira um oráculo analítico a uma imagem guardada** quando houver como calculá-lo: `QuadReference` faz isso para retângulos alinhados aos pixels, e os testes comparam a GPU com ele (mistura, ordem, quantização por draw). A imagem de referência continua valendo como teste de ponta a ponta do formato e como regressão visual de cenas complexas.

## Imagens de referência

- **Nunca são criadas sozinhas.** Referência ausente é falha, para o CI não passar sem conferir nada.
- Para criar ou atualizar de propósito: `FORGE_UPDATE_GOLDEN=1 swift test --filter <teste>`. **Abra a imagem e confira** antes de commitar (o PNG tem poucos KB); a revisão do diff do PNG no PR é a revisão do comportamento.
- Em falha, os arquivos `*.actual.png` e `*.diff.png` ficam em `$FORGE_GOLDEN_RESULTS` (padrão: `forge-golden-results` na pasta temporária). O CI define a variável como `${{ runner.temp }}/forge-golden-results` e publica a pasta como artefato.
- Nomes só aceitam letras, números, `.`, `_` e `-`.

### Tolerância e GPUs diferentes

GPUs diferentes arredondam a mistura de forma ligeiramente diferente. Para retângulos alinhados aos pixels e cores sólidas o resultado costuma ser idêntico; a tolerância `.gpu` (±2 níveis em 0,1% dos pixels) cobre bordas e arredondamento. Bordas com antialiasing, filtragem de textura e texto **variam mais**: use tolerância própria e documente o motivo no teste. Texto com Core Text varia entre versões do macOS (spike S3). Se as referências forem geradas num chip e conferidas em outro e começarem a falhar, o caminho é referências por família de GPU, não afrouxar a tolerância global.

### O que **não** está garantido

- **CI com GPU.** Runners macOS hospedados podem não expor Metal (`MTLCreateSystemDefaultDevice` devolve `nil`). Os testes de render se ignoram nesse caso (`.enabled(if:)`), o que significa que **no CI eles podem não estar rodando**. Isso ainda não foi verificado, porque o repositório não tem remoto. O primeiro push deve conferir o log; se for o caso, a decisão é runner próprio (self-hosted) ou aceitar que a cobertura de render é local.
- As duas imagens guardadas foram geradas num Apple M4.

## Benchmarks

```
swift run -c release forge-bench                 # roda e mostra
swift run -c release forge-bench --record        # grava a linha de base desta máquina
swift run -c release forge-bench --check         # compara; sai com 1 se houver regressão
swift run -c release forge-bench --list          # lista os benchmarks
```

Opções: `--filter texto`, `--tolerance 0.25`, `--warn-only` (nunca falha), `--baseline caminho`, `--allow-debug`.

- **Só em release.** Em debug, `--record` e `--check` são recusados (os números não significam nada).
- **Linha de base por máquina** (`Benchmarks/baseline.json`, chave `modelo|chip|núcleos`). Em outra máquina o resultado é "sem base" e **não** vira falso alarme.
- **Regressão** = mediana acima da base em mais de 25% **e** diferença absoluta acima de 0,02 ms (abaixo disso é ruído). Melhora simétrica é reportada.
- Rodando duas vezes seguidas na mesma máquina a variação típica ficou em ±6% (a GPU oscila mais, até ±18%), dentro dos 25%.
- No CI o job `benchmarks` é **informativo** (`--warn-only`, `continue-on-error`): runners compartilhados são ruidosos e não têm linha de base.
- Rode `--record` localmente depois de uma mudança de desempenho **intencional** e faça o commit do JSON.

### Benchmarks atuais (M4, release)

| Benchmark | Mediana |
|---|---|
| `ecs.spawn3.100k` | ≈ 31 ms |
| `ecs.update2.100k` | ≈ 0,22 ms |
| `ecs.forEach1.100k` | ≈ 0,18 ms |
| `ecs.snapshotWrite.100k` | ≈ 0,08 ms |
| `ecs.destroy.50k` | ≈ 28 ms |
| `sim.step.1000frames.10k` | ≈ 48 ms |
| `clock.advance.100k` | ≈ 4 ms |
| `hierarchy.build.10k` | ≈ 5 ms |
| `hierarchy.treeOrder.rebuild.10k` | ≈ 1,3 ms |
| `gpu.quads.10k.1920x1080` | ≈ 0,27 ms (GPU) |
| `gpu.quads.100k.1920x1080` | ≈ 2,5 ms (GPU) |

## Limitações conhecidas

- `OffscreenContext` e `QuadRenderer` são provisórios: serão absorvidos pelo núcleo do renderer (etapa 3.2) e pelo batch de sprites (3.5), que passam a ser testados por esta mesma infraestrutura.
- Não há comparação perceptual (SSIM); só diferença por canal. Suficiente para cenas de cor sólida; será revisto quando houver texturas filtradas (S1).
- O esquema `Forge-Package` do `xcodebuild` falha em destino genérico (iOS) por ordem de módulos com `@_exported import`; já falhava antes. O CI usa o esquema `Forge`.
