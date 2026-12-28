// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MIND",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "MIND", targets: ["MIND"])],
    targets: [
        .target(name: "MindCore"),
        .executableTarget(name: "MIND", dependencies: ["MindCore"]),
        .testTarget(name: "MindCoreTests", dependencies: ["MindCore"])
    ]
)
