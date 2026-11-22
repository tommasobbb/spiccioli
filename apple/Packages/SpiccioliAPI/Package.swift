// swift-tools-version: 6.2
// SpiccioliAPI: talks to the Spiccioli server. `make openapi` writes openapi/openapi.json from
// the backend and generates Sources/SpiccioliAPI/Generated from it (committed, never edited by
// hand: no build plugin runs third-party code at build time). The app uses only the hand-written
// `SpiccioliClient`, which turns API strings into Money and CalendarDay.

import PackageDescription

let package = Package(
    name: "SpiccioliAPI",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SpiccioliAPI", targets: ["SpiccioliAPI"])
    ],
    dependencies: [
        .package(path: "../SpiccioliCore"),
        .package(url: "https://github.com/apple/swift-openapi-runtime", from: "1.13.4"),
        .package(url: "https://github.com/apple/swift-openapi-urlsession", from: "1.4.0"),
        .package(url: "https://github.com/apple/swift-http-types", from: "1.8.0"),
    ],
    targets: [
        .target(
            name: "SpiccioliAPI",
            dependencies: [
                "SpiccioliCore",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "OpenAPIURLSession", package: "swift-openapi-urlsession"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ]
        ),
        .testTarget(
            name: "SpiccioliAPITests",
            dependencies: [
                "SpiccioliAPI",
                .product(name: "OpenAPIRuntime", package: "swift-openapi-runtime"),
                .product(name: "HTTPTypes", package: "swift-http-types"),
            ]
        ),
    ]
)
