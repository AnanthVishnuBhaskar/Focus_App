import Combine
import SwiftUI
import FocusKit
import FocusUI

/// The iPhone app.
///
/// Thin on purpose: the screens are `FocusUI`, the rules are `FocusKit`, and
/// this only connects them to the three things a real app has that a demo does
/// not — a file to keep the schedule in, permission to speak, and a clock.
///
/// What it deliberately does not have is the Family Controls entitlement. Asking
/// for one that has not been granted makes the app refuse to sign at all, so
/// until Apple grants it there is nothing to declare and nothing is shielded.
/// This build reminds. It does not enforce.
@main
struct FocusApp: App {

    /// Backed by a file, so what the person declares is still there tomorrow.
    @StateObject private var store = FocusStore(vault: Vault())

    /// A minute would do — the status bar and the countdown are the only things
    /// watching — but ten seconds costs nothing and keeps "in 1 min" honest.
    private let clock = Timer.publish(every: 10, on: .main, in: .common).autoconnect()

    var body: some Scene {
        WindowGroup {
            RootScreen(store: store)
                .onReceive(clock) { store.now = $0 }
                .task {
                    // Before anything can arrive, or a reminder that lands while
                    // the app is open is swallowed by iOS.
                    ForegroundNotifications.shared.install()

                    // Asked once, on the first launch that has not been answered.
                    // A refusal is the person's to make: the app still keeps the
                    // schedule and still shows the day, it just cannot speak.
                    await NotificationScheduler().requestPermission()
                }
                // Every change to the schedule, including the one that arrives
                // at launch from the file. Equality is not needed and Schedule
                // does not claim it: re-registering the same reminders is
                // cheap, and the scheduler clears before it adds.
                .onReceive(store.scheduleChanged) { schedule in
                    // Built inside the task rather than held as a property. The
                    // package is Swift 5, but this file compiles under the app
                    // target's own language version, which Xcode's template sets
                    // to 6 -- and under strict concurrency a stored scheduler
                    // holding a UNUserNotificationCenter cannot cross an await.
                    // Only the Schedule crosses, and Schedule is Sendable.
                    Task { await NotificationScheduler().reschedule(for: schedule) }
                }
        }
    }
}
