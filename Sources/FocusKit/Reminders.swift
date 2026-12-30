import Foundation

/// One notification the system should be holding for us.
///
/// This is deliberately a plain value with no `UserNotifications` in it. What
/// to schedule is worth testing; handing it to the system is four lines that
/// need a real app bundle to run at all.
public struct ReminderPlan: Hashable, Sendable {
    /// Stable across rescheduling, so re-registering replaces this reminder
    /// rather than adding a second one beside it.
    public let id: String

    public let activityID: Activity.ID
    public let title: String
    public let body: String
    public let weekday: Weekday
    public let time: TimeOfDay

    public init(
        id: String,
        activityID: Activity.ID,
        title: String,
        body: String,
        weekday: Weekday,
        time: TimeOfDay
    ) {
        self.id = id
        self.activityID = activityID
        self.title = title
        self.body = body
        self.weekday = weekday
        self.time = time
    }
}

public enum Reminders {

    /// What the notification says. Short, because a lock screen is not a place
    /// to explain yourself, and it says what is about to happen rather than
    /// asking anything.
    static func body(for activity: Activity) -> String {
        let when: String
        switch activity.leadMinutes {
        case ..<60:
            when = "\(activity.leadMinutes) minutes"
        case 60:
            when = "An hour"
        case 120:
            when = "Two hours"
        default:
            let hours = Double(activity.leadMinutes) / 60
            when = hours == hours.rounded()
                ? "\(Int(hours)) hours"
                : String(format: "%.1f hours", hours)
        }

        switch activity.shieldedApps.count {
        case 0:
            return "\(when). Starts at \(activity.start.spoken)."
        case 1:
            return "\(when). 1 app goes away when it starts."
        default:
            return "\(when). \(activity.shieldedApps.count) apps go away when it starts."
        }
    }

    /// Every reminder a schedule implies: one per activity per day it runs on.
    ///
    /// A reminder lands before its session, which on an early-morning activity
    /// means the evening before -- the weekday carried here is the day the
    /// notification fires, not the day the session runs.
    public static func plans(for schedule: Schedule) -> [ReminderPlan] {
        var out: [ReminderPlan] = []

        for activity in schedule.activities.sorted(by: { $0.start < $1.start }) {
            guard let remindsAt = activity.remindsAt else { continue }

            // If subtracting the lead time crossed midnight, the notification
            // belongs to the day before the session.
            let crossedMidnight = remindsAt.minutes > activity.start.minutes

            for day in activity.days.sorted(by: { $0.rawValue < $1.rawValue }) {
                let fires = crossedMidnight ? dayBefore(day) : day
                out.append(
                    ReminderPlan(
                        id: "\(activity.id.uuidString)-\(fires.rawValue)",
                        activityID: activity.id,
                        title: "\(activity.name) at \(activity.start.spoken)",
                        body: body(for: activity),
                        weekday: fires,
                        time: remindsAt
                    )
                )
            }
        }

        return out
    }

    static func dayBefore(_ day: Weekday) -> Weekday {
        Weekday(rawValue: day == .monday ? 7 : day.rawValue - 1) ?? day
    }
}
