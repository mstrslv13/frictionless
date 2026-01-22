// swift-tools-version: 5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "Frictionless",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "Frictionless",
            targets: ["Frictionless"]),
    ],
    targets: [
        .executableTarget(
            name: "Frictionless",
            path: "FrictionlessMonitor/FrictionlessMonitor",
            resources: [
                .process("Resources"),
                .process("Assets.xcassets")
            ]),
        .testTarget(
            name: "FrictionlessTests",
            dependencies: ["Frictionless"]),
    ]
)
