import Foundation
import FocusKit

/// A day to look at while building, and nothing the app relies on.
///
/// Three activities with different lengths, lead times and app counts, because
/// a demo where everything is an hour hides every bug that matters.
public enum Samples {

    public static func schedule() -> Schedule {
        var out = Schedule()
        out.save(
            Activity(
                name: "Yoga",
                start: TimeOfDay(hour: 7, minute: 0),
                end: TimeOfDay(hour: 7, minute: 45),
                days: [.monday, .tuesday, .wednesday, .thursday, .friday],
                leadMinutes: 15,
                shieldedApps: ["Instagram", "X", "Mail", "Slack"]
            )
        )
        out.save(
            Activity(
                name: "Gym",
                start: TimeOfDay(hour: 18, minute: 0),
                end: TimeOfDay(hour: 19, minute: 30),
                days: [.monday, .wednesday, .friday],
                leadMinutes: 30,
                shieldedApps: ["Slack", "Mail"]
            )
        )
        out.save(
            Activity(
                name: "Writing",
                start: TimeOfDay(hour: 21, minute: 0),
                end: TimeOfDay(hour: 22, minute: 0),
                days: [.monday, .tuesday, .wednesday, .thursday, .friday],
                leadMinutes: 45,
                shieldedApps: ["Instagram", "X", "Mail"]
            )
        )
        return out
    }

    /// Yesterday's sessions: one clean, one with a gap, one with two.
    public static func yesterday(for schedule: Schedule, now: Date = Date()) -> [SessionRecord] {
        let calendar = Calendar.current
        guard let day = calendar.date(byAdding: .day, value: -1, to: now) else { return [] }
        let weekday = Weekday(calendarWeekday: calendar.component(.weekday, from: day)) ?? .monday

        let gaps: [String: [Range<Int>]] = [
            "Yoga": [],
            "Gym": [52..<58],
            "Writing": [31..<33]
        ]

        return schedule.activities.compactMap { activity in
            guard let dark = gaps[activity.name] else { return nil }
            let total = activity.durationMinutes
            let inApps = Set(dark.flatMap { $0 })

            return SessionRecord(
                activityID: activity.id,
                activityName: activity.name,
                date: day,
                weekday: weekday,
                plannedMinutes: total,
                ranForMinutes: total,
                leadMinutes: activity.leadMinutes,
                minutes: (0..<total).map {
                    SessionMinute(offset: $0, shieldedAppInFront: inApps.contains($0))
                },
                shieldBypassed: false
            )
        }
    }
}
