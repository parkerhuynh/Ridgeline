// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ridgeline",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "RidgelineCore"),
        .executableTarget(name: "Ridgeline", dependencies: ["RidgelineCore"]),
        .executableTarget(name: "RidgelineCheck", dependencies: ["RidgelineCore"]),
    ]
)
