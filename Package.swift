// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Frictionless",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "FrictionlessCore", targets: ["FrictionlessCore"]),
        .library(name: "FrictionlessUI", targets: ["FrictionlessUI"]),
    ],
    targets: [
        // Sampling, history, formatting and the character-grid renderer. No AppKit.
        .target(name: "FrictionlessCore"),
        // Draws a character grid in an NSView.
        .target(name: "FrictionlessUI", dependencies: ["FrictionlessCore"]),
        // Renders App Store artwork from the real UI code. Never shipped.
        .executableTarget(name: "promo", dependencies: ["FrictionlessCore", "FrictionlessUI"]),
        // Prints live readings next to Apple's own command-line tools. Never shipped.
        .executableTarget(name: "verify", dependencies: ["FrictionlessCore"]),
        .testTarget(name: "FrictionlessCoreTests", dependencies: ["FrictionlessCore"]),
    ],
    swiftLanguageModes: [.v6]
)
