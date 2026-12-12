# The macOS 12 branch

A build of the screens that runs on macOS 12 with only the Command Line Tools
installed — no Xcode, no upgrade.

```sh
swift run FocusDemo
```

## Why this branch exists

`main` targets Swift 5.9 and macOS 13, which needs Xcode 15. The oldest macOS
that runs Xcode 14 is 12.5, and Xcode 14.3 onward needs macOS 13 — so on macOS
12.1 the ceiling is Xcode 13.3.1 and Swift 5.6. This branch drops to Swift 5.5
so the stock Command Line Tools can build it.

## What is missing here

- **The test target.** The Command Line Tools ship no `xctest`, and SwiftPM
  will not plan a build for a package that declares tests without it. That is
  the error this branch exists to get around. The tests still run on `main`,
  in CI.
- **`#Preview`.** A Swift 5.9 macro, so Xcode canvas previews are gone. The
  demo window is the way to see the screens here.
- **Letter spacing.** `Text.kerning` is iOS 16 / macOS 13. Headlines are very
  slightly looser than the design calls for.
- **iOS.** The 5.5 toolchain has no iOS 16 SDK, so the package is macOS-only
  on this branch.

## This is a dead end, deliberately

Nothing in the real product can be built from here. `FamilyControls`,
`DeviceActivity` and `ManagedSettings` need iOS 16 and a physical device, which
needs Xcode 15+, which needs macOS 14 or later.

A 2019 MacBook Pro runs macOS Sequoia, so the upgrade path is open. Once that
is done, use `main` and let this branch rot.
