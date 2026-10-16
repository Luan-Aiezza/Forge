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
