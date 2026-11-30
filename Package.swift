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
        // Só o macro do registro de componentes (S8) usa; não vai para o runtime do jogo.
        .package(url: "https://github.com/swiftlang/swift-syntax.git", exact: "604.0.0"),
    ],
    targets: [
        // Sem Metal: testável em CI sem GPU.
        // Matemática 2D sem dependências (3.0): porta do `core/math` do Godot.
        .target(name: "ForgeMath"),
        .target(name: "ForgeCore"),
        .target(name: "ForgeScene", dependencies: ["ForgeCore", "ForgeJSON", "ForgeSceneMacros", "ForgeMath"]),
        .target(name: "ForgeJSON"),
        // Núcleo do editor (Fase 3E): documento, seleção, hierarquia, inspetor, comandos. Sem UI: testável.
        .target(name: "ForgeEditorCore", dependencies: ["ForgeScene", "ForgeJSON", "ForgeMath"]),   // leitor/escritor JSON determinístico (ADR 0009; nasceu no S4)
        .target(name: "ForgeSKS", dependencies: ["ForgeCore", "ForgeScene", "ForgeMath"]),
        // Exportador Forge → .sks: usa o SpriteKit de verdade (só macOS); fica separado para o ForgeSKS não linkar AppKit.
        .target(name: "ForgeSKSExport", dependencies: ["ForgeScene", "ForgeSKS", "ForgeJSON", "ForgeMath"]),

        // Dependem de frameworks da Apple.
        .target(name: "ForgeRender", dependencies: ["ForgeCore", "ForgeScene", "ForgeMath", "ForgeInput", "ForgePhysics"]),
        .target(name: "ForgeInput", dependencies: ["ForgeCore"]),
        .target(name: "ForgeAudio", dependencies: ["ForgeCore", "ForgeScene"]),

        // Fachada: `import Forge` reexporta tudo.
        .target(
            name: "Forge",
            dependencies: ["ForgeCore", "ForgeScene", "ForgeSKS", "ForgeRender", "ForgeInput", "ForgeAudio"]
        ),

        .executableTarget(name: "forge-cli", dependencies: ["ForgeCore", "ForgeScene", "ForgeSKS", "ForgeSKSExport", "ForgeJSON"]),

        // Infraestrutura de teste: imagens de referência (golden), render offscreen e benchmarks.
        // Não é produto do pacote; é usada pelos testes e por `forge-bench`.
        .target(name: "ForgeTesting", dependencies: ["ForgeCore"]),
        // App do editor (macOS): `swift run ForgeEditor [cena.forge.json]`. A lógica está em ForgeEditorCore.
        .executableTarget(name: "ForgeEditor", dependencies: ["ForgeEditorCore", "ForgeRender", "ForgeScene", "ForgeMath", "ForgeJSON"]),
        // Fase 4: jogo de demonstração feito só com o Forge ("Coin Dash").
        .target(name: "ForgeDemoGame", dependencies: ["ForgeCore", "ForgeScene", "ForgeRender", "ForgeInput", "ForgePhysics", "ForgeMath"]),
        .executableTarget(name: "ForgeDemo", dependencies: ["ForgeDemoGame", "ForgeRender"]),
        .executableTarget(name: "forge-bench", dependencies: ["ForgeTesting", "ForgeCore"]),

        // Spikes da Fase 0 (descartáveis).
        .target(name: "ForgeRenderSpike", dependencies: ["ForgeTesting"]),   // S1: sprites com textura
        .executableTarget(name: "SpriteSpike", dependencies: ["ForgeRenderSpike", "ForgeTesting"]),
        .target(name: "ForgeDisplaySpike", dependencies: ["ForgeTesting"]),   // S2: loop de exibição
        .executableTarget(name: "DisplaySpike", dependencies: ["ForgeDisplaySpike", "ForgeTesting"]),
        .target(name: "ForgeTextSpike"),   // S3: texto com Core Text
        .executableTarget(name: "TextSpike", dependencies: ["ForgeTextSpike"]),
        .executableTarget(name: "JSONSpike", dependencies: ["ForgeJSON"]),
        .executableTarget(name: "InputSpike", dependencies: ["ForgeInput"]),
        .target(name: "ForgePhysics", dependencies: ["ForgeCore", "ForgeScene"]),   // port do GodotPhysics2D (S6) + ponte com o ECS
        .executableTarget(name: "PhysicsSpike", dependencies: ["ForgePhysics"]),
        .macro(
            name: "ForgeSceneMacros",   // S8: registro de componentes
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ]
        ),
        .target(name: "ForgeLiveEditSpike", dependencies: ["ForgeScene", "ForgeJSON"]),   // S7: live edit
        .target(name: "ForgeAudioSpike"),   // S9: áudio
        .executableTarget(name: "sks-fixture-gen"),   // 2.0: gera .sks próprios com SpriteKit (só macOS)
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
        .testTarget(name: "ForgePhysicsTests", dependencies: ["ForgePhysics", "ForgeScene", "ForgeCore"]),
        .testTarget(
            name: "ForgeTestingTests",
            dependencies: ["ForgeTesting", "ForgeCore"],
            exclude: ["Goldens"]   // lidas por caminho (#filePath), não empacotadas como recursos
        ),
    ],
    swiftLanguageModes: [.v6]
)
