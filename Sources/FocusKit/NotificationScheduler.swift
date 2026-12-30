import Foundation

#if canImport(UserNotifications)
import UserNotifications

/// Hands the plans to the system.
///
/// This is the only part of the reminder that cannot be tested here: it needs a
/// real app bundle to do anything at all. So it is kept to the smallest thing
/// that works, with every decision made in `Reminders.plans(for:)` above it.
///
/// Note what is *not* here: `DeviceActivity`. A reminder is an ordinary local
/// notification, which needs no entitlement and no Apple approval, and the OS
/// has delivered them reliably for a decade. Only the shield needs the Screen
/// Time machinery, which is why this half can ship first.
public struct NotificationScheduler {

    private let center: UNUserNotificationCenter

    public init(center: UNUserNotificationCenter = .current()) {
        self.center = center
    }

    /// Asks once. Returns what the person decided, including on later launches
    /// where the system answers from what it already knows.
    @discardableResult
    public func requestPermission() async -> Bool {
        do {
            return try await center.requestAuthorization(options: [.alert, .sound])
        } catch {
            return false
        }
    }

    /// Replaces every reminder this app has with the ones the schedule implies.
    ///
    /// Clearing first is what keeps an edited activity from leaving its old
    /// reminder behind: the identifiers are stable per activity and weekday, so
    /// a changed time would otherwise fire twice.
    public func reschedule(for schedule: Schedule) async {
        center.removeAllPendingNotificationRequests()

        for plan in Reminders.plans(for: schedule) {
            let content = UNMutableNotificationContent()
            content.title = plan.title
            content.body = plan.body
            content.sound = .default

            var when = DateComponents()
            when.weekday = plan.weekday.calendarWeekday
            when.hour = plan.time.hour
            when.minute = plan.time.minute

            let request = UNNotificationRequest(
                identifier: plan.id,
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: true)
            )

            // A failure here is one reminder that will not fire, not a reason
            // to abandon the rest.
            try? await center.add(request)
        }
    }

    /// What the system is actually holding, for the harness that has to prove
    /// these fire before anything else is built on top of them.
    public func pending() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }
}
#endif
