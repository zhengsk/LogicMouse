// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LogicMouse",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "LogicMouseCore"),
        .executableTarget(name: "LogicMouse", dependencies: ["LogicMouseCore"]),
        .executableTarget(name: "lmctl", dependencies: ["LogicMouseCore"]),
        .testTarget(name: "LogicMouseCoreTests", dependencies: ["LogicMouseCore"]),
    ]
)
