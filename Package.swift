// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "DynamicNotch",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NotchCore"),
        .executableTarget(name: "DynamicNotch", dependencies: ["NotchCore"]),
        .testTarget(name: "NotchCoreTests", dependencies: ["NotchCore"]),
    ]
)
