// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HeYing",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "HeYingCore", targets: ["HeYingCore"]),
        .executable(name: "HeYingApp", targets: ["HeYingApp"])
    ],
    targets: [
        .target(
            name: "HeYingCore",
            path: "Sources/HeYingCore"
        ),
        .executableTarget(
            name: "HeYingApp",
            dependencies: ["HeYingCore"],
            path: "Sources/HeYingApp"
        ),
        .testTarget(
            name: "HeYingCoreTests",
            dependencies: ["HeYingCore"],
            path: "Tests/HeYingCoreTests",
            exclude: ["Support"]
        ),
        .testTarget(
            name: "HeYingAppTests",
            dependencies: ["HeYingApp"],
            path: "Tests/HeYingAppTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
