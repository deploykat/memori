// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MemoriKit",
    platforms: [.iOS(.v18), .macOS(.v14)],
    products: [.library(name: "MemoriKit", targets: ["MemoriKit"])],
    targets: [
        .target(name: "MemoriKit"),
        .testTarget(name: "MemoriKitTests", dependencies: ["MemoriKit"]),
    ]
)
