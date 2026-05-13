// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Web2Markdown",
    platforms: [
        .macOS(.v13),
        .iOS(.v16),
    ],
    products: [
        .library(
            name: "Web2Markdown",
            targets: ["Web2Markdown"]
        ),
        .executable(
            name: "web2md",
            targets: ["web2md"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.7.1"),
        .package(url: "https://github.com/apple/swift-markdown", from: "0.8.0"),
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.6.0"),
        .package(url: "https://github.com/jectivex/JXKit.git", .upToNextMajor(from: "3.0.0")),
    ],
    targets: [
        .target(
            name: "Web2Markdown",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
                .product(name: "SwiftSoup", package: "SwiftSoup"),
                .product(name: "JXKit", package: "JXKit"),
            ],
            path: "Sources/Web2Markdown",
            exclude: ["README.md"]
        ),
        .executableTarget(
            name: "web2md",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .target(name: "Web2Markdown")
            ],
            path: "web2md",
            exclude: ["README.md"]
        ),
        .testTarget(
            name: "Web2MarkdownTests",
            dependencies: ["Web2Markdown"],
            path: "Tests/Web2MarkdownTests"
        ),
    ]
)
