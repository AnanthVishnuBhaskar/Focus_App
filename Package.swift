// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "FocusCore",
    // iOS 17 / macOS 14 for the scroll-position and scroll-target APIs the time
    // wheel is built on. Family Controls needs iOS 16 at the least, so nothing
    // the product depends on is lost by asking for one more.
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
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
        // The screens. FocusKit is the product's model; FocusCore comes with
        // it for the completion rule's own types.
        .target(name: "FocusUI", dependencies: ["FocusKit", "FocusCore"]),
        .executableTarget(name: "FocusDemo", dependencies: ["FocusKit", "FocusUI"]),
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
