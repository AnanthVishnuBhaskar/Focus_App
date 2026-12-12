// swift-tools-version:5.5
import PackageDescription

// macOS 12 / Swift 5.5 branch. See README-macos12.md.
//
// Differences from main: no test target (Command Line Tools ship no xctest,
// and SwiftPM refuses to plan a build without it), macOS 12 rather than 13,
// and no iOS platform, since the Swift 5.5 toolchain has no iOS 16 SDK.
let package = Package(
    name: "FocusCore",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .library(name: "FocusCore", targets: ["FocusCore"]),
        .library(name: "FocusUI", targets: ["FocusUI"]),
        .executable(name: "FocusDemo", targets: ["FocusDemo"])
    ],
    targets: [
        .target(name: "FocusCore"),
        .target(name: "FocusUI", dependencies: ["FocusCore"]),
        .executableTarget(name: "FocusDemo", dependencies: ["FocusCore", "FocusUI"])
    ]
)
