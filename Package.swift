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
        .library(name: "FocusKit", targets: ["FocusKit"]),
        .library(name: "FocusUI", targets: ["FocusUI"]),
        .executable(name: "FocusDemo", targets: ["FocusDemo"])
    ],
    targets: [
        .target(name: "FocusCore"),

        // The current product: activities the person declares, the schedule
        // rules Screen Time forces, and session records. Depends on FocusCore
        // only for the completion rule, which is vector-tested against the
        // Python reference and must not be reimplemented here.
        .target(name: "FocusKit", dependencies: ["FocusCore"]),
        .target(name: "FocusUI", dependencies: ["FocusCore"]),
        .executableTarget(name: "FocusDemo", dependencies: ["FocusCore", "FocusUI"]),
        .testTarget(name: "FocusKitTests", dependencies: ["FocusKit", "FocusCore"]),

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
