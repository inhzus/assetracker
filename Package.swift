// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "AsseTracker",
    platforms: [.macOS(.v27)],
    targets: [
        .target(name: "AsseCore"),
        .executableTarget(name: "AsseTracker", dependencies: ["AsseCore"]),
        .testTarget(name: "AsseCoreTests", dependencies: ["AsseCore"]),
    ]
)
