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
- **Node catalog:** about 115 Godot-style node templates (sprites, meshes, sub-viewports, video, tilemaps, particles, cameras, bodies, joints, lights, navigation, UI controls, audio) built from plain components.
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

## Setting up a project, step by step

This walks through a new app that plays a Forge scene, and then opens the same scene in the Forge editor. You need Xcode 16 or later on macOS 14 or later.

### 1. Create the Xcode project

1. In Xcode choose **File ▸ New ▸ Project…**, pick **macOS ▸ App** (or **iOS ▸ App**) and click **Next**.
2. Set **Interface** to *SwiftUI*, **Language** to *Swift* and **Storage** to *None*.
3. Save the project. Forge needs macOS 14, iOS 17, tvOS 17 or visionOS 1 (check **Target ▸ General ▸ Minimum Deployments**).

### 2. Add the Forge package

Either use the repository or a local clone:

- **From GitHub:** **File ▸ Add Package Dependencies…**, paste `https://github.com/Luan-Aiezza/Forge.git`, set **Dependency Rule** to *Branch ▸ main* and click **Add Package**.
- **From a local clone:** in the same dialog click **Add Local…** and choose the cloned `Forge` folder (useful while you also work on Forge itself).

### 3. Link the `Forge` library to your app target

Adding the package is not enough: the library must be linked to the target, otherwise the build fails with `No such module 'Forge'`.

1. Select the project, then your **app target** (not the test targets).
2. Open **General ▸ Frameworks, Libraries, and Embedded Content**, click **+**, pick **Forge** and click **Add**.

The first build compiles `swift-syntax` (used by the `@Component` macro) and takes a few minutes. If Xcode reports `macro must be enabled`, click **Trust & Enable** on the error.

### 4. Add a scene

Create a file named `Level1.forge.json` inside your app's folder in Xcode (when the folder is synchronized with the target, it is bundled automatically; otherwise tick your target when adding it). This scene has a camera, a ground and a box that falls with physics:

```json
{"kind": "scene", "version": 1, "entities": [
  {"id": "cam", "components": {"camera": {"current": true}}},
  {"id": "ground", "components": {
    "transform": {"position": [0, 120]},
    "collider": {"size": [400, 20]},
    "sprite": {"texture": {"path": "builtin:white"}, "size": [400, 20], "tint": [0.3, 0.7, 0.4, 1]}}},
  {"id": "box", "components": {
    "transform": {"position": [0, -100]},
    "collider": {"size": [32, 32]},
    "rigidBody": {"type": "dynamic"},
    "sprite": {"texture": {"path": "builtin:white"}, "size": [32, 32], "tint": [1, 0.5, 0.2, 1]}}}
]}
```

Images work the same way: add the PNG or JPEG next to the scene and reference it as `{"path": "hero.png"}`. If you add a folder as a *folder reference*, include the subfolder in the path (`art/hero.png`).

### 5. Show the scene in the app

Replace the app file (for example `MyGameApp.swift`) with:

```swift
import SwiftUI
import Forge

@main
struct MyGameApp: App {
    var body: some Scene {
        WindowGroup { ForgeGame(scene: "Level1") }   // loads Level1.forge.json from the app resources
    }
}
```

Run with ⌘R: the box falls onto the ground. `ForgeGame` also reads a `forge.project.json` next to the scene (gravity, stretch policy, background color), and accepts `update` and `fixedUpdate` closures for your game logic:

```swift
ForgeGame(scene: "Level1", fixedUpdate: { world, dt in
    // read and write components here
})
```

For keyboard, controller and named actions, create the `GameRuntime` yourself and show it with `ForgeView(runtime:)`; `Sources/ForgeDemoGame/DemoGame.swift` is a complete example.

### 6. Open the Forge editor

The editor is a macOS app inside the package. Clone the repository (or use the one you added as a local package) and run:

```bash
cd Forge
swift run ForgeEditor /path/to/MyGame/Level1.forge.json
```

You can also open `Package.swift` in Xcode, pick the **ForgeEditor** scheme and press ⌘R (then pass the scene path in **Product ▸ Scheme ▸ Edit Scheme ▸ Arguments**). Without an argument it opens an empty scene.

The window has:

- **Hierarchy (left):** the node tree with **Add Node** (⇧⌘A, about 115 Godot-style node types with search), **Duplicate** and **Delete**; drag rows to reparent.
- **Viewport (center):** the scene as the game draws it; click to select and drag to move (turn **Snap** on or off in the toolbar).
- **Inspector (right):** the fields of every component of the selected node, **Change Type** and **Add Component**.
- **Toolbar:** Undo, Redo, Snap, **Play** (runs the scene with physics in the editor; Stop returns to the saved layout) and Save (⌘S).

Editing does not simulate: physics and timers run only while Play is on, so the scene stays exactly as laid out.

### 7. Edit, save, run

Edit the scene in the editor, press ⌘S, and run the app from Xcode again: it loads the same file. If the editor and Xcode point at different copies, edit the one inside your Xcode project folder. To check a scene from the terminal:

```bash
swift run forge validate Level1.forge.json
swift run forge fmt Level1.forge.json --write
```

### Troubleshooting

| Symptom | Fix |
|---|---|
| `No such module 'Forge'` | Link the library: **Target ▸ General ▸ Frameworks, Libraries, and Embedded Content ▸ + ▸ Forge** (step 3). |
| `macro must be enabled` | Click **Trust & Enable** on the error (or in the Report navigator). |
| The window shows `ForgeGame(Level1): …` | The scene was not bundled: check **Target ▸ Build Phases ▸ Copy Bundle Resources**, and that the name matches `Level1.forge.json`. |
| Nothing is drawn in the simulator | Forge renders with Metal; run on a Mac or a device. |
| The editor opens an empty scene | Pass the scene path as an argument (step 6). |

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
- The GUI targets (`ForgeView`, `ForgeEditor`, `ForgeDemo`) have no automated UI tests: the renderer is covered by offscreen render tests, and the editor window can be checked with `FORGE_EDITOR_SNAPSHOT=out.png swift run ForgeEditor scene.forge.json`, which saves a PNG of each of its windows (`out.png`, `out-1.png` for the "Add Node" sheet when `FORGE_EDITOR_ADD_NODE=1`) and exits.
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
