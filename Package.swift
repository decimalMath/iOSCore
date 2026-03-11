// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "iOSCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "StateApp", targets: ["StateApp"]),
        .library(name: "Storage", targets: ["Storage"]),
    ],
    dependencies: [
        .package(url: "https://github.com/stephencelis/SQLite.swift.git", exact: "0.13.3"),
    ],
    targets: [
        .target(
            name: "StateApp",
            path: "iOSCore/Sources/StateApp"
        ),
        .target(
            name: "Storage",
            dependencies: [
                "StateApp",
                .product(name: "SQLite", package: "SQLite.swift"),
            ],
            path: "iOSCore/Sources/Storage"
        ),
        .testTarget(
            name: "StorageTests",
            dependencies: ["Storage", "StateApp"],
            path: "iOSCore/Tests/StorageTests"
        ),
    ]
)
