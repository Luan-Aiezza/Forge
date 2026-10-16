// swift-tools-version: 6.0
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
    targets: [
        // Sem Metal: testável em CI sem GPU.
        .target(name: "ForgeCore"),
        .target(name: "ForgeScene", dependencies: ["ForgeCore"]),
        .target(name: "ForgeSKS", dependencies: ["ForgeCore", "ForgeScene"]),

        // Dependem de frameworks da Apple.
        .target(name: "ForgeRender", dependencies: ["ForgeCore", "ForgeScene"]),
        .target(name: "ForgeInput", dependencies: ["ForgeCore"]),
        .target(name: "ForgeAudio", dependencies: ["ForgeCore"]),

        // Fachada: `import Forge` reexporta tudo.
        .target(
            name: "Forge",
            dependencies: ["ForgeCore", "ForgeScene", "ForgeSKS", "ForgeRender", "ForgeInput", "ForgeAudio"]
        ),

        .executableTarget(name: "forge-cli", dependencies: ["ForgeCore", "ForgeScene", "ForgeSKS"]),

        // Spikes da Fase 0 (descartáveis).
        .executableTarget(name: "SKSProbe"),
        .executableTarget(name: "MetalSpike"),
        .executableTarget(name: "ECSSpike", dependencies: ["ForgeCore"]),

        .testTarget(name: "ForgeCoreTests", dependencies: ["ForgeCore"]),
        .testTarget(name: "ForgeSceneTests", dependencies: ["ForgeScene"]),
        .testTarget(name: "ForgeSKSTests", dependencies: ["ForgeSKS"]),
    ],
    swiftLanguageModes: [.v6]
)
