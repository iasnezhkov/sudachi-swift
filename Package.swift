// swift-tools-version: 6.0
import PackageDescription

// NOTE: `url` and `checksum` below are rewritten automatically by the release
// workflow (.github/workflows/release.yml) on each tagged release. Between
// releases they track the latest published tag; local development and tests
// use swift/Sudachi/Package.swift, which links the locally built
// build/Sudachi.xcframework instead.
let package = Package(
    name: "sudachi-swift",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
        .visionOS(.v1),
    ],
    products: [
        .library(name: "Sudachi", targets: ["Sudachi"]),
    ],
    targets: [
        .binaryTarget(
            name: "sudachi_swiftFFI",
            url: "https://github.com/iasnezhkov/sudachi-swift/releases/download/v0.3.1/Sudachi.xcframework.zip",
            checksum: "7ed80700dd68500dc1f8b1f7d31b68d1681dac7190f96920ce86e516cddefaab"
        ),
        .target(
            name: "Sudachi",
            dependencies: ["sudachi_swiftFFI"],
            path: "swift/Sudachi/Sources/Sudachi"
        ),
        .testTarget(
            name: "SudachiTests",
            dependencies: ["Sudachi"],
            path: "swift/Sudachi/Tests/SudachiTests"
        ),
    ]
)
