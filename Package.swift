// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Belowdeck",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Belowdeck", targets: ["Belowdeck"]),
        .library(name: "BelowdeckCore", targets: ["BelowdeckCore"]),
    ],
    targets: [
        .target(name: "BelowdeckCore"),
        .executableTarget(
            name: "Belowdeck",
            dependencies: ["BelowdeckCore"]
        ),
        .testTarget(
            name: "BelowdeckCoreTests",
            dependencies: ["BelowdeckCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
