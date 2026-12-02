// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "DiskPulse",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "DiskPulse", targets: ["DiskPulse"])
    ],
    targets: [
        // Pure logic: rules, scanning, safety checks and moving to the Trash. No UI code.
        .target(name: "DiskPulseCore"),
        // The SwiftUI app.
        .executableTarget(
            name: "DiskPulse",
            dependencies: ["DiskPulseCore"]
        ),
        .testTarget(
            name: "DiskPulseCoreTests",
            dependencies: ["DiskPulseCore"]
        ),
        .testTarget(
            name: "DiskPulseTests",
            dependencies: ["DiskPulse", "DiskPulseCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
