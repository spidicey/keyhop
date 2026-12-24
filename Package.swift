// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Keyhop",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "KeyhopCore"),
        .executableTarget(name: "Keyhop", dependencies: ["KeyhopCore"]),
        .testTarget(name: "KeyhopCoreTests", dependencies: ["KeyhopCore"]),
    ]
)
