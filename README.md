# Forge

A 2D game framework in Swift on top of Metal, built for the Apple ecosystem as a replacement for SpriteKit: its own ECS, an open scene format (`.forge.json`, minimal git diffs), 2D physics ported from Godot, an editor, a `.sks` ⇄ Forge converter and a batched renderer.

Behavior is modeled on Godot — scenes, node types, physics, input timing and import pipeline follow how Godot does it — but everything is native Swift, SwiftPM and SwiftUI, with no external runtime.

![Swift](https://img.shields.io/badge/Swift-F05138?style=for-the-badge&logo=swift&logoColor=white) ![macOS](https://img.shields.io/badge/macOS-14%2B-000000?style=for-the-badge&logo=apple&logoColor=white) ![iOS](https://img.shields.io/badge/iOS-17%2B-007AFF?style=for-the-badge&logo=apple&logoColor=white) ![Metal](https://img.shields.io/badge/Metal-2D%20renderer-8E8E93?style=for-the-badge&logo=apple&logoColor=white) ![SwiftUI](https://img.shields.io/badge/SwiftUI-editor-0A84FF?style=for-the-badge&logo=swift&logoColor=white)

> ### Quick start: run the demo game
>
> "Coin Dash" is a small platformer built only with Forge: scene file, physics, input actions, particles, text and a camera that follows the player.
>
> ```bash
> git clone https://github.com/Luan-Aiezza/Forge.git
> cd Forge
> swift run ForgeDemo
> ```
>
> Arrow keys or A/D move, space jumps. [More commands below](#command-line-tools).

## Features

- **ECS core:** copy-on-write `World`, fixed-step `Simulation` with systems and pause, parent/child hierarchy.
- **Open scene format:** `.forge.json` with stable IDs, canonical key order and exact numbers, so edits produce minimal diffs. Prefabs with overrides and inheritance, validator, and undoable edit commands.
- **Node catalog:** about 95 Godot-style node templates (sprites, meshes, sub-viewports, video, tilemaps, particles, cameras, bodies, joints, lights, navigation, UI controls, audio) built from plain components.
- **Batched Metal renderer:** sprites, meshes, tilemaps (square, isometric, hexagonal), text, particles, polygons, lines, video, offscreen sub-viewports and canvas groups, 2D lights with shadows and normal maps, and user shader hooks.
- **2D physics:** a port of GodotPhysics2D (SAT collision, rigid-body solver, `move_and_slide`, joints) bridged to ECS components, with triggers, raycasts, shape casts and overlap queries.
- **Input and audio:** action mapping with Godot-style frame stamps, keyboard, pointer and game controller; mixer with buses, polyphony and positional sound.
- **Interface controls:** buttons, text fields, lists and trees, sliders, tabs, containers, file dialog, graph editor and themes drawn by the renderer, for in-game UI.
- **Import and conversion:** SpriteKit `.sks` ⇄ Forge with a conversion report, Tiled `.tmj`, Aseprite JSON and an atlas packer.
- **Editor:** a SwiftUI scene editor on top of a testable core (hierarchy, inspector, transform tools with snapping, "Add node" dialog).
- **Tested:** unit tests across every module, GPU golden-image tests for the renderer, and benchmarks against a per-machine baseline.

## Requirements

- macOS 14 or later (Xcode with Swift 6 and the Metal toolchain)
- The package also builds for iOS 17, tvOS 17 and visionOS 1
- Apple GPU for the render tests (they skip themselves when no Metal device is available)

## Build

```bash
git clone https://github.com/Luan-Aiezza/Forge.git
cd Forge
swift build
```

Tests:

```bash
swift test
```

Lint (the CI runs it in strict mode):

```bash
swiftlint lint --strict
```

## Basic usage

Add the package, import `Forge` and point `ForgeGame` at a scene:

```swift
import SwiftUI
import Forge

@main struct Hello: App {
    var body: some Scene { WindowGroup { ForgeGame(scene: "Level1") } }   // Level1.forge.json in the app resources
}
```

`Level1.forge.json`:

```json
{"kind": "scene", "version": 1, "entities": [
  {"id": "cam", "components": {"camera": {"current": true}}},
  {"id": "hero", "components": {"transform": {"position": [0, 0]},
                                "sprite": {"texture": {"path": "hero.png"}}}}
]}
```

## Command line tools

```bash
swift run ForgeDemo                                     # "Coin Dash" demo game
swift run ForgeEditor scene.forge.json                  # scene editor (macOS)
swift run forge validate scene.forge.json               # validate (--strict, --format json)
swift run forge fmt scene.forge.json --write            # rewrite in the canonical format (--check exits 1 if it would change)
swift run forge export-schema --out .forge/schema.json  # component schema for tooling
swift run forge convert Scene.sks                       # .sks → .forge.json (and back), with a report
swift run forge atlas folder --out atlas                # pack PNG/JPEG files into an atlas
swift run forge import .                                # .forgeimport sidecars, UIDs and the import cache
swift run -c release forge-bench --check                # benchmarks against the baseline
```

## Modules

| Module | What it is |
|---|---|
| `ForgeCore` | ECS (`World` with copy-on-write), `Simulation` (fixed step, systems, pause), hierarchy |
| `ForgeMath` | `Vector2`, `Rect2`, `Transform2D`, `Color`, triangulation, `StretchPolicy`, `Camera2DView`, `AStarGrid` (ported from Godot's `core/math`) |
| `ForgeJSON` | strict reader and canonical writer (exact numbers, key order, one-line leaves) |
| `ForgeScene` | `SceneFile`, component registry (`@Component`), undoable edit commands, prefabs, validator, asset import, standard components and their systems |
| `ForgeRender` | `GameRuntime`, `SceneRenderer`, `ForgeView`, text, particles, UI drawing, picking, debug drawing |
| `ForgeInput` | actions, keyboard / pointer / game controller, Godot-style frame stamps |
| `ForgeAudio` | mixer with buses, polyphony, `AudioSource`, positional audio |
| `ForgePhysics` | GodotPhysics2D port (SAT, `move_and_slide`, rigid bodies, joints) and the bridge to ECS components |
| `ForgeSKS` / `ForgeSKSExport` | `.sks` ⇄ Forge (own `NSKeyedArchiver` reader; the exporter uses the real SpriteKit) |
| `ForgeEditorCore` / `ForgeEditor` | testable editor core and the SwiftUI app |
| `ForgeTesting` | golden-image comparison, offscreen rendering, benchmark harness |

## Known limitations

- `SubViewport` draws itself (there is no separate container node), and its texture is re-rendered every frame; `BackBufferCopy` exposes the previous frame as `builtin:backbuffer` and needs a host that calls `captureBackBuffer` (`ForgeView` does).
- Lighting is a forward 2D model: additive glow, hard shadows from occluders and diffuse/specular response for sprites with a normal map (up to 8 lights per frame).
- `Path2D` curves are Catmull-Rom splines, not per-point Bézier handles; navigation runs on tile grids, not polygon meshes.
- UI controls cover the common set; the graph editor has no zoom or wire deletion by mouse, the file dialog lists a folder but has no "new folder" or save-name field, and text fields have no internal scrolling or undo.
- The GUI targets (`ForgeView`, `ForgeEditor`, `ForgeDemo`) are verified by tests that render offscreen, not by automated UI tests.
- The Apple `.sks` templates under `Fixtures/sks/apple` are not redistributable and are not in the repository; the tests that need them skip themselves.

## Project structure

```
Sources/
├── Forge/               umbrella module (`import Forge`)
├── ForgeCore/           ECS and simulation
├── ForgeMath/           2D math
├── ForgeJSON/           JSON reader and writer
├── ForgeScene/          scene format, registry, commands, assets, standard components
├── ForgeSceneMacros/    `@Component` macro
├── ForgeRender/         Metal renderer and runtime
├── ForgeInput/          input actions and devices
├── ForgeAudio/          mixer and audio sources
├── ForgePhysics/        physics port and ECS bridge
├── ForgeSKS/ …Export/   SpriteKit conversion
├── ForgeEditorCore/     editor logic
├── ForgeEditor/         SwiftUI editor
├── ForgeDemoGame/ …Demo "Coin Dash"
├── ForgeTesting/        golden images, offscreen render, benchmarks
├── forge-cli/           `forge` command line tool
├── forge-bench/         benchmark runner
└── *Spike/              small experiments
Tests/                   one test target per module
Fixtures/                .sks fixtures
Benchmarks/              per-machine baseline
```

## License

See [`LICENSE`](LICENSE).
