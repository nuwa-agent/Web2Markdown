// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Web2Markdown",
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.7.1"),
        .package(url: "https://github.com/apple/swift-markdown", from: "0.8.0"),
        .package(url: "https://github.com/jectivex/JXKit.git", .upToNextMajor(from: "3.0.0")),

    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "Web2Markdown",
            dependencies: [
                .product(name: "Markdown", package: "swift-markdown"),
                .product(name: "JXKit", package: "JXKit"),
            ],
            path: "Sources/Web2Markdown",
            exclude: ["README.md"]
        ),
        .executableTarget(
            name: "web2md",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ],
            path: "web2md",
            exclude: ["README.md"]
        ),
    ]
)
