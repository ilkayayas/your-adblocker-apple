// swift-tools-version: 6.0
import PackageDescription

// Rule conversion with AdGuard's SafariConverterLib (GPL-3.0). Linked by the app
// only: content blockers never convert, they serve pre-built files.
let package = Package(
    name: "Conversion",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "Conversion", targets: ["Conversion"]),
    ],
    dependencies: [
        .package(path: "../Core"),
        .package(url: "https://github.com/AdguardTeam/SafariConverterLib.git", exact: "4.3.2"),
    ],
    targets: [
        .target(
            name: "Conversion",
            dependencies: [
                "Core",
                .product(name: "ContentBlockerConverter", package: "SafariConverterLib"),
            ]
        ),
        // Developer tool: plans real filter files against a budget and prints sizes.
        .executableTarget(name: "plan-check", dependencies: ["Conversion", "Core"]),
        .testTarget(name: "ConversionTests", dependencies: ["Conversion", "Core"]),
    ]
)
