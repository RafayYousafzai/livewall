// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LiveWall",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .library(name: "LiveWallCore", targets: ["LiveWallCore"]),
        .executable(name: "LiveWall", targets: ["LiveWall"])
    ],
    targets: [
        .target(
            name: "LiveWallCore",
            path: "Sources/LiveWallCore",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "LiveWall",
            dependencies: ["LiveWallCore"],
            path: "Sources/LiveWall"
        ),
        .testTarget(
            name: "LiveWallCoreTests",
            dependencies: ["LiveWallCore"],
            path: "Tests/LiveWallCoreTests"
        )
    ]
)
