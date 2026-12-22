// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TeXCore",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "TeXCore", targets: ["TeXCore"]),
    ],
    targets: [
        .target(name: "TeXCore", path: "Sources/TeXCore"),
        .testTarget(name: "TeXCoreTests", dependencies: ["TeXCore"], path: "Tests/TeXCoreTests"),
    ]
)
