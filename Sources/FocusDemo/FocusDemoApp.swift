import Combine
import SwiftUI

#if canImport(AppKit)
import AppKit
#endif
import FocusKit
import FocusUI

/// A phone on a desk, for looking at the screens before there is a phone.
///
/// Not the product. The product is an iPhone app that reminds and enforces,
/// neither of which a Mac can do — this exists so the screens can be seen
/// without a developer account, a provisioning profile and a cable.
@main
struct FocusDemoApp: App {

    init() {
        #if canImport(AppKit)
        // `swift run` produces a bare executable, not an .app bundle, so macOS
        // treats it as a command-line tool that happens to have windows: the
        // window opens and the mouse works, but the process never becomes the
        // active application, so every keystroke goes to the terminal that
        // launched it. Nothing is wrong with the views.
        //
        // This runs before NSApplicationMain, so the work is queued until
        // there is an application to talk to.
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.regular)
            if #available(macOS 14.0, *) {
                NSApp.activate()
            } else {
                NSApp.activate(ignoringOtherApps: true)
            }
            NSApp.windows.first?.makeKeyAndOrderFront(nil)
        }
        #endif
    }

    var body: some Scene {
        WindowGroup("Focus") {
            DemoRoot()
                .frame(minWidth: 320, minHeight: 440)
                .preferredColorScheme(.dark)
        }
    }
}

private struct DemoRoot: View {

    @StateObject private var store: FocusStore = {
        let schedule = Samples.schedule()
        return FocusStore(
            schedule: schedule,
            records: Samples.yesterday(for: schedule)
        )
    }()

    /// The app follows the clock, and the status bar shows it, so the demo has
    /// to tick or the phone reads the wrong time.
    private let clock = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some View {
        PhoneFrame {
            RootScreen(store: store)
        }
        .onReceive(clock) { store.now = $0 }
    }
}

/// An iPhone-shaped hole to put the app in.
///
/// The screen is laid out at a real phone's point size — 393 × 852, an iPhone 16
/// Pro — so type, spacing and touch targets are the sizes they will really be.
/// Only the finished picture is scaled, and only when the window is too small to
/// show it whole, which a 13-inch laptop usually is. Measuring the design in a
/// window that merely happens to be phone-ish would measure the window.
private struct PhoneFrame<Content: View>: View {

    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    private let screen = CGSize(width: 393, height: 852)
    private let bezel: CGFloat = 13
    private let margin: CGFloat = 28

    var body: some View {
        GeometryReader { space in
            let whole = CGSize(
                width: screen.width + bezel * 2,
                height: screen.height + bezel * 2
            )
            let room = CGSize(
                width: max(1, space.size.width - margin * 2),
                height: max(1, space.size.height - margin * 2)
            )
            let scale = min(1, room.width / whole.width, room.height / whole.height)

            phone
                .frame(width: whole.width, height: whole.height)
                .scaleEffect(scale)
                .frame(width: space.size.width, height: space.size.height)
        }
        .background(Color(white: 0.07))
    }

    private var phone: some View {
        content
            .frame(width: screen.width, height: screen.height)
            .clipShape(RoundedRectangle(cornerRadius: 44, style: .continuous))
            .padding(bezel)
            .background(
                RoundedRectangle(cornerRadius: 44 + bezel, style: .continuous)
                    .fill(Color(white: 0.13))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 44 + bezel, style: .continuous)
                    .stroke(Color(white: 0.28), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.6), radius: 24, y: 10)
    }
}
