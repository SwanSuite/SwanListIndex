// swift-tools-version: 6.0
//
//  Package.swift
//  SwanListIndex
//
//  Copyright © 2026 SwanSuite. Licensed under the MIT License.
//

import PackageDescription

let package = Package(
    name: "SwanListIndex",
    platforms: [.macOS(.v13), .iOS(.v16), .tvOS(.v16), .watchOS(.v9)],
    products: [.library(name: "SwanListIndex", targets: ["SwanListIndex"])],
    dependencies: [
        .package(url: "https://github.com/SwanSuite/SwanCore", from: "1.1.0"),
        .package(url: "https://github.com/SwanSuite/SwanList", from: "1.2.0"),
        .package(url: "https://github.com/SwanSuite/SwanTree", from: "1.1.0")
    ],
    targets: [
        .target(
            name: "SwanListIndex",
            dependencies: [
                .product(name: "SwanCore", package: "SwanCore"),
                .product(name: "SwanList", package: "SwanList"),
                .product(name: "SwanTree", package: "SwanTree")
            ],
            path: "Sources"
        ),
        .testTarget(
            name: "SwanListIndexTests",
            dependencies: [
                "SwanListIndex",
                .product(name: "SwanCore", package: "SwanCore"),
                .product(name: "SwanList", package: "SwanList"),
                .product(name: "SwanTree", package: "SwanTree")
            ],
            path: "Tests"
        )
    ]
)
