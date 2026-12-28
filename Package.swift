// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "lampbar",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "LampKit"),
        .executableTarget(name: "LampBar", dependencies: ["LampKit"]),
        .executableTarget(name: "lamp", dependencies: ["LampKit"]),
        .testTarget(name: "LampKitTests", dependencies: ["LampKit"]),
    ]
)
