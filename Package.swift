// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "FoldSpace",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "FoldSpace", targets: ["FoldSpace"])],
    targets: [
        .executableTarget(name: "FoldSpace"),
        .executableTarget(name: "FoldSpaceCheck"),
        .testTarget(name: "FoldSpaceTests", dependencies: ["FoldSpace"])
    ]
)
