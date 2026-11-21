// swift-tools-version: 6.2
// SpiccioliCore: the app's logic (rules, splits, advances...), with no UI,
// no networking and no persistence. Tested with `swift test`, no simulator needed.

import PackageDescription

let package = Package(
    name: "SpiccioliCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SpiccioliCore", targets: ["SpiccioliCore"])
    ],
    targets: [
        .target(name: "SpiccioliCore"),
        .testTarget(name: "SpiccioliCoreTests", dependencies: ["SpiccioliCore"]),
    ]
)
