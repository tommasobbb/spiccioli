// swift-tools-version: 6.2
// SpiccioliStore: the device's own copy of the user's data, in SQLite through GRDB, so the app
// works offline. It applies what the server sends (GET /v1/changes), keeps the user's edits in
// an outbox until the server has them (POST /v1/changes), and runs that sync (SyncEngine).
// It knows nothing about HTTP: the server is behind the `ChangesRemote` protocol.

import PackageDescription

let package = Package(
    name: "SpiccioliStore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "SpiccioliStore", targets: ["SpiccioliStore"])
    ],
    dependencies: [
        .package(path: "../SpiccioliCore"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "SpiccioliStore",
            dependencies: ["SpiccioliCore", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(name: "SpiccioliStoreTests", dependencies: ["SpiccioliStore"]),
    ]
)
