# Forge

Framework de jogos 2D em Swift sobre Metal, feito para o ecossistema Apple (substituir SpriteKit): ECS próprio, formato de cena aberto
(`.forge.json`, diff mínimo no git), física 2D portada do Godot, editor, conversor `.sks` ⇄ Forge e um renderer em batch.
Nome provisório. Plano completo e estado em [`Docs/PLANO.md`](Docs/PLANO.md).

## Hello sprite

```swift
import SwiftUI
import Forge

@main struct Hello: App {
    var body: some Scene { WindowGroup { ForgeGame(scene: "Level1") } }   // Level1.forge.json nos recursos do app
}
```

```json
{"kind": "scene", "version": 1, "entities": [
  {"id": "cam", "components": {"camera": {"current": true}}},
  {"id": "hero", "components": {"transform": {"position": [0, 0]},
                                "sprite": {"texture": {"path": "hero.png"}}}}
]}
```

## Comandos

```
swift build && swift test --disable-sandbox          # (--disable-sandbox só dentro de outro sandbox, ex.: Apple Claude Code)
swift run ForgeDemo                                    # "Coin Dash": setas/A-D andam, espaço pula
swift run ForgeEditor cena.forge.json                  # editor (macOS)
swift run forge validate cena.forge.json               # valida (--strict, --format json)
swift run forge fmt cena.forge.json --write            # formato canônico
swift run forge export-schema --out .forge/schema.json # schema dos componentes
swift run forge convert Cena.sks                       # .sks → .forge.json (e o inverso), com relatório
swift run forge atlas pasta --out atlas                # empacota PNG/JPEG em atlas
swift run forge import .                               # .forgeimport, UIDs e cache
swift run -c release forge-bench --check               # benchmarks contra a linha de base
```

## Módulos

| Módulo | O que é |
|---|---|
| `ForgeCore` | ECS (`World` com copy-on-write), `Simulation` (passo fixo, sistemas, pausa), hierarquia |
| `ForgeMath` | `Vector2`, `Rect2`, `Transform2D`, `Color`, triangulação, `StretchPolicy`, `Camera2DView` (porta do `core/math` do Godot) |
| `ForgeJSON` | leitor estrito e escritor canônico (número exato, ordem de chaves, folhas em uma linha) |
| `ForgeScene` | `SceneFile`, registro de componentes (`@Component`), comandos de edição com desfazer, prefabs, validador, importação de assets |
| `ForgeRender` | `GameRuntime`, `SceneRenderer` (sprites, tilemap, texto, partículas, shaders), `ForgeView`, picking, depuração |
| `ForgeInput` | ações, teclado/ponteiro/controle, carimbos de quadro como no Godot |
| `ForgeAudio` | mixer com buses, polifonia, `AudioSource` |
| `ForgePhysics` | porta do GodotPhysics2D (SAT, `move_and_slide`, corpos rígidos) + ponte com `Collider`/`RigidBody`/`characterBody`, gatilhos, raycast e sobreposição |
| `ForgeSKS` / `ForgeSKSExport` | `.sks` ⇄ Forge (leitor próprio do `NSKeyedArchiver`) |
| `ForgeEditorCore` / `ForgeEditor` | núcleo do editor (testável) e o app SwiftUI |

## Documentos

[`PLANO`](Docs/PLANO.md) · [`FORMATO`](Docs/FORMATO.md) · [`ECS`](Docs/ECS.md) · [`CONVENCOES`](Docs/CONVENCOES.md) · [`adr/`](Docs/adr/README.md) · [`SPIKES`](Docs/SPIKES.md) · [`SKS_MAPPING`](Docs/SKS_MAPPING.md) ·
[`GODOT_PARITY`](Docs/GODOT_PARITY.md) · [`ROADMAP_POS_MVP`](Docs/ROADMAP_POS_MVP.md) · [`REVISAO_GODOT`](Docs/REVISAO_GODOT.md) · [`TESTES_DE_RENDER`](Docs/TESTES_DE_RENDER.md) · [`CONTRIBUTING`](CONTRIBUTING.md) · [`CHANGELOG`](CHANGELOG.md)

Os guias de uso estão no catálogo DocC em `Sources/Forge/Forge.docc` (`xcodebuild docbuild` ou Product ▸ Build Documentation no Xcode).

---
Copyright © 2026 Luan Aiezza. Veja [`COPYRIGHT`](COPYRIGHT) e [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) (a licença ainda não foi definida).
