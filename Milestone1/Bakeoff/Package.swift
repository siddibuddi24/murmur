// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "Bakeoff",
    platforms: [.macOS(.v26)],
    dependencies: [
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0", traits: []),
        .package(url: "https://github.com/huggingface/swift-huggingface", from: "0.9.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.3.0"),
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: []),
        .package(path: "../../Murmur/Core"),
    ],
    targets: [
        .target(name: "Scoring", swiftSettings: [.swiftLanguageMode(.v5)]),
        // Needs no Metal compiler: Apple's model and the speech model.
        .executableTarget(name: "Check", dependencies: ["Scoring", .product(name: "FluidAudio", package: "FluidAudio")],
                          swiftSettings: [.swiftLanguageMode(.v5)]),
        // Needs Apple's Metal toolchain: the MLX rewrite models.
        .executableTarget(name: "Bakeoff", dependencies: [
            "Scoring",
            .product(name: "MurmurCore", package: "Core"),
            .product(name: "MLXLLM", package: "mlx-swift-lm"),
            .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
            .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
            .product(name: "HuggingFace", package: "swift-huggingface"),
            .product(name: "Tokenizers", package: "swift-transformers"),
        ], swiftSettings: [.swiftLanguageMode(.v5)]),
    ])
