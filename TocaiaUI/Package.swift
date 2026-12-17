// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TocaiaUI",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15),
    ],
    products: [
        .library(name: "TocaiaUI", targets: ["TocaiaUI"]),
    ],
    dependencies: [
        .package(path: "../TocaiaCore"),
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "3.1.0"),
    ],
    targets: [
        .target(
            name: "TocaiaUI",
            dependencies: [
                "TocaiaCore",
                "KeyboardShortcuts",
            ],
            path: "Sources/TocaiaUI"
        ),
        .testTarget(
            name: "TocaiaUITests",
            dependencies: [
                "TocaiaUI",
                "TocaiaCore",
            ],
            path: "Tests/TocaiaUITests"
        ),
    ]
)
