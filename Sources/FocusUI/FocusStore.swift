import Combine
import Foundation
import FocusKit

/// Everything the screens read from, and the only thing that changes.
///
/// The app is driven by the time of day: a reminder lands before a session, a
/// shield stands while one runs, a summary follows it. So the store carries the
/// clock, and the screens ask it what moment it is rather than deciding for
/// themselves.
public final class FocusStore: ObservableObject {

    @Published public private(set) var schedule: Schedule
    @Published public private(set) var records: [SessionRecord]

    /// Updated by whoever owns the timer. Injectable so a screenshot, a preview
    /// or a test can sit at a chosen moment instead of waiting for one.
    @Published public var now: Date

    private let calendar: Calendar

    public init(
        schedule: Schedule = Schedule(),
        records: [SessionRecord] = [],
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self.schedule = schedule
        self.records = records
        self.now = now
        self.calendar = calendar
    }

    // MARK: - What time it is

    public var timeNow: TimeOfDay {
        let parts = calendar.dateComponents([.hour, .minute], from: now)
        return TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    public var today: Weekday {
        Weekday(calendarWeekday: calendar.component(.weekday, from: now)) ?? .monday
    }

    // MARK: - The day

    public var todaysActivities: [Activity] {
        schedule.on(today)
    }

    public var runningNow: Activity? {
        schedule.running(at: timeNow, on: today)
    }

    public var beingWarnedAbout: Activity? {
        schedule.warning(at: timeNow, on: today)
    }

    /// Where an activity sits relative to now, as the day list says it.
    ///
    /// Read along the day rather than around it: the circular reading calls a
    /// seven o'clock session "done" at six in the morning, because by then it
    /// is nearly a full day since yesterday's. A session that runs past
    /// midnight is the one case that needs the wrap, and it gets it explicitly.
    public func standing(of activity: Activity) -> String? {
        let minute = timeNow.minutes
        let start = activity.start.minutes
        let end = start + activity.durationMinutes      // may run past midnight

        if minute >= start && minute < end { return "now" }
        if end > TimeOfDay.minutesInDay && minute < end - TimeOfDay.minutesInDay { return "now" }
        if end <= TimeOfDay.minutesInDay && minute >= end { return "done" }

        let until = start - minute
        guard until > 0 else { return nil }

        if until < 60 { return "in \(until) min" }

        let hours = until / 60
        let minutes = until % 60
        return minutes == 0 ? "in \(hours) h" : "in \(hours) h \(minutes) min"
    }

    // MARK: - Changing the schedule

    @discardableResult
    /// A new activity, starting on the next whole hour.
    ///
    /// Nearly always closer to what someone wants than midnight, and it means
    /// the form opens with every field already plausible rather than empty.
    public func newActivity() -> Activity {
        let start = timeNow.adding(minutes: 60 - timeNow.minute)
        return Activity(
            name: "",
            start: start,
            end: start.adding(minutes: 60),
            days: [today],
            leadMinutes: 30
        )
    }

    public func save(_ activity: Activity) -> [Schedule.Problem] {
        var working = schedule
        let problems = working.save(activity)
        if problems.isEmpty { schedule = working }
        return problems
    }

    public func remove(_ id: Activity.ID) {
        var working = schedule
        working.remove(id)
        schedule = working
    }

    public func problems(with activity: Activity) -> [Schedule.Problem] {
        schedule.problems(with: activity)
    }

    // MARK: - What happened

    public func record(_ session: SessionRecord) {
        records.append(session)
    }

    /// Most recent first, which is the order History reads in.
    public func history(for activityID: Activity.ID) -> [SessionRecord] {
        records
            .filter { $0.activityID == activityID }
            .sorted { $0.date > $1.date }
    }

    /// Yesterday's sessions, for the strip under the day list.
    public var yesterdaysSessions: [SessionRecord] {
        guard let start = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
              let end = calendar.date(byAdding: .day, value: 1, to: start)
        else { return [] }

        return records
            .filter { $0.date >= start && $0.date < end }
            .sorted { $0.date < $1.date }
    }
}
