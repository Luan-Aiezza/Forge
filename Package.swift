// swift-tools-version: 6.0
// Copyright © 2026 Luan Aiezza.
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "Forge",
    platforms: [.macOS(.v14), .iOS(.v17), .tvOS(.v17), .visionOS(.v1)],
    products: [
        .library(name: "Forge", targets: ["Forge"]),
        .library(name: "ForgeScene", targets: ["ForgeScene"]),
        .library(name: "ForgeSKS", targets: ["ForgeSKS"]),
        .executable(name: "forge", targets: ["forge-cli"]),
    ],
    dependencies: [
        // Used only by the component-registry macro; it is not linked into the game runtime.
        .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0"),
    ],
    targets: [
        // No Metal: testable on CI without a GPU.
        .target(name: "ForgeMath"),
        .target(name: "ForgeCore"),
        .target(name: "ForgeScene", dependencies: ["ForgeCore", "ForgeJSON", "ForgeSceneMacros", "ForgeMath"]),
        .target(name: "ForgeJSON"),
        // Editor core (document, selection, hierarchy, inspector, commands). No UI, so it is testable.
        .target(name: "ForgeEditorCore", dependencies: ["ForgeScene", "ForgeJSON", "ForgeMath"]),
        .target(name: "ForgeSKS", dependencies: ["ForgeCore", "ForgeScene", "ForgeMath"]),
        // Forge → .sks exporter: uses the real SpriteKit (macOS only); kept apart so ForgeSKS does not link AppKit.
        .target(name: "ForgeSKSExport", dependencies: ["ForgeScene", "ForgeSKS", "ForgeJSON", "ForgeMath"]),

        // Depend on Apple frameworks.
        .target(name: "ForgeRender", dependencies: ["ForgeCore", "ForgeScene", "ForgeMath", "ForgeInput", "ForgePhysics"]),
        .target(name: "ForgeInput", dependencies: ["ForgeCore"]),
        .target(name: "ForgeAudio", dependencies: ["ForgeCore", "ForgeScene"]),

        // Umbrella: `import Forge` re-exports everything.
        .target(
            name: "Forge",
            dependencies: ["ForgeCore", "ForgeScene", "ForgeSKS", "ForgeRender", "ForgeInput", "ForgeAudio"]
        ),

        .executableTarget(name: "forge-cli", dependencies: ["ForgeCore", "ForgeScene", "ForgeSKS", "ForgeSKSExport", "ForgeJSON"]),

        // Test infrastructure: golden images, offscreen rendering and benchmarks. Not a package product.
        .target(name: "ForgeTesting", dependencies: ["ForgeCore"]),
        // Editor app (macOS): `swift run ForgeEditor [scene.forge.json]`. The logic lives in ForgeEditorCore.
        .executableTarget(name: "ForgeEditor", dependencies: ["ForgeEditorCore", "ForgeRender", "ForgeScene", "ForgeMath", "ForgeJSON"]),
        // Demo game built only with Forge ("Coin Dash").
        .target(name: "ForgeDemoGame", dependencies: ["ForgeCore", "ForgeScene", "ForgeRender", "ForgeInput", "ForgePhysics", "ForgeMath"]),
        .executableTarget(name: "ForgeDemo", dependencies: ["ForgeDemoGame", "ForgeRender"]),
        .executableTarget(name: "forge-bench", dependencies: ["ForgeTesting", "ForgeCore"]),

        // Experiments.
        .target(name: "ForgeRenderSpike", dependencies: ["ForgeTesting"]),
        .executableTarget(name: "SpriteSpike", dependencies: ["ForgeRenderSpike", "ForgeTesting"]),
        .target(name: "ForgeDisplaySpike", dependencies: ["ForgeTesting"]),
        .executableTarget(name: "DisplaySpike", dependencies: ["ForgeDisplaySpike", "ForgeTesting"]),
        .target(name: "ForgeTextSpike"),
        .executableTarget(name: "TextSpike", dependencies: ["ForgeTextSpike"]),
        .executableTarget(name: "JSONSpike", dependencies: ["ForgeJSON"]),
        .executableTarget(name: "InputSpike", dependencies: ["ForgeInput"]),
        .target(name: "ForgePhysics", dependencies: ["ForgeCore", "ForgeScene"]),
        .executableTarget(name: "PhysicsSpike", dependencies: ["ForgePhysics"]),
        .macro(
            name: "ForgeSceneMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ]
        ),
        .target(name: "ForgeLiveEditSpike", dependencies: ["ForgeScene", "ForgeJSON"]),
        .target(name: "ForgeAudioSpike"),
        .executableTarget(name: "sks-fixture-gen"),
        .executableTarget(name: "SKSProbe"),
        .executableTarget(name: "MetalSpike"),
        .executableTarget(name: "ECSSpike", dependencies: ["ForgeCore"]),

        .testTarget(name: "ForgeCoreTests", dependencies: ["ForgeCore"]),
        .testTarget(name: "ForgeRenderTests", dependencies: ["ForgeRender", "ForgeTesting", "ForgeScene", "ForgeCore", "ForgeMath", "ForgeInput"]),
        .testTarget(name: "ForgeEditorCoreTests", dependencies: ["ForgeEditorCore", "ForgeScene", "ForgeJSON", "ForgeMath"]),
        .testTarget(name: "ForgeDemoGameTests", dependencies: ["ForgeDemoGame", "ForgeRender", "ForgeScene", "ForgeCore", "ForgeInput", "ForgeTesting"]),
        .testTarget(name: "ForgeMathTests", dependencies: ["ForgeMath"]),
        .testTarget(name: "ForgeSceneTests", dependencies: ["ForgeScene", "ForgeCore", "ForgeJSON", "ForgeMath"]),
        .testTarget(name: "ForgeJSONTests", dependencies: ["ForgeJSON"]),
        .testTarget(name: "ForgeSKSExportTests", dependencies: ["ForgeSKSExport", "ForgeSKS", "ForgeScene", "ForgeJSON"]),
        .testTarget(name: "ForgeSKSTests", dependencies: ["ForgeSKS"]),
        .testTarget(name: "ForgeRenderSpikeTests", dependencies: ["ForgeRenderSpike", "ForgeTesting"]),
        .testTarget(name: "ForgeDisplaySpikeTests", dependencies: ["ForgeDisplaySpike"]),
        .testTarget(name: "ForgeTextSpikeTests", dependencies: ["ForgeTextSpike"]),
        .testTarget(name: "ForgeInputTests", dependencies: ["ForgeInput", "ForgeCore"]),
        .testTarget(name: "ForgeLiveEditSpikeTests", dependencies: ["ForgeLiveEditSpike", "ForgeScene", "ForgeJSON"]),
        .testTarget(name: "ForgeAudioSpikeTests", dependencies: ["ForgeAudioSpike"]),
        .testTarget(name: "ForgeAudioTests", dependencies: ["ForgeAudio", "ForgeScene", "ForgeCore"]),
        .testTarget(name: "ForgePhysicsTests", dependencies: ["ForgePhysics", "ForgeScene", "ForgeCore"], exclude: ["Scenarios"]),
        .testTarget(
            name: "ForgeTestingTests",
            dependencies: ["ForgeTesting", "ForgeCore"],
            exclude: ["Goldens"]   // read by path (#filePath), not bundled as resources
        ),
    ],
    swiftLanguageModes: [.v6]
)
