// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Assetracker",
    platforms: [.macOS(.v27)],
    targets: [
        .target(name: "AssetrackerCore"),
        .executableTarget(name: "Assetracker", dependencies: ["AssetrackerCore"]),
        .testTarget(name: "AssetrackerCoreTests", dependencies: ["AssetrackerCore"]),
    ]
)
