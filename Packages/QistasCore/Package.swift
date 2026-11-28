// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "QistasCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "QistasCore", targets: ["QistasCore"]),
    ],
    targets: [
        .target(name: "QistasCore"),
        .testTarget(name: "QistasCoreTests", dependencies: ["QistasCore"]),
    ]
)
