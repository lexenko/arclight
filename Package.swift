// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Arclight",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "arclight", targets: ["Arclight"]),
        .library(name: "ArclightCore", targets: ["ArclightCore"]),
    ],
    targets: [
        .target(
            name: "ArclightPrompts", path: "Prompts", exclude: ["README.md"],
            resources: [
                .copy("Constitution.md"), .copy("Skills"), .copy("Review"), .copy("Guide"),
                .copy("Runtime"), .copy("Studies"),
            ]),
        .target(name: "ArclightCore", dependencies: ["ArclightPrompts"]),
        .target(name: "ArclightMCP", dependencies: ["ArclightCore", "ArclightPrompts"]),
        .target(name: "ArclightEditor", dependencies: ["ArclightCore"]),
        .executableTarget(name: "Arclight", dependencies: ["ArclightCore", "ArclightMCP", "ArclightEditor"]),
        .testTarget(
            name: "ArclightCoreTests",
            dependencies: ["ArclightPrompts", "ArclightCore", "ArclightMCP", "ArclightEditor"]),
    ],
    swiftLanguageModes: [.v5]
)
