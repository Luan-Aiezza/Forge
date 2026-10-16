# Forge

Framework de jogos 2D em Swift sobre Metal, com formato de cena aberto (JSON), conversor `.sks` ⇄ Forge e (futuramente) editor visual.
Nome provisório. Status: **Fase 0 concluída** (spikes). Plano completo em [`Docs/PLANO.md`](Docs/PLANO.md).

```
swift build
swift test
swift run SKSProbe Fixtures/sks/apple/GameScene.sks --tree      # explora um .sks
swift run -c release MetalSpike 10000 300                         # benchmark de sprites
```

Dentro de outro sandbox (ex.: Apple Claude Code), use `--disable-sandbox` nos comandos do SwiftPM.

Documentos: [`PLANO.md`](Docs/PLANO.md) · [`ECS.md`](Docs/ECS.md) · [`GODOT_PARITY.md`](Docs/GODOT_PARITY.md) · [`ROADMAP_POS_MVP.md`](Docs/ROADMAP_POS_MVP.md) · [`REVISAO_GODOT.md`](Docs/REVISAO_GODOT.md) · [`CONVENCOES.md`](Docs/CONVENCOES.md) · [`adr/`](Docs/adr/README.md) · [`SKS_MAPPING.md`](Docs/SKS_MAPPING.md) · [`SPIKES.md`](Docs/SPIKES.md)
