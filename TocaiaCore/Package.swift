// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TocaiaCore",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(name: "TocaiaCore", targets: ["TocaiaCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/modelcontextprotocol/swift-sdk", from: "0.12.1"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
        .package(url: "https://github.com/rensbreur/SwiftTUI.git", branch: "main"),
    ],
    targets: [
        .target(
            name: "TocaiaCore",
            dependencies: [
                .product(name: "MCP", package: "swift-sdk"),
            ],
            path: "Sources/TocaiaCore"
        ),
        .executableTarget(
            name: "echo-mcp",
            dependencies: [
                .product(name: "MCP", package: "swift-sdk"),
            ],
            path: "Tests/TocaiaCoreTests/Fixtures/echo-mcp"
        ),
        .executableTarget(
            name: "tocaiactl",
            dependencies: [
                "TocaiaCore",
                .product(name: "MCP", package: "swift-sdk"),
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "SwiftTUI", package: "SwiftTUI"),
            ],
            path: "Sources/tocaiactl"
        ),
        .testTarget(
            name: "tocaiactlTests",
            dependencies: [
                "tocaiactl",
                "TocaiaCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "Tests/tocaiactlTests"
        ),
        .testTarget(
            name: "TocaiaCoreTests",
            dependencies: [
                "TocaiaCore",
                .product(name: "MCP", package: "swift-sdk"),
            ],
            path: "Tests/TocaiaCoreTests",
            exclude: ["Fixtures"]
        ),
    ]
)
