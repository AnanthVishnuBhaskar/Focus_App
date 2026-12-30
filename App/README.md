# The iPhone app

`App/FocusApp.swift` is the whole app target: it hosts `RootScreen`, keeps the
schedule in a file, asks for notification permission, and registers the
reminders. Everything else is the package.

SwiftPM cannot produce an app bundle, so an Xcode project has to exist. It is
not generated from anything checked in — XcodeGen has a standing bug where a
local package becomes a file reference rather than a package reference and the
build fails with *Missing package product*, so the project is made once by hand
and committed.

## Making it, once

1. **Xcode → File → New → Project → iOS → App.**
   - Product Name: `Focus`
   - Interface: **SwiftUI**, Language: **Swift**
   - Storage: **None**, and leave tests off
   - Save it as `ios/` beside `Package.swift`, not inside `App/`.

2. **Delete the two files the template writes** — `FocusApp.swift` and
   `ContentView.swift` → *Move to Trash*. The template's `FocusApp.swift` holds
   its own `@main`, and two of those do not compile.

3. **Add the real source.** Drag **`App/FocusApp.swift`** and
   **`App/Assets.xcassets`** onto the project — those two, not the whole `App`
   folder, which would add this README as a bundle resource. Tick *Create
   groups* and *Add to target: Focus*, and **untick *Copy items if needed*** so
   the repo stays the one source.

   If Xcode made its own `Assets.xcassets` as well, delete that one, or the two
   icon sets collide and the build fails on a duplicate `AppIcon`.

4. **Add the package.** Project → *Package Dependencies* → **+** → *Add Local…*
   → choose the repository root, the folder holding `Package.swift`. Xcode
   resolves it and lists `FocusCore`, `FocusKit`, `FocusUI`.

5. **Link it.** Target `Focus` → *General* → *Frameworks, Libraries, and
   Embedded Content* → **+** → add **FocusUI** and **FocusKit**.

6. **Sign it.** Target → *Signing & Capabilities* → tick *Automatically manage
   signing* and pick your name (Personal Team) as the Team. Give the bundle
   identifier something nobody else owns, e.g. `com.<yourname>.focus`.

**Add no capabilities.** In particular not Family Controls: requesting an
entitlement that has not been granted makes the app refuse to sign at all, and a
Personal Team cannot be granted it. This build reminds; it does not enforce.

## Running it on the phone

Plug the iPhone in, trust the Mac, pick it in Xcode's destination menu, press
Run. The first launch fails to open with *Untrusted Developer* until the phone is
told otherwise: **Settings → General → VPN & Device Management → your Apple
Account → Trust**.

## What a free Personal Team costs

Apple's limits, not ours:

- **Three apps per device**, and provisioning profiles **expire seven days from
  issuance** — after that the app stops opening and has to be rebuilt and
  reinstalled from Xcode. A paid account ($99/yr) moves that to about a year.
- **No Family Controls**, so no shielding, and no Push or iCloud either. Local
  notifications need no capability at all, which is why the reminders work.

## What works on the phone today

Declaring activities, editing and deleting them, the schedule surviving a
relaunch, and a real notification arriving at the lead time before each session.

Not: anything going out of focus. See *Open, and blocking* in `CLAUDE.md`.
