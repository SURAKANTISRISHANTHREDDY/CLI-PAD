// swift-tools-version: 5.9
import PackageDescription

var targets: [Target] = [
    .target(name: "EdgeTouchCore"),
    .testTarget(name: "EdgeTouchCoreTests", dependencies: ["EdgeTouchCore"]),
]
#if os(macOS)
targets.append(.executableTarget(
    name: "EdgeTouch",
    dependencies: ["EdgeTouchCore"],
    exclude: ["Resources"]
))
#endif

let package = Package(name: "EdgeTouch", platforms: [.macOS(.v14)], targets: targets)
