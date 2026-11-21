// swift-tools-version: 6.2
// Development tools, kept out of the app's package graph. Used by `make openapi`:
//   swift run --package-path apple/Tools swift-openapi-generator generate ...
// The generated client is committed, so building the app runs no third-party plugin.

import PackageDescription

let package = Package(
    name: "SpiccioliTools",
    dependencies: [
        .package(url: "https://github.com/apple/swift-openapi-generator", exact: "1.14.4")
    ],
    targets: []
)
