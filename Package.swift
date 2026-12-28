// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Yardmaster",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "YardmasterCore"),
        .executableTarget(name: "Yardmaster", dependencies: ["YardmasterCore"]),
        .testTarget(name: "YardmasterCoreTests", dependencies: ["YardmasterCore"]),
    ]
)
