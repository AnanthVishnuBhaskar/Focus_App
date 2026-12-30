import Combine
import SwiftUI

#if canImport(AppKit)
import AppKit
#endif
import FocusKit
import FocusUI

/// A macOS window to look at the screens in while they are being built.
///
/// Not the product. The product is an iPhone app that reminds and enforces,
/// neither of which a Mac can do — this exists so the screens can be seen
/// without an iPhone, a provisioning profile and a cable.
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
                .frame(minWidth: 420, minHeight: 760)
                .preferredColorScheme(.dark)
        }
    }
}

private enum Showing {
    case today
    case editing(Activity)
}

private struct DemoRoot: View {

    @StateObject private var store: FocusStore = {
        let schedule = Samples.schedule()
        return FocusStore(
            schedule: schedule,
            records: Samples.yesterday(for: schedule)
        )
    }()

    @State private var showing: Showing = .today

    /// The app follows the clock, so the demo has to tick or nothing ever
    /// changes on screen.
    private let clock = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some View {
        Group {
            switch showing {
            case .today:
                TodayScreen(
                    store: store,
                    open: { showing = .editing($0) },
                    add: { showing = .editing(blank()) }
                )

            case .editing(let activity):
                ActivityScreen(
                    store: store,
                    activity: activity,
                    onSave: { showing = .today },
                    onCancel: { showing = .today }
                )
            }
        }
        .onReceive(clock) { now in
            // Only while the day is on screen. The clock has nothing to say to
            // a form, and letting it through would redraw whatever is being
            // typed into one.
            if case .today = showing { store.now = now }
        }
    }

    /// A new activity starts an hour from now, which is nearly always closer to
    /// what someone wants than midnight.
    private func blank() -> Activity {
        let start = store.timeNow.adding(minutes: 60 - store.timeNow.minute)
        return Activity(
            name: "",
            start: start,
            end: start.adding(minutes: 60),
            days: [store.today],
            leadMinutes: 30
        )
    }
}
