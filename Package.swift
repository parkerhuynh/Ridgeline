// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Ridgeline",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "RidgelineCore"),
        .target(name: "CVoice"), // these two are Vantage's own code, kept the same as in its repo
        .target(name: "VantageCore"),
        .executableTarget(name: "Ridgeline", dependencies: ["RidgelineCore", "VantageCore", "CVoice"]),
        .executableTarget(name: "RidgelineCheck", dependencies: ["RidgelineCore"]),
    ]
)
