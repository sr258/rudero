// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RowerKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "RowerKit", targets: ["RowerKit"])],
    targets: [
        .target(name: "RowerKit"),
        .testTarget(name: "RowerKitTests", dependencies: ["RowerKit"]),
    ]
)
