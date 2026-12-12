// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FocusCore",
    platforms: [
        .iOS(.v16),
        .macOS(.v13)
    ],
    products: [
        .library(name: "FocusCore", targets: ["FocusCore"]),
        .library(name: "FocusUI", targets: ["FocusUI"]),
        .executable(name: "FocusDemo", targets: ["FocusDemo"])
    ],
    targets: [
        .target(name: "FocusCore"),
        .target(name: "FocusUI", dependencies: ["FocusCore"]),
        .executableTarget(name: "FocusDemo", dependencies: ["FocusCore", "FocusUI"]),
        .testTarget(
            name: "FocusCoreTests",
            dependencies: ["FocusCore"],
            resources: [
                .copy("Vectors.json"),
                .copy("PlaceVectors.json")
            ]
        )
    ]
)
