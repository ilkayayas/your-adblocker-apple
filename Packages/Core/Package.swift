// swift-tools-version: 6.0
import PackageDescription

// Code shared by the app and every extension. Foundation only: it must stay
// small because it is linked into memory-constrained extensions.
let package = Package(
    name: "Core",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Core", targets: ["Core"]),
    ],
    targets: [
        .target(name: "Core"),
        .testTarget(name: "CoreTests", dependencies: ["Core"]),
    ]
)
