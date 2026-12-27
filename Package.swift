// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Breve",
    platforms: [.macOS(.v15)],
    dependencies: [
        // traits: [] leaves out text-to-speech and diarization, which Breve never uses.
        .package(url: "https://github.com/FluidInference/FluidAudio", exact: "0.18.8", traits: [])
    ],
    targets: [
        // Pure logic, no UI and no system permissions, so it can be unit tested.
        .target(name: "BreveCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(
            name: "Breve",
            dependencies: ["BreveCore", .product(name: "FluidAudio", package: "FluidAudio")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "BreveCoreTests", dependencies: ["BreveCore"]),
    ]
)
