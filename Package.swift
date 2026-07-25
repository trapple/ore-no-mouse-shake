// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ore-no-mouse-shake",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "ore-no-mouse-shake", targets: ["OreNoMouseShakeApp"]),
    ],
    targets: [
        .target(name: "ShakeDetection"),
        .target(name: "MouseShakeKit", dependencies: ["ShakeDetection"]),
        .executableTarget(name: "OreNoMouseShakeApp", dependencies: ["MouseShakeKit"]),
        .testTarget(name: "ShakeDetectionTests", dependencies: ["ShakeDetection"]),
        .testTarget(name: "MouseShakeKitTests", dependencies: ["MouseShakeKit"]),
    ]
)
