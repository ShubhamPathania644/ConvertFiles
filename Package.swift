// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ConvertFiles",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ConvertFiles", targets: ["ConvertFiles"]),
        .library(name: "ConversionEngine", targets: ["ConversionEngine"]),
    ],
    targets: [
        // All conversion logic. No UI code; unit-tested.
        .target(name: "ConversionEngine", path: "Sources/ConversionEngine"),
        // SwiftUI macOS application.
        .executableTarget(
            name: "ConvertFiles",
            dependencies: ["ConversionEngine"],
            path: "Sources/ConvertFiles"
        ),
        .testTarget(
            name: "ConversionEngineTests",
            dependencies: ["ConversionEngine"],
            path: "Tests/ConversionEngineTests"
        ),
    ]
)
