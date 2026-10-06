// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GIFDeckCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "GIFDeckCore", targets: ["GIFDeckCore"])],
    targets: [
        .target(name: "GIFDeckCore"),
        .testTarget(name: "GIFDeckCoreTests", dependencies: ["GIFDeckCore"])
    ]
)
