// swift-tools-version: 5.9
import PackageDescription

// AdGuard DnsLibs (Apache-2.0): the DNS proxy that filters on the device inside
// the packet tunnel. AdGuard publishes current Apple builds only to its private
// registry; this is the newest public binary (2.8.45, 2026-03-25). It contains
// slices for iOS, the iOS simulator and macOS.
let package = Package(
    name: "DnsLibsBinary",
    platforms: [.iOS(.v13), .macOS(.v10_15)],
    products: [
        .library(name: "AGDnsProxy", targets: ["AGDnsProxy"]),
    ],
    targets: [
        .binaryTarget(
            name: "AGDnsProxy",
            url: "https://github.com/AdguardTeam/DnsLibs/releases/download/v2.8.45@swift-5/AGDnsProxy-apple-2.8.45.zip",
            checksum: "f9d0495427909b19376bfe6fead93af6c9acc401880fddf29de3dd89244c552b"
        ),
    ]
)
