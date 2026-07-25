// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ore-no-mouse-shake",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "ShakeDetection"),
        .testTarget(name: "ShakeDetectionTests", dependencies: ["ShakeDetection"]),
    ]
)
