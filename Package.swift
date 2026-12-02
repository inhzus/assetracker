// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AsseTracker",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "AsseCore"),
        .executableTarget(name: "AsseTracker", dependencies: ["AsseCore"]),
        .testTarget(name: "AsseCoreTests", dependencies: ["AsseCore"]),
    ]
)
